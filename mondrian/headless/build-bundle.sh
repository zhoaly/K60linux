#!/usr/bin/env bash
set -euo pipefail
source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$source_dir/../.." && pwd)
key=${1:?Usage: K60_DNS_SERVERS='DNS1 DNS2' build-bundle.sh PUBLIC_KEY_FILE [OUTPUT_DIR]}
output=${2:-$repo/out/mondrian/headless/bundle}
dns=${K60_DNS_SERVERS:?Set the actual upstream IPv4 DNS servers}
[[ $dns =~ ^[0-9.\ ]+$ ]]
grep -qE '^ssh-ed25519 [A-Za-z0-9+/=]+( |$)' "$key"
ssh-keygen -l -f "$key" >/dev/null
mkdir -p "$output"
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
cp -- "$source_dir/"{packages.txt,install-packages.sh,configure.sh,install-live.sh,verify.sh} "$stage/"
cp -- "$key" "$stage/mac.pub"
printf '%s\n' "$dns" > "$stage/dns-servers.txt"
(cd "$stage" && shasum -a 256 ./* > SHA256SUMS)
COPYFILE_DISABLE=1 tar --no-xattrs -czf "$output/headless-config-v1.tar.gz" -C "$stage" .
(cd "$output" && shasum -a 256 headless-config-v1.tar.gz > SHA256SUMS)
printf 'Bundle: %s/headless-config-v1.tar.gz\n' "$output"
