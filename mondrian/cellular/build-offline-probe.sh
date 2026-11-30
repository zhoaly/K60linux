#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
out=${1:-$repo/out/mondrian/cellular/offline-probe}
mkdir -p "$out"
out=$(cd "$out" && pwd)
docker run --rm -i --mount "type=bind,src=$repo,dst=/repo,readonly" \
    --mount "type=bind,src=$out,dst=/out" \
    --mount type=volume,src=k60-mondrian-kernel,dst=/work,readonly \
    k60-linux-dev:24.04 bash -se <<'BUILD'
set -euo pipefail
cd "$(mktemp -d)"
trial=/repo/out/mondrian/display/fullcopy60-20261130
release=/repo/out/mondrian/display/fullcopy60-release-20261130
src=/work/references/diting-ubuntu/ubuntu-diting/work/kernel-src
(cd "$trial" && sha256sum -c SHA256SUMS)
(cd "$release" && sha256sum -c SHA256SUMS)
python3 - "$src/drivers/remoteproc/qcom_q6v5_pas.c" <<'PY'
from pathlib import Path
import sys
s = Path(sys.argv[1]).read_text().split('static const struct qcom_pas_data sm8450_mpss_resource = {', 1)[1].split('};', 1)[0]
assert '.auto_boot = false' in s
PY
cp "$trial/fullcopy60.dtb" probe.dtb
node=/soc@0/remoteproc@4080000
test "$(fdtget probe.dtb "$node" status)" = disabled
test "$(fdtget probe.dtb /soc@0/ipa@3f40000 status)" = disabled
fdtput -t s probe.dtb "$node" status okay
unpack_bootimg --boot_img "$release/boot-mondrian-abl-fullcopy60.img" --out base >/dev/null
python3 - "$trial/fullcopy60.dtb" <<'PY'
from pathlib import Path
import sys
original = Path(sys.argv[1]).read_bytes()
new = Path('probe.dtb').read_bytes()
kernel = Path('base/kernel').read_bytes()
assert len(new) <= len(original)
new += bytes(len(original) - len(new))
assert kernel.count(original) == 1
Path('kernel').write_bytes(kernel.replace(original, new, 1))
PY
cp "$release/k60-mount-root" hook
cat >> hook <<'SH'
# Temporary boot only: mask slot marking and return to the installed B slot.
units=/newroot/run/systemd
test -f /newroot/etc/systemd/system/mondrian-return.timer
mkdir -p "$units/system.control" "$units/system/timers.target.wants" "$units/system/mondrian-return.timer.d"
ln -sfn /dev/null "$units/system.control/k60-boot-success.service"
ln -sfn /dev/null "$units/system.control/k60-boot-success.timer"
ln -sfn /etc/systemd/system/mondrian-return.timer "$units/system/timers.target.wants/mondrian-return.timer"
printf '%s\n' '[Timer]' 'OnBootSec=' 'OnBootSec=10min' > "$units/system/mondrian-return.timer.d/95-modem-offline.conf"
SH
busybox sh -n hook
gen=/work/references/diting-ubuntu/ubuntu-diting/work/kernel-obj/usr/gen_init_cpio
printf 'file /k60-mount-root %s/hook 0755 0 0\n' "$PWD" > overlay.list
"$gen" -t 0 overlay.list | lz4 -l -9 -c > overlay.lz4
cat base/ramdisk overlay.lz4 > ramdisk
mkbootimg --header_version 4 --kernel kernel --ramdisk ramdisk --output /out/boot-mondrian-modem-offline.img
test "$(stat -c %s /out/boot-mondrian-modem-offline.img)" -lt 201326592
unpack_bootimg --boot_img /out/boot-mondrian-modem-offline.img --out verified > /out/verification.txt
cmp verified/ramdisk ramdisk
cmp verified/kernel kernel
cp probe.dtb hook /out/
cd /out
sha256sum boot-mondrian-modem-offline.img probe.dtb hook > SHA256SUMS
BUILD
(cd "$out" && shasum -a 256 -c SHA256SUMS)
