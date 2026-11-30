#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd)
work="$repo/out/mondrian/desktop-90hz"
base="$repo/out/mondrian/display/goodix-edge"
power="$repo/out/mondrian/power/candidate"
out=${1:-"$work/candidate"}
autorefresh=${K60_TEST_AUTOREFRESH:-0}
test "$autorefresh" = 0 || test "$autorefresh" = 1
mkdir -p "$out"
out=$(cd -- "$out" && pwd)
test -s "$work/deployed.config"
(cd "$base" && shasum -a 256 -c SHA256SUMS >&2)
(cd "$power" && awk '$2 == "boot-mondrian-power-candidate.img"' SHA256SUMS | shasum -a 256 -c)

docker run --rm \
    --env "K60_TEST_AUTOREFRESH=$autorefresh" \
    --mount "type=bind,src=$repo/mondrian/display,dst=/display,readonly" \
    --mount "type=bind,src=$work,dst=/evidence,readonly" \
    --mount "type=bind,src=$base,dst=/base,readonly" \
    --mount "type=bind,src=$power,dst=/power,readonly" \
    --mount "type=bind,src=$out,dst=/out" \
    --mount type=volume,src=k60-mondrian-kernel,dst=/work \
    k60-linux-dev:24.04 bash -ec '
    set -euo pipefail
    cd "$(mktemp -d)"
    base=/work/references/diting-ubuntu/ubuntu-diting/work
    src=$base/kernel-src
    obj=$base/kernel-obj
    arch=$src/arch/arm64/kernel
    sysfb=$src/drivers/gpu/drm/sysfb
    goodix=$src/drivers/input/touchscreen/goodix_berlin_core.c
    inputs=/display/desktop/refresh90
    test ! -e "$sysfb/k60-abl90.h"

    cp "$sysfb/simpledrm.c" original-simpledrm.c
    cp "$goodix" original-goodix.c
    cp "$arch/mondrian-merge.c" original-merge.c
    cp "$arch/mondrian-mainline.dtb" original-dtb
    cp "$obj/.config" original.config
    restore() {
        cp original-simpledrm.c "$sysfb/simpledrm.c"
        cp original-goodix.c "$goodix"
        cp original-merge.c "$arch/mondrian-merge.c"
        cp original-dtb "$arch/mondrian-mainline.dtb"
        cp original.config "$obj/.config"
        if test -e "$sysfb/k60-abl90.h"; then unlink "$sysfb/k60-abl90.h"; fi
    }
    trap restore EXIT

    patch --batch --forward -d "$src" -p1 < "$inputs/simpledrm.patch"
    cp "$inputs/k60-abl90.h" "$sysfb/"
    patch --batch --forward -d "$src" -p1 < /display/goodix-report-probe.patch
    patch --batch --forward -d "$src" -p1 < /display/goodix-coordinate-probe.patch
    cp /evidence/deployed.config "$obj/.config"
    python3 - "$arch/mondrian-merge.c" <<"PY"
from pathlib import Path
import sys
p = Path(sys.argv[1])
text = p.read_text()
old = "mondrian.usb=1\""
if text.count(old) != 1:
    raise SystemExit("Unexpected handoff boot argument")
p.write_text(text.replace(old, "mondrian.usb=1 clk_ignore_unused pd_ignore_unused regulator_ignore_unused\""))
PY
    cp /base/sm8475-xiaomi-mondrian.dtb mode90.dtb
    fdtput mode90.dtb /chosen/framebuffer@b8000000 xiaomi,abl-90hz-test
    fdtget -p mode90.dtb /chosen/framebuffer@b8000000 | grep -qx xiaomi,abl-90hz-test
    if test "$K60_TEST_AUTOREFRESH" = 1; then
        fdtput mode90.dtb /chosen/framebuffer@b8000000 xiaomi,abl-autorefresh-test
    fi
    cp mode90.dtb "$arch/mondrian-mainline.dtb"
    # Kbuild does not track this generated .incbin dependency.
    touch "$arch/mondrian-dtb.S"

    make -C "$src" O="$obj" ARCH=arm64 -j8 KBUILD_BUILD_USER=diting KBUILD_BUILD_HOST=ubuntu-diting \
        KBUILD_BUILD_TIMESTAMP=2026-10-11 KBUILD_BUILD_VERSION=46 LOCALVERSION= Image
    python3 - "$obj/arch/arm64/boot/Image" mode90.dtb <<"PY"
from pathlib import Path
import sys
image, dtb = (Path(name).read_bytes() for name in sys.argv[1:])
if image.count(dtb) != 1:
    raise SystemExit("Candidate kernel must embed the validated DTB exactly once")
PY
    nm "$obj/vmlinux" > kernel-symbols.txt
    grep -Eq " [tT] k60_atomic_commit_tail$" kernel-symbols.txt
    grep -Eq " [tT] goodix_berlin_irq$" kernel-symbols.txt
    unpack_bootimg --boot_img /base/boot-mondrian-handoff.img --out original
    unpack_bootimg --boot_img /power/boot-mondrian-power-candidate.img --out power
    power_bytes=$(stat -c %s power/ramdisk)
    cmp -n "$power_bytes" power/ramdisk original/ramdisk
    tail -c "+$((power_bytes + 1))" original/ramdisk | lz4 -dc > original-overlay.cpio
    cpio -i --quiet --to-stdout k60-mount-root < original-overlay.cpio > original-mount-root
    test -s original-mount-root
    grep -q /run/systemd/system.control/k60-boot-success.service original-mount-root
    cp original-mount-root k60-mount-root
    cat >> k60-mount-root <<"SH"

mkdir -p /newroot/run/systemd/system/mondrian-return.timer.d
printf "%s\n" "[Timer]" "OnBootSec=" "OnBootSec=12min" \
    > /newroot/run/systemd/system/mondrian-return.timer.d/90-desktop90.conf
cp /k60-refresh-control.py /newroot/run/k60-refresh-control.py
mount -o bind /newroot/run/k60-refresh-control.py /newroot/usr/local/libexec/k60-abl-display/control.py
SH
    if test "$K60_TEST_AUTOREFRESH" = 1; then
        cat >> k60-mount-root <<"SH"
ln -sfn /dev/null /newroot/run/systemd/system.control/k60-phosh.service
SH
    fi
    busybox sh -n k60-mount-root
    cp /display/abl-control/control.py k60-refresh-control.py
    python3 -m py_compile k60-refresh-control.py
    printf "file /k60-mount-root %s/k60-mount-root 0755 0 0\nfile /k60-refresh-control.py %s/k60-refresh-control.py 0644 0 0\n" \
        "$PWD" "$PWD" > overlay.list
    "$obj/usr/gen_init_cpio" -t 0 overlay.list | lz4 -l -9 -c > overlay.cpio.lz4
    cat original/ramdisk overlay.cpio.lz4 > ramdisk
    mkbootimg --header_version 4 --kernel "$obj/arch/arm64/boot/Image" --ramdisk ramdisk \
        --output /out/boot-mondrian-abl90-test.img
    unpack_bootimg --boot_img /out/boot-mondrian-abl90-test.img --out verified > /out/verification.txt
    cmp verified/ramdisk ramdisk
    cmp verified/kernel "$obj/arch/arm64/boot/Image"
    test "$(stat -c %s /out/boot-mondrian-abl90-test.img)" -lt 201326592
    cp mode90.dtb /out/
    cp "$obj/.config" /out/kernel.config
    cp k60-refresh-control.py /out/
    cp k60-mount-root /out/
    cd /out
    sha256sum boot-mondrian-abl90-test.img mode90.dtb kernel.config k60-refresh-control.py k60-mount-root > SHA256SUMS
    cd - >/dev/null
'
(cd "$out" && shasum -a 256 -c SHA256SUMS)
