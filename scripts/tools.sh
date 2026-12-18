#!/usr/bin/env bash
set -euo pipefail
mkdir -p .tools .state
fetch() {
  curl -fsSL --retry 4 --retry-all-errors --connect-timeout 15 --max-time 150 "$1" -o "$2"
  echo "$3  $2" | sha256sum -c -
}
if [[ ! -x .tools/terraform ]]; then
  fetch https://releases.hashicorp.com/terraform/1.17.3/terraform_1.17.3_linux_amd64.zip .state/terraform.zip \
    c020da3e2b9e6ab1484119034bfe4233aa2b1669fc10e2455edded020ccd0510
  unzip -oq .state/terraform.zip terraform -d .tools
fi
if [[ ! -x .tools/infracost-linux-amd64 ]]; then
  fetch https://github.com/infracost/infracost/releases/download/v0.10.54/infracost-linux-amd64.tar.gz .state/infracost.tgz \
    5345f721ec2df7b1ab851a3417906542b2379d01e6fd0f532a4f6d5361be529b
  tar -xzf .state/infracost.tgz -C .tools infracost-linux-amd64
fi
