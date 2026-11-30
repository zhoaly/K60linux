#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
out=${1:-$repo/out/mondrian/cellular/persistent}
mkdir -p "$out"
out=$(cd "$out" && pwd)
docker run --rm -i --mount "type=bind,src=$repo,dst=/repo,readonly" \
  --mount "type=bind,src=$out,dst=/out" \
  --mount type=volume,src=k60-mondrian-kernel,dst=/work,readonly k60-linux-dev:24.04 bash -se <<'BUILD'
set -euo pipefail
cd "$(mktemp -d)"
ipa=/repo/out/mondrian/cellular/ipa-probe
release=/repo/out/mondrian/display/fullcopy60-release-20261130
units=/repo/mondrian/cellular/units
(cd "$ipa" && sha256sum -c SHA256SUMS)
(cd "$release" && sha256sum -c SHA256SUMS)
unpack_bootimg --boot_img "$ipa/boot-mondrian-ipa-test.img" --out ipa >/dev/null
unpack_bootimg --boot_img "$release/boot-mondrian-abl-fullcopy60.img" --out base >/dev/null
lz4 -dc base/ramdisk > base.rd
python3 - <<'PY'
from pathlib import Path
assert b'k60-no-return-timer\x00' in Path('base.rd').read_bytes()
PY
cp "$release/k60-mount-root" hook
cat >> hook <<'SH'

cell_run=/newroot/run
mkdir -p "$cell_run/k60-cellular" "$cell_run/systemd/system/multi-user.target.wants" \
    "$cell_run/systemd/system/rmtfs.service.d" "$cell_run/systemd/system/tqftpserv.service.d"
for m in rmtfs_mem ipa rmnet; do busybox cp "/k60-cellular-$m.ko" "$cell_run/k60-cellular/$m.ko"; done
for u in k60-cellular-firmware.service k60-cellular-modules.service k60-modem-start.service; do
    busybox cp "/k60-cellular-$u" "$cell_run/systemd/system/$u"
    ln -s "../$u" "$cell_run/systemd/system/multi-user.target.wants/$u"
done
busybox cp /k60-cellular-rmtfs-override.conf "$cell_run/systemd/system/rmtfs.service.d/50-k60.conf"
busybox cp /k60-cellular-tqftpserv-override.conf "$cell_run/systemd/system/tqftpserv.service.d/50-k60.conf"
ln -s /usr/lib/systemd/system/rmtfs.service "$cell_run/systemd/system/multi-user.target.wants/rmtfs.service"
ln -s /usr/lib/systemd/system/tqftpserv.service "$cell_run/systemd/system/multi-user.target.wants/tqftpserv.service"
SH
busybox sh -n hook
if grep -Eq 'system\.control|mondrian-return\.timer\.d' hook; then exit 1; fi
{
printf 'file /k60-mount-root %s/hook 0755 0 0\n' "$PWD"
for m in rmtfs_mem ipa rmnet; do printf 'file /k60-cellular-%s.ko %s/%s.ko 0644 0 0\n' "$m" "$ipa" "$m"; done
for u in k60-cellular-firmware.service k60-cellular-modules.service k60-modem-start.service rmtfs-override.conf tqftpserv-override.conf; do
    printf 'file /k60-cellular-%s %s/%s 0644 0 0\n' "$u" "$units" "$u"
done
} > overlay.list
/work/references/diting-ubuntu/ubuntu-diting/work/kernel-obj/usr/gen_init_cpio -t 0 overlay.list | lz4 -l -9 -c > overlay.lz4
cat base/ramdisk overlay.lz4 > ramdisk
image=/out/boot-mondrian-cellular.img
mkbootimg --header_version 4 --kernel ipa/kernel --ramdisk ramdisk --output "$image"
[ "$(stat -c %s "$image")" -lt 201326592 ]
unpack_bootimg --boot_img "$image" --out verified > /out/header.txt
cmp verified/kernel ipa/kernel; cmp verified/ramdisk ramdisk
digest=$(sha256sum "$image" | cut -d ' ' -f1)
bytes=$(stat -c %s "$image")
python3 - "$bytes" "$digest" <<'PY'
from pathlib import Path
import sys
before = Path("/repo/out/mondrian/display/fullcopy60-release-20261130/k60-mark-slot-healthy").read_text()
start = before.index("digest=$(head -c")
finish = before.index("exec /usr/local/libexec/k60-mark-slot-success")
length, checksum = sys.argv[1:]
policy = (
    f"digest=$(head -c {length} /dev/sde43 | sha256sum)\n"
    f"if [[ ${{digest%% *}} != {checksum} ]]; then\n"
    + "\n".join("  " + line for line in before[start:finish].strip().splitlines())
    + "\nfi\n"
)
Path("k60-mark-slot-healthy").write_text(before[:start] + policy + before[finish:])
Path("verify-image-policy").write_text(policy.replace("/dev/sde43", '"$1"'))
PY
bash -n k60-mark-slot-healthy
bash -euo pipefail verify-image-policy "$image"
bash -euo pipefail verify-image-policy "$release/boot-mondrian-abl-fullcopy60.img"
if bash -euo pipefail verify-image-policy "$ipa/boot-mondrian-ipa-test.img"; then exit 1; fi
install -m 0755 k60-mark-slot-healthy /out/
install -m 0644 hook /out/k60-mount-root
cd /out; sha256sum boot-mondrian-cellular.img k60-mark-slot-healthy k60-mount-root header.txt > SHA256SUMS
printf 'IMAGE_SHA256=%s\nIMAGE_BYTES=%s\n' "$digest" "$bytes"
BUILD
(cd "$out" && shasum -a 256 -c SHA256SUMS)