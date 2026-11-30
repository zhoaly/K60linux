#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
output=${1:-$repo/out/mondrian/power/candidate}
mkdir -p "$output"
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
cat "$repo/mondrian/sm8475-xiaomi-mondrian.dts" "$repo/mondrian/power/pmic-glink.fragment.dts" > "$stage/sm8475-xiaomi-mondrian.dts"
cp "$repo/mondrian/early-fdt/"{build-in-container.sh,early.c,merge.c,handoff.h,setup.patch,test.c} "$stage/"
cp "$repo/mondrian/"{init,ufs-check} "$stage/"
cp "$repo/firmware/V14.0.28.0.TMNCNXM/stock-layout/mondrian-stock-merged.dtb" "$stage/"
cp "$repo/out/mondrian/ubuntu-internal/long-run/boot-mondrian-ubuntu-ufs-read-only.img" "$stage/internal-reference.img"
cp "$repo/mondrian/power/"{pack-candidate.sh,patch-battmgr.py} "$stage/"
COPYFILE_DISABLE=1 tar --no-xattrs -C "$stage" -cf - . |
    docker run --rm -i --mount type=volume,src=k60-mondrian-kernel,dst=/work k60-linux-dev:24.04 bash -ec '
        cd "$(mktemp -d)"
        tar -xf -
        python3 patch-battmgr.py /work/references/diting-ubuntu/ubuntu-diting/work/kernel-src/drivers/power/supply/qcom_battmgr.c
        bash build-in-container.sh > bringup-artifacts.tar
        make -C /work/references/diting-ubuntu/ubuntu-diting/work/kernel-src O=/work/references/diting-ubuntu/ubuntu-diting/work/kernel-obj ARCH=arm64 -j8 KBUILD_BUILD_USER=diting KBUILD_BUILD_HOST=ubuntu-diting KBUILD_BUILD_TIMESTAMP=2026-10-11 KBUILD_BUILD_VERSION=46 LOCALVERSION= modules >&2
        bash pack-candidate.sh
    ' | tar -xf - -C "$output"
(cd "$output" && shasum -a 256 -c SHA256SUMS)
