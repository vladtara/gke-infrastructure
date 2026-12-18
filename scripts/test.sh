#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
export PATH="$PWD/.tools:$PATH" KUBECONFIG="$PWD/.state/kubeconfig"
[[ $(kubectl config current-context) == kind-np-gke-infrastructure ]]
k() { kubectl -n np-gke-infrastructure "$@"; }
k rollout status deployment/storage --timeout=120s
dir=$(mktemp -d "$PWD/.state/probe.XXXXXXXX")
k port-forward --address 127.0.0.1 svc/storage :4443 >"$dir/forward.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for i in {1..50}; do
  port=$(sed -n 's/^Forwarding from 127.0.0.1:\([0-9]*\) .*/\1/p' "$dir/forward.log")
  [[ -n $port ]] && break
  sleep 0.2
done
[[ -n $port ]] || { cat "$dir/forward.log"; exit 1; }
export GOOGLE_BACKEND_STORAGE_CUSTOM_ENDPOINT="http://127.0.0.1:$port/storage/v1/"
export GOOGLE_OAUTH_ACCESS_TOKEN=emulator-only CHECKPOINT_DISABLE=1
unset GOOGLE_CREDENTIALS GOOGLE_BACKEND_CREDENTIALS GOOGLE_APPLICATION_CREDENTIALS
unset GOOGLE_IMPERSONATE_SERVICE_ACCOUNT GOOGLE_BACKEND_IMPERSONATE_SERVICE_ACCOUNT
bucket="lab-$(date +%s)-$$"
api() { curl -fsS --max-time 8 "$@"; }
tf() { timeout 60 terraform -chdir="$dir" "$@"; }
cp tests/state.tf "$dir/"
tf init -input=false -no-color >"$dir/init.log"
tf apply -input=false -auto-approve -no-color
before=$(tf show -json | jq -er '.values.root_module.resources[0].values.id')
# Use the exact partial backend block checked in with the real module.
{
  echo 'terraform {'
  sed -n '/^  backend "gcs" {/,/^  }/p' terraform/main.tf
  echo '}'
} >"$dir/backend.tf"
grep -Fq 'prefix = "terraform/state"' "$dir/backend.tf"
api -H 'Content-Type: application/json' -d "{\"name\":\"$bucket\"}" \
  "${GOOGLE_BACKEND_STORAGE_CUSTOM_ENDPOINT}b?project=emulator" >/dev/null
tf init -input=false -force-copy -migrate-state -backend-config="bucket=$bucket" -no-color
object="${GOOGLE_BACKEND_STORAGE_CUSTOM_ENDPOINT}b/$bucket/o/terraform%2Fstate%2Fdefault.tfstate"
api "$object?alt=media" | jq -e --arg id "$before" \
  '.resources[0].instances[0].attributes.id == $id and .outputs.sentinel.value == "gke-state-check"' >/dev/null
echo 'Verified migrated object terraform/state/default.tfstate'
[[ $(tf output -raw sentinel) == gke-state-check ]]
tf destroy -input=false -auto-approve -no-color
api "$object?alt=media" | jq -e '(.resources|length)==0' >/dev/null
tf output -json | jq -e 'length == 0' >/dev/null
echo 'Verified empty remote state after destroy'
