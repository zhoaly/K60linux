#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
stock="$repo/firmware/V14.0.28.0.TMNCNXM/stock-layout"
out=${1:-$repo/out/mondrian/display/m11a-probe}
mode=${2:-baseline}
case "$mode" in
    baseline|rgb888-rx|rgb888-bta|rgb888-batch|rgb888-lp11|rgb888-power-order|rgb888-stock-vreg|rgb888-stock-timing|rgb888-stock-fifo-rx|rgb888-stock-fifo-panel-on|rgb888-stock-fifo-brightness) ;;
    *) echo 'Expected baseline, rgb888-rx, rgb888-bta, rgb888-batch, rgb888-lp11, rgb888-power-order, rgb888-stock-vreg, rgb888-stock-timing, rgb888-stock-fifo-rx, rgb888-stock-fifo-panel-on, or rgb888-stock-fifo-brightness' >&2; exit 2 ;;
esac
mkdir -p "$out"
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
cp "$repo/mondrian/early-fdt/"{build-in-container.sh,early.c,merge.c,handoff.h,setup.patch,test.c} "$stage/"
cp "$repo/mondrian/"{init,ufs-check} "$stage/"
cp "$stock/mondrian-stock-merged.dtb" "$stage/"
cp "$repo/mondrian/display/"{panel-xiaomi-m11a.c,msm-dsc-packet.patch} "$stage/"
if [[ $mode != baseline ]]; then
    cp "$repo/mondrian/display/m11a-rgb888-rx-probe.patch" "$stage/"
fi
if [[ $mode != baseline && $mode != rgb888-rx ]]; then
    cp "$repo/mondrian/display/m11a-bta-probe.patch" "$stage/"
fi
if [[ $mode != baseline && $mode != rgb888-rx && $mode != rgb888-bta ]]; then
    cp "$repo/mondrian/display/m11a-batch-rx-probe.patch" "$stage/"
fi
if [[ $mode == rgb888-lp11 || $mode == rgb888-power-order || $mode == rgb888-stock-* ]]; then
    cp "$repo/mondrian/display/m11a-lp11-probe.patch" "$stage/"
fi
if [[ $mode == rgb888-power-order || $mode == rgb888-stock-* ]]; then
    cp "$repo/mondrian/display/m11a-power-order-probe.patch" "$stage/"
fi
if [[ $mode == rgb888-stock-* ]]; then
    cp "$repo/mondrian/display/m11a-stock-vreg-probe.patch" "$stage/"
fi
if [[ $mode == rgb888-stock-timing || $mode == rgb888-stock-fifo-* ]]; then
    cp "$repo/mondrian/display/m11a-stock-timing-probe.patch" "$stage/"
fi
if [[ $mode == rgb888-stock-fifo-* ]]; then
    cp "$repo/mondrian/display/m11a-fifo-rx-probe.patch" "$stage/"
fi
if [[ $mode == rgb888-stock-fifo-panel-on || $mode == rgb888-stock-fifo-brightness ]]; then
    cp "$repo/mondrian/display/m11a-fifo-panel-on-probe.patch" "$stage/"
fi
if [[ $mode == rgb888-stock-fifo-brightness ]]; then
    cp "$repo/mondrian/display/m11a-fifo-brightness-probe.patch" "$stage/"
fi
cat "$repo/mondrian/sm8475-xiaomi-mondrian.dts" \
    "$repo/mondrian/display/m11a.fragment.dts" \
    "$repo/mondrian/display/keys.fragment.dts" \
    "$repo/mondrian/display/touch.fragment.dts" > "$stage/sm8475-xiaomi-mondrian.dts"
python3 "$repo/mondrian/display/extract-m11a-commands.py" "$stock/mondrian-stock-merged.dts" "$stage/panel-xiaomi-m11a-commands.h"

COPYFILE_DISABLE=1 tar --no-xattrs -C "$stage" -cf - . |
    docker run --rm -i --mount type=volume,src=k60-mondrian-kernel,dst=/work k60-linux-dev:24.04 bash -ec '
        set -euo pipefail
        cd "$(mktemp -d)"
        tar -xf -
        work=/work/references/diting-ubuntu/ubuntu-diting/work
        src=$work/kernel-src
        obj=$work/kernel-obj
        panel=$src/drivers/gpu/drm/panel
        dsi_host=$src/drivers/gpu/drm/msm/dsi/dsi_host.c
        dsi_manager=$src/drivers/gpu/drm/msm/dsi/dsi_manager.c
        dsi_phy=$src/drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c
        dsi_header=$src/include/drm/drm_mipi_dsi.h
        cp "$obj/.config" previous.config
        cp "$panel/Makefile" previous.panel-makefile
        cp "$dsi_host" previous.dsi-host
        cp "$dsi_manager" previous.dsi-manager
        cp "$dsi_phy" previous.dsi-phy
        cp "$dsi_header" previous.dsi-header
        trap "cp previous.config $obj/.config; cp previous.panel-makefile $panel/Makefile; cp previous.dsi-host $dsi_host; cp previous.dsi-manager $dsi_manager; cp previous.dsi-phy $dsi_phy; cp previous.dsi-header $dsi_header; rm -f $panel/panel-xiaomi-m11a.c $panel/panel-xiaomi-m11a-commands.h" EXIT
        patch --batch -d "$src" -p1 < msm-dsc-packet.patch >&2
        cp panel-xiaomi-m11a{.c,-commands.h} "$panel/"
        if [[ -f m11a-rgb888-rx-probe.patch ]]; then
            patch --batch --forward -d "$src" -p1 < m11a-rgb888-rx-probe.patch >&2
        fi
        if [[ -f m11a-bta-probe.patch ]]; then
            patch --batch --forward -d "$src" -p1 < m11a-bta-probe.patch >&2
        fi
        if [[ -f m11a-batch-rx-probe.patch ]]; then
            patch --batch --forward -d "$src" -p1 < m11a-batch-rx-probe.patch >&2
        fi
        if [[ -f m11a-lp11-probe.patch ]]; then
            patch --batch --forward -d "$src" -p1 < m11a-lp11-probe.patch >&2
        fi
        if [[ -f m11a-power-order-probe.patch ]]; then
            patch --batch --forward -d "$src" -p1 < m11a-power-order-probe.patch >&2
        fi
        if [[ -f m11a-stock-vreg-probe.patch ]]; then
            patch --batch --forward -d "$src" -p1 < m11a-stock-vreg-probe.patch >&2
        fi
        if [[ -f m11a-stock-timing-probe.patch ]]; then
            patch --batch --forward -d "$src" -p1 < m11a-stock-timing-probe.patch >&2
        fi
        if [[ -f m11a-fifo-rx-probe.patch ]]; then
            patch --batch --forward -d "$src" -p1 < m11a-fifo-rx-probe.patch >&2
        fi
        if [[ -f m11a-fifo-panel-on-probe.patch ]]; then
            patch --batch --forward -d "$src" -p1 < m11a-fifo-panel-on-probe.patch >&2
        fi
        if [[ -f m11a-fifo-brightness-probe.patch ]]; then
            patch --batch --forward -d "$src" -p1 < m11a-fifo-brightness-probe.patch >&2
        fi
        printf "\nobj-y += panel-xiaomi-m11a.o\n" >> "$panel/Makefile"
        "$src/scripts/config" --file "$obj/.config" -e QCOM_LLCC -e QCOM_OCMEM -e DRM_MSM \
            -e SM_DISPCC_8450 -e BACKLIGHT_CLASS_DEVICE -e KEYBOARD_GPIO -e INPUT_PM8941_PWRKEY \
            -e SPI_QCOM_GENI -e TOUCHSCREEN_GOODIX_BERLIN_SPI
        make -C "$src" O="$obj" ARCH=arm64 olddefconfig >&2
        grep -qx CONFIG_DRM_MSM=y "$obj/.config" || { echo "MSM DRM is not built in" >&2; exit 1; }
        grep -qx CONFIG_SM_DISPCC_8450=y "$obj/.config" || { echo "SM8450 DISPCC is not built in" >&2; exit 1; }
        grep -qx CONFIG_BACKLIGHT_CLASS_DEVICE=y "$obj/.config" || { echo "Backlight class is not built in" >&2; exit 1; }
        grep -qx CONFIG_SPI_QCOM_GENI=y "$obj/.config" || { echo "GENI SPI is not built in" >&2; exit 1; }
        grep -qx CONFIG_TOUCHSCREEN_GOODIX_BERLIN_SPI=y "$obj/.config" || { echo "Goodix SPI is not built in" >&2; exit 1; }
        bash build-in-container.sh
    ' | tar -xf - -C "$out"
(cd "$out" && shasum -a 256 -c SHA256SUMS)
