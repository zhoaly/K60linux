#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
output=${1:-$repo/out/mondrian/power/candidate}
cat "$output/modules.tar.xz" | docker run --rm -i k60-linux-dev:24.04 bash -ec '
    cd "$(mktemp -d)"
    mkdir full subset
    tar -xJf - -C full
    version=7.2.10-diting
    : > required.txt
    for module in qcom_q6v5_pas qcom_glink_smem pmic_glink qcom_battmgr qcom_pd_mapper qrtr_smd; do
        modprobe -d "$PWD/full" -S "$version" --show-depends "$module" >> required.txt
    done
    awk '\''$1 == "insmod" {print $2}'\'' required.txt | sort -u | while read -r module; do
        relative=${module#"$PWD/full/"}
        test "$relative" != "$module"
        mkdir -p "subset/$(dirname "$relative")"
        cp "$module" "subset/$relative"
    done
    mkdir -p "subset/lib/modules/$version"
    cp full/lib/modules/$version/modules.builtin* "subset/lib/modules/$version/"
    find "subset/lib/modules/$version" -type f -name "*.ko" -printf "%P\n" | sort > "subset/lib/modules/$version/modules.order"
    depmod -b "$PWD/subset" "$version" >&2
    tar -cJf - -C subset .
' > "$output/power-modules.tar.xz"
shasum -a 256 "$output/power-modules.tar.xz" > "$output/power-modules.sha256"
