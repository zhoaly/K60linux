#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
audio=${K60_AUDIO_RELEASE:-0}
default_out=$repo/out/mondrian/bluetooth/persistent
if [[ $audio == 1 ]]; then default_out=$repo/out/mondrian/audio/persistent; fi
out=${1:-$default_out}
mkdir -p "$out"
out=$(cd "$out" && pwd)

docker run --rm -i --env "K60_AUDIO_RELEASE=$audio" --mount "type=bind,src=$repo,dst=/repo,readonly" \
    --mount "type=bind,src=$out,dst=/out" k60-linux-dev:24.04 bash -se <<'BUILD'
set -euo pipefail
export TZ=UTC
cd "$(mktemp -d)"
source=/repo/mondrian/bluetooth
bluetooth=/repo/out/mondrian/bluetooth/probe-hid
previous_bluetooth=/repo/out/mondrian/bluetooth/persistent
audio=/repo/out/mondrian/audio/speaker-i2s
wifi=/repo/out/mondrian/wifi/persistent
adreno=/repo/out/mondrian/adreno-persistent
for input in "$bluetooth" "$wifi" "$adreno"; do (cd "$input" && sha256sum -c SHA256SUMS); done
trial="$bluetooth/boot-mondrian-bluetooth-test.img"
release=boot-mondrian-bluetooth.img
previous="$wifi/k60-mark-slot-healthy"
if [[ $K60_AUDIO_RELEASE == 1 ]]; then
    for input in "$audio" "$previous_bluetooth"; do (cd "$input" && sha256sum -c SHA256SUMS); done
    trial="$audio/boot-mondrian-speaker-test.img"
    release=boot-mondrian-audio.img
    previous="$previous_bluetooth/k60-mark-slot-healthy"
fi
unpack_bootimg --boot_img "$trial" --out bt
unpack_bootimg --boot_img "$wifi/boot-mondrian-wifi-test.img" --out wifi-test
unpack_bootimg --boot_img "$wifi/boot-mondrian-wifi.img" --out wifi-release
unpack_bootimg --boot_img "$adreno/boot-mondrian-adreno-persistent.img" --out adreno-release

prefix=$(stat -c %s wifi-test/ramdisk)
cmp -n "$prefix" wifi-test/ramdisk bt/ramdisk
mkdir overlay
tail -c "+$((prefix + 1))" bt/ramdisk | lz4 -dc | (cd overlay && cpio -id --quiet)
test -s overlay/k60-bluetooth-fw/hpbtfw21.tlv
test -s overlay/k60-wifi-modules/kernel/drivers/hid/uhid.ko
test -s overlay/k60-wifi-modules/kernel/net/bluetooth/hidp/hidp.ko
prefix=$(stat -c %s adreno-release/ramdisk)
cmp -n "$prefix" adreno-release/ramdisk wifi-release/ramdisk
tail -c "+$((prefix + 1))" wifi-release/ramdisk | lz4 -dc > wifi-release.cpio
cpio -i --quiet --to-stdout k60-mount-root < wifi-release.cpio > overlay/k60-mount-root
install -D -m 0755 "$source/start-radio.sh" overlay/k60-bluetooth/start-radio.sh
install -m 0644 "$source/k60-bluetooth-radio.service" "$source/radio.conf" overlay/k60-bluetooth/
cat >> overlay/k60-mount-root <<'SH'

bt_run=/newroot/run
mkdir -p "$bt_run/k60-wifi-fw/qca/mondrian" "$bt_run/systemd/system/bluetooth.service.d"
busybox cp -a /k60-bluetooth-fw/. "$bt_run/k60-wifi-fw/qca/mondrian/"
busybox cp -a /k60-bluetooth "$bt_run/"
printf '%s\n' 'blacklist hci_uart' > "$bt_run/modprobe.d/k60-bluetooth.conf"
busybox cp -p "$bt_run/k60-bluetooth/k60-bluetooth-radio.service" "$bt_run/systemd/system/"
busybox cp -p "$bt_run/k60-bluetooth/radio.conf" "$bt_run/systemd/system/bluetooth.service.d/50-k60-radio.conf"
ln -s /usr/lib/systemd/system/bluetooth.service "$bt_run/systemd/system/multi-user.target.wants/bluetooth.service"
SH
if [[ $K60_AUDIO_RELEASE == 1 ]]; then
    test -s overlay/k60-audio/aw882xx_acf.bin
    test -s overlay/k60-audio/qcom/sm8450/XIAOMI-MONDRIAN-tplg.bin
    test -s overlay/k60-wifi-modules/kernel/sound/soc/codecs/snd-soc-aw88261.ko
    install -m 0755 /repo/mondrian/audio/{enable-mic-capture,configure-playback}.sh overlay/k60-audio/
    install -m 0644 /repo/mondrian/audio/k60-audio.service overlay/k60-audio/
    cat >> overlay/k60-mount-root <<'SH'

audio_run=/newroot/run
mkdir -p "$audio_run/k60-audio"
busybox cp -a /k60-audio/qcom "$audio_run/k60-wifi-fw/"
busybox cp -p /k60-audio/aw882xx_acf.bin "$audio_run/k60-wifi-fw/"
busybox cp -p /k60-audio/enable-mic-capture.sh /k60-audio/configure-playback.sh "$audio_run/k60-audio/"
busybox cp -p /k60-audio/k60-audio.service "$audio_run/systemd/system/"
ln -s ../k60-audio.service "$audio_run/systemd/system/multi-user.target.wants/k60-audio.service"
printf '%s' /run/k60-wifi-fw > /sys/module/firmware_class/parameters/path
SH
fi
busybox sh -n overlay/k60-mount-root
bash -n overlay/k60-bluetooth/start-radio.sh
(cd overlay && find . -exec touch -t 197001010000 {} + && find . -mindepth 1 -print0 | sort -z |
    cpio -o -H newc --null --reproducible --owner 0:0 --quiet | lz4 -l -9 -c) > bluetooth.cpio.lz4
cat wifi-release/ramdisk bluetooth.cpio.lz4 > ramdisk
mkbootimg --header_version 4 --kernel bt/kernel --ramdisk ramdisk --output "$release"
bytes=$(stat -c %s "$release")
test "$bytes" -lt 201326592
unpack_bootimg --boot_img "$release" --out verified > release-header.txt
cmp verified/kernel bt/kernel
cmp verified/ramdisk ramdisk

sha=$(sha256sum "$release" | cut -d ' ' -f1)
python3 - "$previous" "$bytes" "$sha" <<'PY'
from pathlib import Path
import sys

previous = Path(sys.argv[1]).read_text()
start = previous.index('digest=$(head -c')
end = previous.index('exec /usr/local/libexec/k60-mark-slot-success')
policy = (
    f'digest=$(head -c {sys.argv[2]} /dev/sde43 | sha256sum)\n'
    f'if [[ ${{digest%% *}} != {sys.argv[3]} ]]; then\n'
    + ''.join('  ' + line + '\n' for line in previous[start:end].splitlines())
    + 'fi\n'
)
Path('k60-mark-slot-healthy').write_text(previous[:start] + policy + previous[end:])
Path('verify-policy').write_text(policy.replace('/dev/sde43', '"$1"'))
PY
bash -n k60-mark-slot-healthy
bash -euo pipefail verify-policy "$release"
bash -euo pipefail verify-policy "$wifi/boot-mondrian-wifi.img"
if [[ $K60_AUDIO_RELEASE == 1 ]]; then
    bash -euo pipefail verify-policy "$previous_bluetooth/boot-mondrian-bluetooth.img"
fi
if bash -euo pipefail verify-policy "$trial"; then exit 1; fi
install -m 0644 "$release" release-header.txt /out/
install -m 0755 k60-mark-slot-healthy /out/
cd /out
sha256sum "$release" k60-mark-slot-healthy > SHA256SUMS
BUILD
(cd "$out" && shasum -a 256 -c SHA256SUMS)
