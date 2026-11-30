#!/usr/bin/env bash
# Run on the target phone from a separate recovery system. Sources must be
# read-only mounts from this phone; DEST must be the mounted new Ubuntu root.
set -euo pipefail
export LC_ALL=C
[[ $# == 5 && $(id -u) == 0 ]] || { echo 'Usage: sudo stage-stock-firmware.sh VENDOR_MOUNT MODEM_MOUNT PERSIST_MOUNT BLUETOOTH_MOUNT NEW_ROOT' >&2; exit 2; }
vendor=$(realpath "$1"); modem=$(realpath "$2"); persist=$(realpath "$3"); bluetooth=$(realpath "$4"); target=$(realpath "$5")
for src in "$vendor" "$modem" "$persist" "$bluetooth"; do
    mountpoint -q "$src"
    findmnt -n -o OPTIONS --target "$src" | tr ',' '\n' | grep -qx ro
done
mountpoint -q "$target"
[[ "$target" != / && -d "$target/usr" && -f "$vendor/firmware/a730_zap.mdt" && -f "$modem/image/adsp.mdt" ]]
fw=$target/usr/lib/firmware
install -d "$fw/qcom/sm8475/Xiaomi/mondrian" "$fw/qcom/sm8475/xiaomi/mondrian" "$fw/qca/mondrian" "$fw/qcom"
for file in a730_zap.mdt a730_zap.b00 a730_zap.b01 a730_zap.b02; do
    install -m 0644 "$vendor/firmware/$file" "$fw/qcom/sm8475/Xiaomi/mondrian/$file"
done
for file in a730_sqe.fw gmu_gen70000.bin; do install -m 0644 "$vendor/firmware/$file" "$fw/qcom/$file"; done
install -m 0644 "$vendor/firmware/aw882xx_acf.bin" "$fw/aw882xx_acf.bin"
shopt -s nullglob
adsp=("$modem"/image/adsp.mdt "$modem"/image/adsp.b[0-9][0-9] "$modem"/image/adspr.jsn "$modem"/image/adspua.jsn)
((${#adsp[@]} >= 4))
for file in "${adsp[@]}"; do install -m 0644 "$file" "$fw/qcom/sm8475/xiaomi/mondrian/"; done
install -d "$fw/ath11k/WCN6855/hw2.1"
radio="$fw/ath11k/WCN6855/hw2.1"
stock="$modem/image/qca6490"
install -m 0644 "$stock/amss20.bin" "$radio/amss.bin"
install -m 0644 "$stock/m3.bin" "$radio/m3.bin"
install -m 0644 "$stock/regdb_xiaomi.bin" "$radio/regdb.bin"
python3 "$(dirname "$0")/ath11k-board2.py" --mac-file "$persist/qca6490/wlan_mac.bin" \
    "$stock/bd_m11agf.elf" "$radio/board-2.bin" \
    'bus=pci,vendor=17cb,device=1103,subsystem-vendor=17cb,subsystem-device=0108,qmi-chip-id=18,qmi-board-id=255'
install -m 0644 "$bluetooth/image/hpbtfw21.tlv" "$fw/qca/mondrian/"
for file in "$bluetooth"/image/hpnv21*; do install -m 0644 "$file" "$fw/qca/mondrian/"; done
for file in "$modem"/image/modem.mdt "$modem"/image/modem.b[0-9][0-9] "$modem"/image/ipa_fws.mdt "$modem"/image/ipa_fws.b[0-9][0-9]; do
    [[ -f "$file" ]] && install -m 0644 "$file" "$fw/"
done
cp -a "$modem/image/modem_pr" "$fw/"
printf '%s\n' 'Device-specific firmware staged locally. Do not redistribute this populated rootfs.'
