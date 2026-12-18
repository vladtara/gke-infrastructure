#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
export PATH="$PWD/.tools:$PATH" TF_IN_AUTOMATION=1 TF_INPUT=0 CHECKPOINT_DISABLE=1
export GOOGLE_OAUTH_ACCESS_TOKEN=local-plan-only
unset GOOGLE_CREDENTIALS GOOGLE_APPLICATION_CREDENTIALS GOOGLE_IMPERSONATE_SERVICE_ACCOUNT
for root in terraform bucket tests; do terraform -chdir="$root" fmt -check; done

# Isolate the local preview from real Terraform state and backend credentials.
work=$(mktemp -d "$PWD/.state/preview.XXXXXXXX")
trap 'rm -r -- "$work"' EXIT
for root in bucket terraform; do
  dir="$work/$root"
  mkdir "$dir"
  cp "$root"/*.tf "$root"/.terraform.lock.hcl "$dir/"
  args=(-var=project_id=np-gke-plan-only)
  if [[ $root == terraform ]]; then
    cp terraform/vars.tfvars "$dir/"
    args=(-var-file=vars.tfvars)
    printf 'terraform {\n  backend "local" {}\n}\n' >"$dir/backend_override.tf"
  fi
  tf() { terraform -chdir="$dir" "$@"; }
  tf init -input=false -lockfile=readonly -no-color
  tf validate -no-color
  tf plan -input=false -refresh=false -no-color "${args[@]}" -out=preview.tfplan >"$dir/plan.log"
  grep '^Plan:' "$dir/plan.log"
  if [[ $root == bucket ]]; then
    tf show -json preview.tfplan | jq -e '
      [.resource_changes[] | select(.mode == "managed")] as $r |
      ($r | length) == 1 and $r[0].change.actions == ["create"] and
      ($r[0].change.after | .public_access_prevention == "enforced" and
       .uniform_bucket_level_access and .versioning[0].enabled and .force_destroy == false)
    ' >/dev/null
    echo "Bucket access and versioning checks passed"
  else
    tf show -json preview.tfplan >.state/gke.json
    jq -e '
      [.resource_changes[] | select(.mode == "managed")] as $r |
      ($r | length) == 2 and all($r[]; .change.actions == ["create"]) and
      any($r[]; .address == "module.gke_cluster.google_container_cluster.this" and
        (.change.after | .deletion_protection == false and .location == "us-central1-c")) and
      any($r[]; .address == "module.gke_cluster.google_container_node_pool.this" and
        (.change.after | .node_count == 2 and .node_config[0].machine_type == "e2-standard-2"))
    ' .state/gke.json >/dev/null
    for bad in GKE_NUM_NODES=0 GOOGLE_ZONE=europe-west1-b; do
      if tf plan -no-color -refresh=false "${args[@]}" -var="$bad" >"$dir/negative.log" 2>&1; then
        echo "Unexpectedly accepted $bad" >&2
        exit 1
      fi
      grep -Fq 'Invalid value for variable' "$dir/negative.log" || { cat "$dir/negative.log"; exit 1; }
      echo "Rejected $bad"
    done
  fi
done
bash scripts/cost.sh
