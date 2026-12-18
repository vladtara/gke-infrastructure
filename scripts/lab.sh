#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
mkdir -p .state
export KUBECONFIG="$PWD/.state/kubeconfig"
export PATH="$PWD/.tools:$PATH"
export TF_IN_AUTOMATION=1
name=np-gke-infrastructure
tf() { tofu -chdir=bootstrap "$@"; }

render_source() {
  flux create source oci releases --url="oci://lab-registry.flux-system.svc.cluster.local:5000/$name/releases" \
    --digest="$1" --insecure --export
}

render_stage() {
  local stage=$1
  local args=()
  if [[ $stage == apps ]]; then args+=(--depends-on=releases-crds); fi
  flux create kustomization "releases-$stage" --source=OCIRepository/releases --path="./$stage" \
    --prune --wait --health-check-timeout=7m "${args[@]}" --export
}

case "$1" in
  offline)
    render_source "$(printf 'sha256:%064d' 0)" >/dev/null
    for stage in crds apps; do render_stage "$stage" >/dev/null; done
    for file in scripts/*.sh; do bash -n "$file"; done
    for dir in releases/crds releases/apps; do kubectl kustomize "$dir" >/dev/null; done
    exit 0 ;;
  check|plan|cluster|destroy)
    tf fmt -check
    tf init -input=false -lockfile=readonly
    tf validate
    case "$1" in
      plan) tf plan -input=false ;;
      cluster)
        tf plan -input=false -out="$PWD/.state/create.tfplan"
        tf show -json "$PWD/.state/create.tfplan" |
          jq -e 'all(.resource_changes[]?; .change.actions | index("delete") == null)' >/dev/null ||
          { echo "Review replacement or deletion with rune plan." >&2; exit 1; }
        tf apply -input=false "$PWD/.state/create.tfplan"
        ;;
      destroy)
        tf destroy -input=false -auto-approve
        ;;
    esac
    exit 0 ;;
esac

[[ -s $KUBECONFIG && $(kubectl config current-context) == "kind-$name" ]] ||
  { echo 'Run rune cluster first. Missing or unexpected lab context.' >&2; exit 1; }
kubectl get --raw=/readyz >/dev/null

case "$1" in
  bootstrap)
    curl -fsSL --retry 5 --retry-all-errors --connect-timeout 15 https://github.com/controlplaneio-fluxcd/flux-operator/releases/download/v0.65.0/install.yaml -o .state/operator.yaml
    echo '91b4e9ea07ebc2f515938b85a9118db49ef955235d6ac08d89a51bd2067dd613  .state/operator.yaml' | sha256sum -c -
    kubectl apply --server-side -f .state/operator.yaml
    kubectl -n flux-system rollout status deployment/flux-operator --timeout=180s
    kubectl apply -f bootstrap/flux-instance.yaml
    kubectl apply -f bootstrap/registry.yaml
    kubectl -n flux-system rollout status deployment/lab-registry --timeout=180s
    kubectl -n flux-system wait fluxinstance/flux --for=condition=Ready --timeout=300s
    ;;
  sync)
    kubectl -n flux-system port-forward --address 127.0.0.1 svc/lab-registry :5000 >.state/forward.log 2>&1 &
    pid=$!
    trap 'kill "$pid" 2>/dev/null || true' EXIT
    port=
    for i in {1..60}; do
      port=$(sed -n 's/^Forwarding from 127.0.0.1:\([0-9]*\) .*/\1/p' .state/forward.log)
      [[ -n $port ]] && break
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.5
    done
    [[ -n $port ]] || { cat .state/forward.log >&2; exit 1; }
    revision=$(tar -cf - releases | sha256sum | cut -d' ' -f1)
    flux push artifact "oci://127.0.0.1:$port/$name/releases:lab" \
      --path=./releases --source="https://localhost/$name/releases" \
      --revision="lab@sha256:$revision" --insecure-registry --output json >.state/artifact.json
    digest=$(jq -er '.digest' .state/artifact.json)
    render_source "$digest" | kubectl apply -f -
    flux reconcile source oci releases --timeout=3m
    for stage in crds apps; do
      render_stage "$stage" | kubectl apply -f -
      flux reconcile kustomization "releases-$stage" --timeout=8m
    done
    ;;
  status)
    kubectl get nodes
    kubectl get pods -A
    kubectl -n flux-system get events --sort-by=.lastTimestamp | tail -20
    flux get all -A
    kubectl -n np-gke-infrastructure get pods,deploy,svc
    ;;
  verify)
    kubectl wait --for=condition=Ready nodes --all --timeout=90s
    kubectl -n flux-system wait fluxinstance/flux --for=condition=Ready --timeout=90s
    source_kind=ocirepository
    kubectl -n flux-system wait "$source_kind/releases" --for=condition=Ready --timeout=90s
    revision=$(kubectl -n flux-system get "$source_kind/releases" -o jsonpath='{.status.artifact.revision}')
    [[ -n $revision ]]
    digest=$(jq -er '.digest' .state/artifact.json)
    [[ $revision == "$digest" ]]
    for stage in crds apps; do
      resource=kustomization.kustomize.toolkit.fluxcd.io/releases-$stage
      kubectl -n flux-system wait "$resource" --for=condition=Ready --timeout=180s
      [[ $(kubectl -n flux-system get "$resource" -o jsonpath='{.status.lastAppliedRevision}') == "$revision" ]]
    done
    echo "Both stages applied $revision"
    ;;
  *) exit 2 ;;
esac
