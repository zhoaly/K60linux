#!/usr/bin/env bash
set -euo pipefail

project=$(cd "$(dirname "$0")/.." && pwd)
stock="$project/firmware/V14.0.28.0.TMNCNXM/stock-layout"
out=${1:-$project/out/mondrian/offline}
if [[ -e "$out" ]]; then
    printf 'Output already exists: %s\n' "$out" >&2
    exit 1
fi
mkdir -p "$(dirname "$out")"
stage=$(mktemp -d "$(dirname "$out")/.mondrian.XXXXXX")

tar --no-xattrs -cf - -C "$project/mondrian" build-in-container.sh init sm8475-xiaomi-mondrian.dts \
    -C "$stock" mondrian-stock-merged.dtb dtbo-20.dtbo layout.json |
    docker run --rm --pull never -i \
        --mount type=volume,src=k60-linux-work,dst=/work,readonly \
        --mount type=volume,dst=/scratch \
        k60-linux-dev:24.04 bash -ec 'cd /scratch; tar -xf -; exec bash build-in-container.sh' |
    tar -xf - -C "$stage"

(cd "$stage" && shasum -a 256 -c SHA256SUMS)
mv "$stage" "$out"
printf 'Offline artifacts: %s\n' "$out"
