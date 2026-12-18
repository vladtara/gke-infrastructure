#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
export INFRACOST_SKIP_UPDATE_CHECK=true INFRACOST_ENABLE_CLOUD=false
# A per-run credential authenticates only to our own loopback price book.
export INFRACOST_API_KEY
INFRACOST_API_KEY=$(python3 -c 'import secrets; print(secrets.token_hex(32))')
portfile=$(mktemp .state/port.XXXXXX)
python3 scripts/prices.py "$portfile" >.state/prices.log 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; unlink "$portfile"' EXIT
for i in {1..50}; do
  [[ -s $portfile ]] && break
  sleep 0.1
done
[[ -s $portfile ]]
export INFRACOST_PRICING_API_ENDPOINT="http://127.0.0.1:$(cat "$portfile")"
export INFRACOST_DASHBOARD_API_ENDPOINT="$INFRACOST_PRICING_API_ENDPOINT"
.tools/infracost-linux-amd64 breakdown --path .state/gke.json --project-name gke-lab \
  --no-color --format json --out-file .state/cost.json
jq -e '(.projects | length) == 1 and
  (.projects[0].breakdown.resources | length) == 2 and
  all(.projects[0].breakdown.resources[]; (.monthlyCost | tonumber) > 0)' .state/cost.json >/dev/null
.tools/infracost-linux-amd64 output --path .state/cost.json --no-color --format table
