#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd)
out=${1:-"$repo/out/mondrian/display/ppdone60-20261130"}
variant=${K60_DISPLAY_TRIAL:-sync60}
case "$variant" in
    sync60|fullcopy60) ;;
    *) printf 'Unknown display trial %s\n' "$variant" >&2; exit 2 ;;
esac
out=$(cd "$out" && pwd)
firmware="$repo/out/mondrian/adreno-render/firmware-mondrian"
release="$repo/out/mondrian/audio/persistent"
(cd "$release" && shasum -a 256 -c SHA256SUMS)
(cd "$firmware" && shasum -a 256 -c SHA256SUMS)
test -s "$out/deployed.config"

docker run --rm -i \
    --env "K60_DISPLAY_TRIAL=$variant" \
    --mount "type=bind,src=$repo/mondrian/display,dst=/display,readonly" \
    --mount "type=bind,src=$release,dst=/release,readonly" \
    --mount "type=bind,src=$firmware,dst=/firmware,readonly" \
    --mount "type=bind,src=$out,dst=/out" \
    --mount type=volume,src=k60-mondrian-kernel,dst=/work \
    k60-linux-dev:24.04 bash -se <<'BUILD'
set -euo pipefail
cd "$(mktemp -d)"
tree=/work/references/diting-ubuntu/ubuntu-diting/work
src=$tree/kernel-src
obj=$tree/kernel-obj
arch=$src/arch/arm64/kernel
sysfb=$src/drivers/gpu/drm/sysfb
goodix=$src/drivers/input/touchscreen/goodix_berlin_core.c
unpack_bootimg --boot_img /release/boot-mondrian-audio.img --out release
test ! -e "$sysfb/k60-abl90.h"

cp "$sysfb/simpledrm.c" saved-simpledrm.c
cp "$goodix" saved-goodix.c
cp "$arch/mondrian-merge.c" saved-merge.c
cp "$arch/mondrian-mainline.dtb" saved.dtb
cp "$obj/.config" saved.config
restore() {
    cp saved-simpledrm.c "$sysfb/simpledrm.c"
    cp saved-goodix.c "$goodix"
    cp saved-merge.c "$arch/mondrian-merge.c"
    cp saved.dtb "$arch/mondrian-mainline.dtb"
    touch "$arch/mondrian-dtb.S"
    cp saved.config "$obj/.config"
    rm -f "$sysfb/k60-abl90.h"
}
trap restore EXIT

dtb=$K60_DISPLAY_TRIAL.dtb
python3 - "$dtb" <<'PY'
from pathlib import Path
from struct import unpack_from
import sys
kernel = Path("release/kernel").read_bytes()
magic = b"\xd0\x0d\xfe\xed"
dtbs = []
offset = kernel.find(magic)
while offset >= 0:
    if offset + 40 <= len(kernel):
        size, nodes, strings, _, version, _, _, nstrings, nnodes = unpack_from(">9I", kernel, offset + 4)
        if 40 <= nodes < size and 40 <= strings < size and nodes + nnodes <= size \
                and strings + nstrings <= size and version == 17 and size < 1_000_000:
            dtb = kernel[offset:offset + size]
            if b"xiaomi,mondrian\0" in dtb:
                dtbs.append(dtb)
    offset = kernel.find(magic, offset + 4)
if len(dtbs) != 1:
    raise SystemExit(f"Expected one formal Mondrian DTB, found {len(dtbs)}")
Path(sys.argv[1]).write_bytes(dtbs[0])
PY
framebuffer=/chosen/framebuffer@b8000000
fdtget -p "$dtb" "$framebuffer"
if [ "$K60_DISPLAY_TRIAL" = sync60 ]; then
    fdtput "$dtb" "$framebuffer" xiaomi,abl-sync60-test
    patch --batch --forward -d "$src" -p1 < /display/desktop/refresh90/simpledrm.patch
    install -m 0644 /display/desktop/refresh90/k60-abl90.h "$sysfb/k60-abl90.h"
    feature_symbol=k60_atomic_commit_tail
else
    fdtput "$dtb" "$framebuffer" xiaomi,abl-full-copy-test
    patch --batch --forward -d "$src" -p1 < /display/desktop/sync60/simpledrm-full-copy.patch
    feature_symbol=simpledrm_primary_plane_atomic_check
fi
test "$(fdtget "$dtb" /soc@0/gpu@3d00000 status)" = okay

patch --batch --forward -d "$src" -p1 < /display/goodix-report-probe.patch
patch --batch --forward -d "$src" -p1 < /display/goodix-coordinate-probe.patch
python3 - "$arch/mondrian-merge.c" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
text = p.read_text()
marker = 'mondrian.usb=1"'
if text.count(marker) != 1:
    raise SystemExit("Unexpected handoff boot argument")
p.write_text(text.replace(marker, 'mondrian.usb=1 clk_ignore_unused pd_ignore_unused regulator_ignore_unused msm.separate_gpu_kms=1"'))
PY
cp /out/deployed.config "$obj/.config"
grep -qx 'CONFIG_DRM_MSM=y' "$obj/.config"
grep -qx 'CONFIG_DRM_SIMPLEDRM=y' "$obj/.config"
grep -qx 'CONFIG_EXTRA_FIRMWARE_DIR="/firmware"' "$obj/.config"
cp "$dtb" "$arch/mondrian-mainline.dtb"
touch "$arch/mondrian-dtb.S"
make -C "$src" O="$obj" ARCH=arm64 -j8 KBUILD_BUILD_USER=diting KBUILD_BUILD_HOST=ubuntu-diting \
    KBUILD_BUILD_TIMESTAMP=2026-10-11 KBUILD_BUILD_VERSION=46 LOCALVERSION= Image
test "$(cat "$obj/include/config/kernel.release")" = 7.2.10-diting
test "$("$src/scripts/diffconfig" /out/deployed.config "$obj/.config")" = ''
nm "$obj/vmlinux" > symbols
grep -Eq " [tT] ${feature_symbol}$" symbols
grep -Eq ' [tT] msm_gpu_probe$' symbols
cp "$obj/arch/arm64/boot/Image" kernel
python3 - "$dtb" <<'PY'
from pathlib import Path
import sys
assert Path("kernel").read_bytes().count(Path(sys.argv[1]).read_bytes()) == 1
PY

# Append an initramfs overlay to the installed audio image's existing profiles.
lz4 -dc release/ramdisk > release.cpio
python3 - <<'PY'
from pathlib import Path
data = Path("release.cpio").read_bytes()
position = 0
hook = None
while position < len(data):
    if not data[position]:
        position += 1
        continue
    header = data[position:position + 110]
    if header[:6] != b"070701":
        raise ValueError(f"Invalid newc header at {position}")
    size = int(header[54:62], 16)
    length = int(header[94:102], 16)
    end = position + 110 + length
    start = (end + 3) & ~3
    name = data[position + 110:end - 1].decode().lstrip("./")
    if name == "k60-mount-root":
        hook = data[start:start + size]
    position = (start + size + 3) & ~3
assert hook and b"k60-adreno-profile/load" in hook
Path("k60-mount-root").write_bytes(hook.rstrip() + b"\n")
PY
cat /display/desktop/sync60/mount-overlay.sh >> k60-mount-root
busybox sh -n k60-mount-root
printf 'file /k60-mount-root %s/k60-mount-root 0755 0 0\n' "$PWD" > overlay.list
"$obj/usr/gen_init_cpio" -t 0 overlay.list | lz4 -l -9 -c > overlay.lz4
cat release/ramdisk overlay.lz4 > ramdisk
image=/out/boot-mondrian-abl-$K60_DISPLAY_TRIAL-test.img
mkbootimg --header_version 4 --kernel kernel --ramdisk ramdisk --output "$image"
unpack_bootimg --boot_img "$image" --out verified > /out/header.txt
cmp verified/kernel kernel
cmp verified/ramdisk ramdisk
cmp -n "$(stat -c %s release/ramdisk)" release/ramdisk verified/ramdisk
test "$(stat -c %s "$image")" -lt 201326592
cp "$dtb" k60-mount-root /out/
(cd /out && sha256sum "${image##*/}" "$dtb" k60-mount-root header.txt > SHA256SUMS)
BUILD
(cd "$out" && shasum -a 256 -c SHA256SUMS)
