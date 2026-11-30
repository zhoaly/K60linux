#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
out=${1:-$repo/out/mondrian/wifi/persistent}
mkdir -p "$out"
out=$(cd "$out" && pwd)

docker run --rm -i --mount "type=bind,src=$repo,dst=/repo,readonly" \
    --mount "type=bind,src=$out,dst=/out" k60-linux-dev:24.04 bash -se <<'BUILD'
set -euo pipefail
export TZ=UTC
cd "$(mktemp -d)"
work=$PWD
wifi=/repo/out/mondrian/wifi
adreno=/repo/out/mondrian/adreno-persistent
source=/repo/mondrian/wifi
(cd "$wifi/mac-probe" && sha256sum -c SHA256SUMS)
(cd "$adreno" && sha256sum -c SHA256SUMS)
unpack_bootimg --boot_img "$wifi/mac-probe/boot-mondrian-wifi-pcie-test.img" --out probe
unpack_bootimg --boot_img "$adreno/boot-mondrian-adreno-persistent-test.img" --out adreno-test
unpack_bootimg --boot_img "$adreno/boot-mondrian-adreno-persistent.img" --out adreno-release
prefix=$(stat -c %s adreno-test/ramdisk)
cmp -n "$prefix" adreno-test/ramdisk probe/ramdisk
mkdir overlay
tail -c "+$((prefix + 1))" probe/ramdisk | lz4 -dc | (cd overlay && cpio -id --quiet)
test -s overlay/k60-wifi-modules/kernel/net/qrtr/qrtr-mhi.ko
test -s overlay/k60-wifi-modules/kernel/drivers/net/wireless/ath/ath11k/ath11k_pci.ko

profile=$work/overlay/k60-wifi
mkdir -p "$profile" packages
for directory in "$wifi/ubuntu-packages" "$wifi/association-packages"; do
    (cd "$directory" && sha256sum -c SHA256SUMS)
    for package in "$directory"/*.deb; do dpkg-deb -x "$package" packages; done
done
cp -a packages/usr "$profile/"
install -D -m 0644 packages/lib/firmware/regulatory.db "$profile/lib/firmware/regulatory.db"
install -m 0644 packages/lib/firmware/regulatory.db.p7s "$profile/lib/firmware/"
install -m 0644 "$wifi/ath11k-board2.py" "$profile/"
install -m 0755 "$source/start-radio-probe.sh" "$source/save-network.sh" "$profile/"
install -m 0644 "$source/"{k60-wifi-radio.service,k60-wifi-associate.service,k60-wifi.network,usb-fallback.conf} "$profile/"

cat > install-profile <<'SH'

# The Adreno profile has already bound this tmpfs directory to /lib/modules.
wifi_run=/newroot/run
if [ -d "$wifi_run/k60-adreno-profile/modules" ]; then
    busybox cp -a /k60-wifi-modules/. "$wifi_run/k60-adreno-profile/modules/"
    busybox cp -a /k60-wifi "$wifi_run/"
    mkdir -p "$wifi_run/modprobe.d" "$wifi_run/systemd/network" \
        "$wifi_run/systemd/system/multi-user.target.wants" "$wifi_run/systemd/system/mondrian-usb-network.service.d"
    printf '%s\n' 'blacklist ath11k_pci' > "$wifi_run/modprobe.d/k60-wifi.conf"
    busybox cp -p "$wifi_run/k60-wifi/k60-wifi.network" "$wifi_run/systemd/network/10-k60-wifi.network"
    busybox cp -p "$wifi_run/k60-wifi/usb-fallback.conf" "$wifi_run/systemd/system/mondrian-usb-network.service.d/90-wifi-fallback.conf"
    for unit in k60-wifi-radio.service k60-wifi-associate.service; do
        busybox cp -p "$wifi_run/k60-wifi/$unit" "$wifi_run/systemd/system/$unit"
        ln -s "../$unit" "$wifi_run/systemd/system/multi-user.target.wants/$unit"
    done
    ln -s k60-wifi/save-network.sh "$wifi_run/k60-wifi-connect"
fi
SH

for variant in release test; do
    if [[ $variant == release ]]; then
        hook=$adreno/persistent-mount-root
        name=boot-mondrian-wifi.img
    else
        hook=$adreno/trial-mount-root
        name=boot-mondrian-wifi-test.img
    fi
    cat "$hook" install-profile > overlay/k60-mount-root
    chmod 0755 overlay/k60-mount-root
    busybox sh -n overlay/k60-mount-root
    (cd overlay && find . -exec touch -t 197001010000 {} + && find . -mindepth 1 -print0 | sort -z |
        cpio -o -H newc --null --reproducible --owner 0:0 --quiet | lz4 -l -9 -c) > wifi.cpio.lz4
    cat "adreno-$variant/ramdisk" wifi.cpio.lz4 > ramdisk
    mkbootimg --header_version 4 --kernel probe/kernel --ramdisk ramdisk --output "$name"
    test "$(stat -c %s "$name")" -lt 201326592
    unpack_bootimg --boot_img "$name" --out verified > "$variant-header.txt"
    cmp verified/kernel probe/kernel
    cmp verified/ramdisk ramdisk
done

release=boot-mondrian-wifi.img
bytes=$(stat -c %s "$release")
sha=$(sha256sum "$release" | cut -d ' ' -f1)
python3 - "$adreno/k60-mark-slot-healthy" "$bytes" "$sha" <<'PY'
from pathlib import Path
import sys

previous = Path(sys.argv[1]).read_text()
start = previous.index('digest=$(head -c')
end = previous.index('exec /usr/local/libexec/k60-mark-slot-success')
policy = (
    f'digest=$(head -c {sys.argv[2]} /dev/sde43 | sha256sum)\n'
    f'if [[ ${{digest%% *}} != {sys.argv[3]} ]]; then\n'
    + '\n'.join('  ' + line for line in previous[start:end].strip().splitlines())
    + '\nfi\n'
)
Path('k60-mark-slot-healthy').write_text(previous[:start] + policy + previous[end:])
Path('verify-policy').write_text(policy.replace('/dev/sde43', '"$1"'))
PY
bash -n k60-mark-slot-healthy
bash -euo pipefail verify-policy "$release"
bash -euo pipefail verify-policy "$adreno/boot-mondrian-adreno-persistent.img"
if bash -euo pipefail verify-policy boot-mondrian-wifi-test.img; then exit 1; fi
install -m 0644 boot-mondrian-wifi*.img release-header.txt test-header.txt /out/
install -m 0755 k60-mark-slot-healthy /out/
cd /out
sha256sum boot-mondrian-wifi*.img k60-mark-slot-healthy > SHA256SUMS
BUILD
(cd "$out" && shasum -a 256 -c SHA256SUMS)
