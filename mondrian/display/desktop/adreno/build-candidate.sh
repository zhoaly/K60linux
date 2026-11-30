#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd)
base="$repo/out/mondrian/display/goodix-edge"
power="$repo/out/mondrian/power/candidate"
config="$repo/out/mondrian/desktop-90hz/deployed.config"
firmware="${K60_ADRENO_FIRMWARE:-$repo/out/mondrian/adreno-render/firmware}"
out=${1:-"$repo/out/mondrian/adreno-render/candidate"}
mkdir -p "$out"
out=$(cd -- "$out" && pwd)
test -s "$config"
(cd "$base" && shasum -a 256 -c SHA256SUMS)
(cd "$power" && awk '$2 == "boot-mondrian-power-candidate.img"' SHA256SUMS | shasum -a 256 -c)
(cd "$firmware" && shasum -a 256 -c SHA256SUMS)

docker run --rm -i \
    --mount "type=bind,src=$repo/mondrian/display,dst=/display,readonly" \
    --mount "type=bind,src=$config,dst=/deployed.config,readonly" \
    --mount "type=bind,src=$base,dst=/base,readonly" \
    --mount "type=bind,src=$power,dst=/power,readonly" \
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
goodix=$src/drivers/input/touchscreen/goodix_berlin_core.c

cp "$goodix" original-goodix.c
cp "$arch/mondrian-merge.c" original-merge.c
cp "$arch/mondrian-mainline.dtb" original-dtb
cp "$obj/.config" original.config
restore() {
    cp original-goodix.c "$goodix"
    cp original-merge.c "$arch/mondrian-merge.c"
    cp original-dtb "$arch/mondrian-mainline.dtb"
    cp original.config "$obj/.config"
}
trap restore EXIT

patch --batch --forward -d "$src" -p1 < /display/goodix-report-probe.patch
patch --batch --forward -d "$src" -p1 < /display/goodix-coordinate-probe.patch
cp /deployed.config "$obj/.config"
gpu_flags=(--enable QCOM_LLCC --enable QCOM_OCMEM --enable SM_GPUCC_8450 --enable DRM_MSM --disable DRM_MSM_MDP4
    --disable DRM_MSM_MDP5 --disable DRM_MSM_DPU --disable DRM_MSM_GPU_SUDO)
zap=qcom/sm8450/a730_zap.mbn
board_zap=qcom/sm8475/Xiaomi/mondrian/a730_zap
if test -f "/firmware/$board_zap.mdt"; then
    zap=$board_zap.mdt
elif test -f "/firmware/$board_zap.mbn"; then
    zap=$board_zap.mbn
fi
fw_names="qcom/a730_sqe.fw qcom/gmu_gen70000.bin $zap"
for segment in /firmware/"${zap%.*}".b[0-9][0-9]; do
    if test -f "$segment"; then fw_names="$fw_names ${segment#/firmware/}"; fi
done
"$src/scripts/config" --file "$obj/.config" "${gpu_flags[@]}" \
    --set-str EXTRA_FIRMWARE "$fw_names" --set-str EXTRA_FIRMWARE_DIR /firmware
make -C "$src" O="$obj" ARCH=arm64 olddefconfig
grep -E 'CONFIG_(DRM_MSM(=|_KMS|_DPU)|SM_GPUCC_8450|QCOM_LLCC|QCOM_OCMEM)' "$obj/.config"
grep -qx 'CONFIG_DRM_MSM=y' "$obj/.config"
grep -qx 'CONFIG_SM_GPUCC_8450=y' "$obj/.config"
grep -qx 'CONFIG_DRM_SIMPLEDRM=y' "$obj/.config"
grep -qx '# CONFIG_DRM_MSM_DPU is not set' "$obj/.config"
if grep -qx 'CONFIG_DRM_MSM_KMS=y' "$obj/.config"; then exit 1; fi

python3 - "$arch/mondrian-merge.c" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
source = p.read_text()
old = 'mondrian.usb=1"'
if source.count(old) != 1:
    raise SystemExit("Unexpected handoff boot argument")
p.write_text(source.replace(old, 'mondrian.usb=1 clk_ignore_unused pd_ignore_unused regulator_ignore_unused msm.separate_gpu_kms=1"'))
PY
cp /base/sm8475-xiaomi-mondrian.dtb adreno.dtb
gpu=/soc@0/gpu@3d00000
mdss=/soc@0/display-subsystem@ae00000
test "$(fdtget adreno.dtb "$gpu" status)" = disabled
test "$(fdtget adreno.dtb "$mdss" status)" = disabled
fdtput -t s adreno.dtb "$gpu" status okay
fdtput -t s adreno.dtb "$gpu/zap-shader" firmware-name "$zap"
cp adreno.dtb "$arch/mondrian-mainline.dtb"
# Kbuild does not track this generated .incbin dependency.
touch "$arch/mondrian-dtb.S"
make -C "$src" O="$obj" ARCH=arm64 -j8 KBUILD_BUILD_USER=diting KBUILD_BUILD_HOST=ubuntu-diting \
    KBUILD_BUILD_TIMESTAMP=2026-10-11 KBUILD_BUILD_VERSION=46 LOCALVERSION= Image
python3 - "$obj/arch/arm64/boot/Image" adreno.dtb <<'PY'
from pathlib import Path
import sys
image, dtb = (Path(name).read_bytes() for name in sys.argv[1:])
if image.count(dtb) != 1:
    raise SystemExit("Validated GPU DTB is missing from the kernel image")
PY
nm "$obj/vmlinux" > kernel-symbols.txt
grep -Eq ' [tT] msm_gpu_probe$' kernel-symbols.txt

unpack_bootimg --boot_img /base/boot-mondrian-handoff.img --out base
unpack_bootimg --boot_img /power/boot-mondrian-power-candidate.img --out power
power_bytes=$(stat -c %s power/ramdisk)
cmp -n "$power_bytes" power/ramdisk base/ramdisk
tail -c "+$((power_bytes + 1))" base/ramdisk | lz4 -dc > base-overlay.cpio
cpio -i --quiet --to-stdout k60-mount-root < base-overlay.cpio > k60-mount-root
grep -q /run/systemd/system.control/k60-boot-success.service k60-mount-root
cat >> k60-mount-root <<'SH'

mkdir -p /newroot/run/systemd/system/mondrian-return.timer.d
printf '%s\n' '[Timer]' 'OnBootSec=' 'OnBootSec=10min' \
    > /newroot/run/systemd/system/mondrian-return.timer.d/90-adreno.conf
ln -sfn /dev/null /newroot/run/systemd/system.control/k60-phosh.service
SH
busybox sh -n k60-mount-root
printf 'file /k60-mount-root %s/k60-mount-root 0755 0 0\n' "$PWD" > overlay.list
"$obj/usr/gen_init_cpio" -t 0 overlay.list | lz4 -l -9 -c > overlay.cpio.lz4
cat base/ramdisk overlay.cpio.lz4 > ramdisk
image=/out/boot-mondrian-adreno-test.img
mkbootimg --header_version 4 --kernel "$obj/arch/arm64/boot/Image" --ramdisk ramdisk --output "$image"
unpack_bootimg --boot_img "$image" --out verified > /out/verification.txt
cmp verified/ramdisk ramdisk
cmp verified/kernel "$obj/arch/arm64/boot/Image"
test "$(stat -c %s "$image")" -lt 201326592
cp adreno.dtb k60-mount-root /out/
cp "$obj/.config" /out/kernel.config
cd /out
sha256sum boot-mondrian-adreno-test.img adreno.dtb k60-mount-root kernel.config > SHA256SUMS
cd - >/dev/null
BUILD
(cd "$out" && shasum -a 256 -c SHA256SUMS)
