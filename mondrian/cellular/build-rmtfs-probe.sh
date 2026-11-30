#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
out=${1:-$repo/out/mondrian/cellular/rmtfs-probe}
mkdir -p "$out"
out=$(cd "$out" && pwd)
docker run --rm -i --mount "type=bind,src=$repo,dst=/repo,readonly" \
  --mount "type=bind,src=$repo/out/mondrian/adreno-render/firmware-mondrian,dst=/firmware,readonly" \
  --mount "type=bind,src=$out,dst=/out" \
  --mount type=volume,src=k60-mondrian-kernel,dst=/work k60-linux-dev:24.04 bash -se <<'BUILD'
set -euo pipefail
stage=$(mktemp -d); cd "$stage"
tree=/work/references/diting-ubuntu/ubuntu-diting/work
src=$tree/kernel-src; obj=$tree/kernel-obj; arch=$src/arch/arm64/kernel
sysfb=$src/drivers/gpu/drm/sysfb; goodix=$src/drivers/input/touchscreen/goodix_berlin_core.c
trial=/repo/out/mondrian/display/fullcopy60-20261130
release=/repo/out/mondrian/display/fullcopy60-release-20261130
power=/repo/out/mondrian/power/candidate
(cd "$trial" && sha256sum -c SHA256SUMS)
(cd "$release" && sha256sum -c SHA256SUMS)
(cd /firmware && sha256sum -c SHA256SUMS)
awk '$2 == "modules.tar.xz"' "$power/SHA256SUMS" | (cd "$power" && sha256sum -c -)
cp "$trial/fullcopy60.dtb" probe.dtb
mpss=/soc@0/remoteproc@4080000
[ "$(fdtget probe.dtb "$mpss" status)" = disabled ]
[ "$(fdtget probe.dtb /soc@0/ipa@3f40000 status)" = disabled ]
fdtput -t s probe.dtb "$mpss" status okay
node=/reserved-memory/rmtfs
fdtput -c probe.dtb "$node"
fdtput -t s probe.dtb "$node" compatible qcom,rmtfs-mem
fdtput -t x probe.dtb "$node" size 0 280000
fdtput -t x probe.dtb "$node" alignment 0 100000
fdtput -t x probe.dtb "$node" alloc-ranges 0 80000000 0 80000000
fdtput probe.dtb "$node" no-map
fdtput -t x probe.dtb "$node" qcom,client-id 1
fdtput -t x probe.dtb "$node" qcom,vmid f
cp "$sysfb/simpledrm.c" saved-simpledrm.c; cp "$goodix" saved-goodix.c
cp "$arch/mondrian-merge.c" saved-merge.c; cp "$arch/mondrian-mainline.dtb" saved.dtb; cp "$obj/.config" saved.config
restore() {
 cp "$stage/saved-simpledrm.c" "$sysfb/simpledrm.c"; cp "$stage/saved-goodix.c" "$goodix"
 cp "$stage/saved-merge.c" "$arch/mondrian-merge.c"; cp "$stage/saved.dtb" "$arch/mondrian-mainline.dtb"
 touch "$arch/mondrian-dtb.S"; cp "$stage/saved.config" "$obj/.config"
}
trap restore EXIT
patch --batch --forward -d "$src" -p1 < /repo/mondrian/display/desktop/sync60/simpledrm-full-copy.patch
patch --batch --forward -d "$src" -p1 < /repo/mondrian/display/goodix-report-probe.patch
patch --batch --forward -d "$src" -p1 < /repo/mondrian/display/goodix-coordinate-probe.patch
python3 - "$arch/mondrian-merge.c" "$src/drivers/remoteproc/qcom_q6v5_pas.c" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]); s=p.read_text(); old='mondrian.usb=1"'
assert s.count(old)==1
p.write_text(s.replace(old,'mondrian.usb=1 clk_ignore_unused pd_ignore_unused regulator_ignore_unused msm.separate_gpu_kms=1"'))
s=Path(sys.argv[2]).read_text().split('static const struct qcom_pas_data sm8450_mpss_resource = {',1)[1].split('};',1)[0]
assert '.auto_boot = false' in s
PY
cp "$trial/deployed.config" "$obj/.config"; cp probe.dtb "$arch/mondrian-mainline.dtb"; touch "$arch/mondrian-dtb.S"
make -C "$src" O="$obj" ARCH=arm64 -j8 KBUILD_BUILD_USER=diting KBUILD_BUILD_HOST=ubuntu-diting \
 KBUILD_BUILD_TIMESTAMP=2026-10-11 KBUILD_BUILD_VERSION=46 LOCALVERSION= Image
cmp "$trial/deployed.config" "$obj/.config"
python3 - "$obj/arch/arm64/boot/Image" <<'PY'
from pathlib import Path
import sys
assert Path(sys.argv[1]).read_bytes().count(Path('probe.dtb').read_bytes())==1
PY
mkdir modules
(cd modules && tar -xJf "$power/modules.tar.xz" ./lib/modules/7.2.10-diting/kernel/drivers/soc/qcom/rmtfs_mem.ko)
cp modules/lib/modules/7.2.10-diting/kernel/drivers/soc/qcom/rmtfs_mem.ko rmtfs_mem.ko
[ "$(modinfo -F vermagic rmtfs_mem.ko | cut -d' ' -f1)" = 7.2.10-diting ]
unpack_bootimg --boot_img "$release/boot-mondrian-abl-fullcopy60.img" --out base >/dev/null
cp "$release/k60-mount-root" hook
cat >> hook <<'SH'
units=/newroot/run/systemd
mkdir -p "$units/system.control" "$units/system/timers.target.wants" "$units/system/mondrian-return.timer.d" /newroot/run/k60-cellular
ln -sfn /dev/null "$units/system.control/k60-boot-success.service"
ln -sfn /dev/null "$units/system.control/k60-boot-success.timer"
ln -sfn /etc/systemd/system/mondrian-return.timer "$units/system/timers.target.wants/mondrian-return.timer"
printf '%s\n' '[Timer]' 'OnBootSec=' 'OnBootSec=10min' > "$units/system/mondrian-return.timer.d/95-cellular.conf"
busybox cp /k60-cellular-rmtfs_mem.ko /newroot/run/k60-cellular/rmtfs_mem.ko
SH
busybox sh -n hook
printf 'file /k60-mount-root %s/hook 0755 0 0\nfile /k60-cellular-rmtfs_mem.ko %s/rmtfs_mem.ko 0644 0 0\n' "$stage" "$stage" > overlay.list
"$obj/usr/gen_init_cpio" -t 0 overlay.list | lz4 -l -9 -c > overlay.lz4
cat base/ramdisk overlay.lz4 > ramdisk
mkbootimg --header_version 4 --kernel "$obj/arch/arm64/boot/Image" --ramdisk ramdisk --output /out/boot-mondrian-rmtfs-test.img
[ "$(stat -c %s /out/boot-mondrian-rmtfs-test.img)" -lt 201326592 ]
unpack_bootimg --boot_img /out/boot-mondrian-rmtfs-test.img --out verified > /out/verification.txt
cmp verified/ramdisk ramdisk; cmp verified/kernel "$obj/arch/arm64/boot/Image"
cp probe.dtb hook rmtfs_mem.ko /out/
cd /out; sha256sum boot-mondrian-rmtfs-test.img probe.dtb hook rmtfs_mem.ko > SHA256SUMS
BUILD
(cd "$out" && shasum -a 256 -c SHA256SUMS)
