#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
export PATH="$PWD/.tools:$PATH"
target=${FLUX_TARGET:-gke}
case "$target" in
  kind)
    config=${KIND_KUBECONFIG:?Provide the kind lab kubeconfig}
    context=kind-np-flux-gke
    work="$PWD/.state/flux/kind"
    ;;
  gke)
    : "${PROJECT_ID:?Set PROJECT_ID and run rune gcp-verify first}"
    [[ $PROJECT_ID =~ ^[a-z][a-z0-9-]{4,28}[a-z0-9]$ ]]
    mode=${GKE_BACKEND:-gcs}
    [[ $mode == local || $mode == gcs ]]
    root="$PWD/.state/gcp/$PROJECT_ID/$mode"
    config="$root/kubeconfig"
    context="gke_${PROJECT_ID}_$(terraform -chdir="$root" output -raw zone)_$(terraform -chdir="$root" output -raw cluster_name)"
    work="$root/flux"
    ;;
  *) echo 'Expected kind or gke' >&2; exit 1 ;;
esac
[[ -s $config && $(kubectl --kubeconfig "$config" config current-context) == "$context" ]] ||
  { echo "Missing kubeconfig or unexpected context for $target" >&2; exit 1; }
export KUBECONFIG="$config"
kubectl --request-timeout=10s get --raw=/readyz >/dev/null
mkdir -p "$work"
tf() { terraform -chdir="$work" "$@"; }
if [[ $1 == plan ]]; then
  cp flux/main.tf flux/.terraform.lock.hcl "$work/"
  tf init -input=false -lockfile=readonly
  tf validate
fi
# Only the provider process receives this ephemeral input. Public Git reads are anonymous.
export TF_VAR_github_token
TF_VAR_github_token=$(gh auth token --hostname github.com)
export TF_VAR_kubeconfig="$config" TF_VAR_context="$context" TF_VAR_target="$target"
case "$1" in
  plan)
    tf plan -input=false -out=bootstrap.tfplan
    tf show -json bootstrap.tfplan | jq -e '
      all(.resource_changes[]?; .address == "flux_bootstrap_git.kbot" and
        (.change.actions | index("delete")) == null and
        .change.after.disable_secret_creation and .change.after.delete_git_manifests == false)
    ' >/dev/null || { unlink "$work/bootstrap.tfplan"; exit 1; }
    ;;
  apply)
    tf apply -input=false bootstrap.tfplan
    unset TF_VAR_github_token
    unlink "$work/bootstrap.tfplan"
    kubectl -n flux-system get secret flux-system -o json | jq -e '(.data // {} | length) == 0' >/dev/null
    ;;
  destroy)
    tf destroy -input=false -auto-approve
    ;;
  *) exit 2 ;;
esac
