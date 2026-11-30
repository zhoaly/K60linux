#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
output=${1:-$repo/out/mondrian/auto-boot-success}
mkdir -p "$output"
COPYFILE_DISABLE=1 tar --no-xattrs -C "$repo/mondrian/ubuntu-ram" -cf - mark-slot-success.c |
    docker run --rm -i k60-linux-dev:24.04 bash -ec '
        cd "$(mktemp -d)"
        tar -xf -
        gcc -std=c11 -O2 -D_GNU_SOURCE -Wall -Wextra -Werror -static mark-slot-success.c -o k60-mark-slot-success
        cat k60-mark-slot-success
    ' > "$output/k60-mark-slot-success"
chmod 0755 "$output/k60-mark-slot-success"
