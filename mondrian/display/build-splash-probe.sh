#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
stock="$repo/firmware/V14.0.28.0.TMNCNXM/stock-layout"
out=${1:-$repo/out/mondrian/display/splash-probe}
mode=${2:-ram}
case "$mode" in
ram|internal|internal-acm|internal-touch|internal-touch-coordinate) ;;
*)
    echo 'Expected ram, internal, internal-acm, internal-touch, or internal-touch-coordinate' >&2
    exit 2
    ;;
esac
mkdir -p "$out"
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT

cp "$repo/mondrian/early-fdt/"{build-in-container.sh,early.c,merge.c,handoff.h,setup.patch,test.c} "$stage/"
cp "$repo/mondrian/"{init,ufs-check} "$stage/"
cp "$stock/mondrian-stock-merged.dtb" "$stage/"
cat "$repo/mondrian/sm8475-xiaomi-mondrian.dts" "$repo/mondrian/display/splash.fragment.dts" > "$stage/sm8475-xiaomi-mondrian.dts"

if [[ $mode != ram ]]; then
    power="$repo/out/mondrian/power/candidate"
    (cd "$power" && awk '$2 == "boot-mondrian-power-candidate.img" || $2 == "kernel.config"' SHA256SUMS | shasum -a 256 -c)
    cp "$power/boot-mondrian-power-candidate.img" "$stage/internal-reference.img"
    cp "$power/kernel.config" "$stage/reference.config"
    cat "$repo/mondrian/power/pmic-glink.fragment.dts" >> "$stage/sm8475-xiaomi-mondrian.dts"
    # The installed image embeds a flag disabling the return timer.
    # Remove the flag in the RAM filesystem before the probe mounts Ubuntu.
    awk '1; /^set -eu$/ { print "busybox rm -f /k60-no-return-timer" }' \
        "$repo/mondrian/ubuntu-ram/mount-internal-root" > "$stage/k60-mount-root"
    cat >> "$stage/k60-mount-root" <<'SH'

# The temporary boot started on slot A. Prevent the installed B slot
# health service from writing any boot metadata during this session.
test -f /newroot/etc/systemd/system/mondrian-return.timer
# system.control precedes /etc/systemd/system, where these units are installed.
mkdir -p /newroot/run/systemd/system.control
ln -s /dev/null /newroot/run/systemd/system.control/k60-boot-success.timer
ln -s /dev/null /newroot/run/systemd/system.control/k60-boot-success.service
SH
fi

if [[ $mode == internal-touch || $mode == internal-touch-coordinate ]]; then
    cat "$repo/mondrian/display/"{keys.fragment.dts,touch.fragment.dts} >> "$stage/sm8475-xiaomi-mondrian.dts"
    cp "$repo/mondrian/display/goodix-report-probe.patch" "$stage/"
fi
if [[ $mode == internal-touch-coordinate ]]; then
    cp "$repo/mondrian/display/goodix-coordinate-probe.patch" "$stage/"
fi

if [[ $mode == internal-acm ]]; then
    # Mirror the USB descriptor already verified on Mac by the RAM probe.
    # The remaining init sequence (UFS guard, root mount, switch_root) is shared.
    python3 - "$repo/mondrian/ubuntu-ram/init" "$stage/internal-acm-init" <<'PY'
from pathlib import Path
import sys
source, target = map(Path, sys.argv[1:])
text = source.read_text()
start = text.index("start_gadget() {")
end = text.index("if [ -x /ufs-read-only-guard ]; then", start)
acm = r'''start_gadget() {
    gadget=/sys/kernel/config/usb_gadget/mondrian-internal-acm
    mkdir "$gadget" && cd "$gadget" || return 1
    printf '0x1d6b\n' > idVendor || return 1
    printf '0x0104\n' > idProduct || return 1
    printf '0x02\n' > bDeviceClass || return 1
    printf '0x02\n' > bDeviceSubClass || return 1
    mkdir strings/0x409 configs/c.1 functions/acm.usb0 || return 1
    printf 'k60-internal-acm\n' > strings/0x409/serialnumber || return 1
    printf 'Mondrian Ubuntu serial\n' > strings/0x409/product || return 1
    ln -s "$gadget/functions/acm.usb0" configs/c.1/ || return 1
    for _ in $(seq 1 15); do
        for udc in /sys/class/udc/*; do
            if [ -e "$udc" ] && printf '%s\n' "${udc##*/}" > UDC; then
                cd / || return 1
                return 0
            fi
        done
        sleep 1
    done
    return 1
}

start_gadget || fail 'USB ACM bind failed'
'''
target.write_text(text[:start] + acm + text[end:])
PY
fi

# Preserve the bootloader's display clocks and power domains for this probe.
python3 - "$stage/merge.c" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
source = p.read_text()
arg = 'mondrian.usb=1"'
if source.count(arg) != 1:
    raise SystemExit("Unexpected probe boot arguments")
p.write_text(source.replace(arg, 'mondrian.usb=1 clk_ignore_unused pd_ignore_unused regulator_ignore_unused"'))
PY

COPYFILE_DISABLE=1 tar --no-xattrs -C "$stage" -cf - . |
    docker run --rm -i --mount type=volume,src=k60-mondrian-kernel,dst=/work k60-linux-dev:24.04 bash -ec '
        cd "$(mktemp -d)"
        tar -xf -
        obj=/work/references/diting-ubuntu/ubuntu-diting/work/kernel-obj
        grep -qx CONFIG_DRM_SIMPLEDRM=y "$obj/.config"
        test "$(fdtget -t x mondrian-stock-merged.dtb /reserved-memory/splash_region reg)" = "0 b8000000 0 2b00000"
        if [[ ! -f internal-reference.img ]]; then
            exec bash build-in-container.sh
        fi
        cmp reference.config "$obj/.config"
        busybox sh -n k60-mount-root
        if [[ -f goodix-report-probe.patch ]]; then
            src="$obj/../kernel-src"
            driver="$src/drivers/input/touchscreen/goodix_berlin_core.c"
            cp "$driver" original-goodix.c
            trap '\''cp original-goodix.c "$driver"; cp reference.config "$obj/.config"'\'' EXIT
            patch --batch --forward -d "$src" -p1 < goodix-report-probe.patch >&2
            if [[ -f goodix-coordinate-probe.patch ]]; then
                patch --batch --forward -d "$src" -p1 < goodix-coordinate-probe.patch >&2
            fi
            "$src/scripts/config" --file "$obj/.config" -e SPI_QCOM_GENI -e TOUCHSCREEN_GOODIX_BERLIN_SPI
            make -C "$src" O="$obj" ARCH=arm64 olddefconfig >&2
            grep -qx CONFIG_SPI_QCOM_GENI=y "$obj/.config"
            grep -qx CONFIG_TOUCHSCREEN_GOODIX_BERLIN_SPI=y "$obj/.config"
        fi
        bash build-in-container.sh > ram-probe.tar
        if [[ -f goodix-report-probe.patch ]]; then
            grep -q " goodix_berlin_irq$" kernel-symbols.txt
            printf "\nGoodix Berlin SPI built in with temporary report header sampling.\n" > touch-verification.txt
        else
            cmp reference.config "$obj/.config"
        fi
        unpack_bootimg --boot_img internal-reference.img --out reference >&2
        printf "file /k60-mount-root %s/k60-mount-root 0755 0 0\n" "$PWD" > override.list
        if [[ -f internal-acm-init ]]; then
            busybox sh -n internal-acm-init
            printf "file /mondrian-init %s/internal-acm-init 0755 0 0\n" "$PWD" >> override.list
        fi
        "$obj/usr/gen_init_cpio" -t 0 override.list | lz4 -l -9 -c > override.cpio.lz4
        cat reference/ramdisk override.cpio.lz4 > ramdisk.cpio.lz4
        mkbootimg --header_version 4 --kernel "$obj/arch/arm64/boot/Image" \
            --ramdisk ramdisk.cpio.lz4 --output boot-mondrian-handoff.img
        test "$(stat -c %s boot-mondrian-handoff.img)" -lt 201326592
        unpack_bootimg --boot_img boot-mondrian-handoff.img --out verified > verification.txt
        cmp verified/kernel "$obj/arch/arm64/boot/Image"
        cmp verified/ramdisk ramdisk.cpio.lz4
        grep -Fx "busybox rm -f /k60-no-return-timer" k60-mount-root >/dev/null
        printf "\nInternal root with RAM-only slot marking masks and return timer.\n" >> verification.txt
        if [[ -f touch-verification.txt ]]; then
            cat touch-verification.txt >> verification.txt
            if [[ -f goodix-coordinate-probe.patch ]]; then
                printf "Stock GT9916R coordinate-mode sequence enabled for this probe.\n" >> verification.txt
            fi
        else
            printf "Power baseline kernel config preserved.\n" >> verification.txt
        fi
        sha256sum boot-mondrian-handoff.img ramdisk.cpio.lz4 sm8475-xiaomi-mondrian.dtb verification.txt > SHA256SUMS
        tar -cf - boot-mondrian-handoff.img ramdisk.cpio.lz4 sm8475-xiaomi-mondrian.dtb verification.txt SHA256SUMS
    ' | tar -xf - -C "$out"
(cd "$out" && shasum -a 256 -c SHA256SUMS)
