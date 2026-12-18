#!/usr/bin/env bash
# Only explicit gcp-* tasks enter this script. No live credentials are needed by CI.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
export PATH="$PWD/.tools:$PATH"
: "${PROJECT_ID:?Export the real PROJECT_ID first}"
[[ $PROJECT_ID =~ ^[a-z][a-z0-9-]{4,28}[a-z0-9]$ && $PROJECT_ID != np-gke-plan-only ]] ||
  { echo "Use an actual project ID." >&2; exit 1; }
mode=${GKE_BACKEND:-gcs}
[[ $mode == gcs || $mode == local ]] || { echo 'GKE_BACKEND must be gcs or local' >&2; exit 1; }
[[ -z ${TF_DATA_DIR:-} && -z ${TF_WORKSPACE:-} && -z ${GOOGLE_BACKEND_STORAGE_CUSTOM_ENDPOINT:-} &&
   -z ${GOOGLE_STORAGE_CUSTOM_ENDPOINT:-} ]] || { echo "Clear custom Terraform workspace and storage endpoints" >&2; exit 1; }
root="$PWD/.state/gcp/$PROJECT_ID"
dir="$root/$mode"
bucket="$PROJECT_ID-np-gke-tfstate"
tf() { terraform -chdir="$dir" "$@"; }
vars=(-var-file=vars.tfvars -var="GOOGLE_PROJECT=$PROJECT_ID")
mkdir -p "$root"
case "$1" in
  bucket)
    dir="$root/bucket"
    mkdir -p "$dir"
    cp bucket/*.tf bucket/.terraform.lock.hcl "$dir/"
    tf init -lockfile=readonly
    tf validate
    tf apply -var="project_id=$PROJECT_ID"
    ;;
  plan)
    mkdir -p "$dir"
    cp terraform/*.tf terraform/.terraform.lock.hcl terraform/vars.tfvars "$dir/"
    if [[ $mode == local ]]; then
      printf 'terraform {\n  backend "local" {}\n}\n' >"$dir/backend_override.tf"
      tf init -lockfile=readonly
    else
      if [[ -s $root/local/terraform.tfstate ]]; then
        jq -e '[.resources[]? | select(.mode=="managed")]|length==0' "$root/local/terraform.tfstate" >/dev/null ||
          { echo "Destroy the local-state cluster before switching to GCS." >&2; exit 1; }
      fi
      tf init -lockfile=readonly -backend-config="bucket=$bucket"
    fi
    tf validate
    tf plan "${vars[@]}" -out=gke.tfplan
    ;;
  apply)
    [[ -s $dir/gke.tfplan ]] || { echo 'Run rune gcp-plan first.' >&2; exit 1; }
    tf show -json gke.tfplan | jq -e --arg project "$PROJECT_ID" '
      .variables.GOOGLE_PROJECT.value == $project and
      all(.resource_changes[]?; (.change.actions | index("delete")) == null)
    ' >/dev/null || { echo 'Rejected wrong project or resource deletion.' >&2; exit 1; }
    tf apply gke.tfplan
    unlink "$dir/gke.tfplan"
    ;;
  verify|destroy)
    # Never target another project's resources or an unrelated state.
    tf show -json | jq -e --arg project "$PROJECT_ID" '
      [.values.root_module | recurse(.child_modules[]?) | .resources[]? | select(.mode=="managed")] as $r |
      ($r|length)>0 and all($r[]; .values.project == $project and
        (.address == "module.gke_cluster.google_container_cluster.this" or
         .address == "module.gke_cluster.google_container_node_pool.this"))
    ' >/dev/null || { echo 'State does not match the requested project and module.' >&2; exit 1; }
    if [[ $1 == destroy ]]; then
      tf destroy "${vars[@]}"
      [[ -z $(tf state list) ]]
      exit 0
    fi
    name=$(tf output -raw cluster_name)
    zone=$(tf output -raw zone)
    expected=$(tf show -json | jq -er '.values.root_module.child_modules[].resources[] |
      select(.address=="module.gke_cluster.google_container_node_pool.this") | .values.node_count')
    if [[ $mode == gcs ]]; then
      gcloud storage ls "gs://$bucket/terraform/state/default.tfstate"
    fi
    export KUBECONFIG="$dir/kubeconfig"
    gcloud container clusters get-credentials "$name" --zone "$zone" --project "$PROJECT_ID"
    kubectl get --raw=/readyz
    selector=cloud.google.com/gke-nodepool=workers
    kubectl wait --for=condition=Ready nodes -l "$selector" --timeout=180s
    kubectl get nodes -l "$selector" -o json | jq -e --argjson n "$expected" '.items | length == $n' >/dev/null
    kubectl get nodes -l "$selector"
    ;;
  *) exit 2 ;;
esac
