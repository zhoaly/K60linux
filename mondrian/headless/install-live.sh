#!/usr/bin/env bash
set -euo pipefail
exec > /var/log/k60-headless-install.log 2>&1
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
finish() {
    local result=$?
    trap - EXIT
    printf '%s\n' "$result" > /var/lib/k60-headless-install.exit
    exit "$result"
}
trap finish EXIT
[[ $(findmnt -n -o SOURCE /) == /dev/sda38 ]]
K60_DNS_SERVERS=$(cat dns-servers.txt)
export K60_DNS_SERVERS
bash install-packages.sh
bash configure.sh mac.pub
