#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd)
out=${1:-$repo/out/mondrian/adreno-persistent}
mkdir -p "$out"
out=$(cd "$out" && pwd)

docker run --rm -i \
    --mount "type=bind,src=$repo,dst=/repo,readonly" \
    --mount "type=bind,src=$out,dst=/out" \
    k60-linux-dev:24.04 bash -se <<'BUILD'
set -euo pipefail
cd "$(mktemp -d)"
work=$PWD
export TZ=UTC
formal=/repo/out/mondrian/display/boot-b-candidate
adreno=/repo/out/mondrian/adreno-render/candidate-mondrian
power=/repo/out/mondrian/power
desktop=/repo/mondrian/display/desktop
abl=/repo/mondrian/display/abl-control
formal_image=boot-mondrian-display-candidate.img
adreno_image=boot-mondrian-adreno-test.img
normal=boot-mondrian-adreno-persistent.img
test_image=boot-mondrian-adreno-persistent-test.img
(cd "$formal" && sha256sum -c SHA256SUMS)
(cd "$adreno" && sha256sum -c SHA256SUMS)
(cd "$adreno/modules-builtin" && sha256sum -c SHA256SUMS)
unpack_bootimg --boot_img "$formal/$formal_image" --out formal
unpack_bootimg --boot_img "$adreno/$adreno_image" --out adreno
test "$(sha256sum adreno/kernel | cut -d ' ' -f1)" = "$(cat "$adreno/modules-builtin/kernel.sha256")"
lz4 -dc formal/ramdisk > formal.cpio

# Read the last effective mount hook from the concatenated newc archives.
python3 - <<'PY'
from pathlib import Path

data = Path('formal.cpio').read_bytes()
position = 0
files = {}
while position < len(data):
    if data[position] == 0:
        position += 1
        continue
    header = data[position:position + 110]
    if header[:6] != b'070701':
        raise ValueError(f'Invalid newc header at {position}')
    size = int(header[54:62], 16)
    name_size = int(header[94:102], 16)
    name = data[position + 110:position + 109 + name_size].decode().lstrip('./')
    start = (position + 110 + name_size + 3) & ~3
    if name in ('k60-mount-root', 'k60-no-return-timer'):
        files[name] = data[start:start + size]
    position = (start + size + 3) & ~3

assert files['k60-no-return-timer'] == b''
Path('original-mount-root').write_bytes(files['k60-mount-root'])
PY
cmp original-mount-root /repo/mondrian/ubuntu-ram/mount-internal-root

mkdir -p overlay/k60-adreno-profile
profile=$work/overlay/k60-adreno-profile
install -m 0755 "$desktop/adreno/load-persistent-profile" "$profile/load"
install -m 0755 "$desktop/adreno/start-persistent.sh" "$desktop/start-phosh.sh" "$profile/"
install -m 0644 "$desktop/adreno/persistent-phosh.conf" "$desktop/phoc.ini" "$profile/"
install -m 0644 "$desktop/k60-phosh.service" "$desktop/k60-phosh-refresh.service" "$abl/k60-abl-display.service" "$abl/control.py" "$profile/"
install -m 0755 "$abl/system-sleep" /repo/out/mondrian/phosh-60hz/abl-display "$profile/"

# The tested Adreno kernel links the MDT loader into vmlinux. Refresh
# dependency indexes for the deployed power modules using its built-in table.
version=7.2.10-diting
mkdir module-root
module_archive=$power/candidate/power-modules.tar.xz
test "$(sha256sum "$module_archive" | cut -d ' ' -f1)" = "$(cut -d ' ' -f1 "$power/candidate/power-modules.sha256")"
tar -xJf "$module_archive" -C module-root
modules=$work/module-root/lib/modules/$version
printf '%s  %s\n' 2ae0e79f7d081d231f7f1f1ac7ffd8caa794461996d580c478736e44e2f4aa26 \
    "$power/qcom_battmgr-fixed.ko" | sha256sum -c -
install -m 0644 "$power/qcom_battmgr-fixed.ko" "$modules/kernel/drivers/power/supply/qcom_battmgr.ko"
mdt=kernel/drivers/soc/qcom/mdt_loader.ko
grep -Fxq "$mdt" "$adreno/modules-builtin/modules.builtin"
rm "$modules/$mdt"
sed -i "\|^$mdt\$|d" "$modules/modules.order"
install -m 0644 "$adreno/modules-builtin/modules.builtin" "$adreno/modules-builtin/modules.builtin.modinfo" "$modules/"
depmod -b "$work/module-root" "$version"
modprobe -d "$work/module-root" -S "$version" --show-depends qcom_q6v5_pas > module-dependencies.txt
grep -q '/qcom_q6v5_pas.ko' module-dependencies.txt
if grep -q 'mdt_loader\.ko' module-dependencies.txt; then exit 1; fi
modprobe -d "$work/module-root" -S "$version" --show-depends mdt_loader | tee -a module-dependencies.txt | grep -qx 'builtin mdt_loader'
mv "$modules" "$profile/modules"
cat > "$profile/bindings" <<'FILES'
k60-phosh.service etc/systemd/system/k60-phosh.service
k60-phosh-refresh.service etc/systemd/system/k60-phosh-refresh.service
k60-abl-display.service etc/systemd/system/k60-abl-display.service
control.py usr/local/libexec/k60-abl-display/control.py
abl-display usr/local/libexec/k60-abl-display/abl-display
system-sleep usr/lib/systemd/system-sleep/k60-abl-display
modules usr/lib/modules/7.2.10-diting
FILES

cp original-mount-root overlay/k60-mount-root
cat >> overlay/k60-mount-root <<'SH'

if ! /k60-adreno-profile/load /newroot; then
    printf '<3>mondrian-ubuntu: Adreno desktop profile setup failed\n' > /dev/kmsg
fi
SH
chmod 0755 overlay/k60-mount-root
busybox sh -n overlay/k60-mount-root
busybox sh -n "$profile/load"
sh -n "$profile/start-persistent.sh"
cp overlay/k60-mount-root persistent-mount-root

pack_overlay() {
    (cd "$1" && find . -exec touch -t 197001010000 {} + &&
        find . -mindepth 1 -print0 | LC_ALL=C sort -z |
        cpio --null --quiet --reproducible --owner 0:0 -o -H newc | lz4 -l -9 -c) > "$2"
}

pack_overlay overlay profile.cpio.lz4
mkdir trial
cp persistent-mount-root trial/k60-mount-root
cat >> trial/k60-mount-root <<'SH'

# Fastboot loads this overlay with the same desktop profile as the release.
test -f /newroot/etc/systemd/system/mondrian-return.timer
units=/newroot/run/systemd
mkdir -p "$units/system.control" "$units/system/timers.target.wants" "$units/system/mondrian-return.timer.d"
ln -s /dev/null "$units/system.control/k60-boot-success.service"
ln -s /dev/null "$units/system.control/k60-boot-success.timer"
ln -s /etc/systemd/system/mondrian-return.timer "$units/system/timers.target.wants/mondrian-return.timer"
printf '%s\n' '[Timer]' 'OnBootSec=' 'OnBootSec=10min' > "$units/system/mondrian-return.timer.d/90-adreno.conf"
SH
chmod 0755 trial/k60-mount-root
busybox sh -n trial/k60-mount-root
pack_overlay trial trial.cpio.lz4
cat formal/ramdisk profile.cpio.lz4 > persistent.ramdisk
cat persistent.ramdisk trial.cpio.lz4 > trial.ramdisk

for pair in "persistent:$normal" "trial:$test_image"; do
    variant=${pair%%:*}
    image=${pair#*:}
    mkbootimg --header_version 4 --kernel adreno/kernel --ramdisk "$variant.ramdisk" --output "$image"
    unpack_bootimg --boot_img "$image" --out "check-$variant" > "$variant-header.txt"
    cmp adreno/kernel "check-$variant/kernel"
    cmp "$variant.ramdisk" "check-$variant/ramdisk"
    test "$(stat -c %s "$image")" -lt 201326592
done

lz4 -dc profile.cpio.lz4 | cpio -it --quiet > profile-files.txt
if grep -q 'k60-boot-success\|mondrian-return.timer' profile-files.txt; then exit 1; fi
test "$(lz4 -dc trial.cpio.lz4 | cpio -it --quiet)" = k60-mount-root
size=$(stat -c %s "$normal")
digest=$(sha256sum "$normal" | cut -d ' ' -f1)
python3 - "$formal/k60-mark-slot-healthy" "$size" "$digest" <<'PY'
from pathlib import Path
import sys

original = Path(sys.argv[1]).read_text()
begin = original.index('digest=$(head -c')
end = original.index('exec /usr/local/libexec/k60-mark-slot-success')
previous_policy = original[begin:end].strip()
size, digest = sys.argv[2:]
policy = (
    f'digest=$(head -c {size} /dev/sde43 | sha256sum)\n'
    f'if [[ ${{digest%% *}} != {digest} ]]; then\n'
    + '\n'.join('  ' + line for line in previous_policy.splitlines())
    + '\nfi\n'
)
Path('k60-mark-slot-healthy').write_text(original[:begin] + policy + original[end:])
Path('verify-image-policy').write_text(policy.replace('/dev/sde43', '"$1"'))
PY
chmod 0755 k60-mark-slot-healthy
bash -n k60-mark-slot-healthy
bash -euo pipefail verify-image-policy "$normal"
bash -euo pipefail verify-image-policy "$formal/$formal_image"
bash -euo pipefail verify-image-policy "$power/candidate/boot-mondrian-power-candidate.img"
if bash -euo pipefail verify-image-policy "$test_image"; then exit 1; fi
if bash -euo pipefail verify-image-policy "$adreno/$adreno_image"; then exit 1; fi

{
    printf 'Persistent image bytes: %s\n' "$size"
    printf 'Adreno kernel SHA-256: '
    sha256sum adreno/kernel | cut -d ' ' -f1
    printf 'Original formal ramdisk SHA-256: '
    sha256sum formal/ramdisk | cut -d ' ' -f1
    printf 'Shared desktop overlay SHA-256: '
    sha256sum profile.cpio.lz4 | cut -d ' ' -f1
    printf '%s\n' 'Both images contain the same tested kernel and desktop overlay.' \
        'Only the temporary twin adds slot marking masks and a 10-minute return timer.' \
        'Power module indexes resolve ADSP against the built-in MDT loader.' \
        'Image policy accepted the release and both rollback images, and rejected both temporary probes.'
} > verification.txt
install -m 0644 "$normal" "$test_image" persistent-header.txt trial-header.txt profile-files.txt verification.txt module-dependencies.txt /out/
install -m 0755 k60-mark-slot-healthy /out/
mkdir -p /out/profile
cp -a "$profile/." /out/profile/
cp persistent-mount-root /out/persistent-mount-root
cp trial/k60-mount-root /out/trial-mount-root
cd /out
sha256sum "$normal" "$test_image" k60-mark-slot-healthy verification.txt > SHA256SUMS
BUILD
(cd "$out" && shasum -a 256 -c SHA256SUMS)
