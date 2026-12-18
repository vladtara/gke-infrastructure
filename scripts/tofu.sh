#!/usr/bin/env bash
# Supply the project's pinned OpenTofu without changing the host installation.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PWD/.tools:$PATH"
version=$(<.opentofu-version)
if command -v tofu >/dev/null && [[ $(tofu version | head -1) == "OpenTofu v$version" ]]; then
  exit 0
fi
[[ $(uname -sm) == 'Linux x86_64' ]] || { echo "Install OpenTofu $version on this platform." >&2; exit 1; }
mkdir -p .tools
curl -fsSL --retry 3 "https://github.com/opentofu/opentofu/releases/download/v$version/tofu_${version}_linux_amd64.zip" -o .tools/tofu.zip
echo '3bbd03884e96daa05e11c94ae3d785ba4506d945993c636868eb9b847e3298ba  .tools/tofu.zip' | sha256sum -c -
unzip -oq .tools/tofu.zip tofu -d .tools
.tools/tofu version
