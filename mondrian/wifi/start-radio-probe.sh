#!/usr/bin/env bash
set -euo pipefail

board=${1:?Provide the exact board data filename selected by stock CNSS}
tools=${2:?Provide the prepared probe utilities directory in /run}
[[ $board =~ ^bd_m11a[a-z0-9_]*\.elf$ ]]
[[ $tools == /run/* && $(id -u) == 0 ]]
[[ -f /run/modprobe.d/k60-pcie-probe.conf || -f /run/k60-wifi/start-radio-probe.sh ]]
test -f "$tools/ath11k-board2.py"
test -f "$tools/lib/firmware/regulatory.db"
test -f "$tools/lib/firmware/regulatory.db.p7s"

pci=/sys/bus/pci/devices/0000:01:00.0
for _ in $(seq 1 20); do
    if [[ -r $pci/vendor ]]; then break; fi
    sleep 1
done
[[ $(cat "$pci/vendor") == 0x17cb && $(cat "$pci/device") == 0x1103 ]]
[[ $(cat "$pci/subsystem_vendor") == 0x17cb && $(cat "$pci/subsystem_device") == 0x0108 ]]
test ! -L "$pci/driver"
modem=/dev/sde7
persist=/dev/sda21
grep -qx PARTNAME=modem_a /sys/class/block/sde7/uevent
grep -qx PARTNAME=persist /sys/class/block/sda21/uevent
test "$(blockdev --getro "$modem")" = 1
test "$(blockdev --getro "$persist")" = 1

firmware=/run/k60-wifi-fw
target=$firmware/ath11k/WCN6855/hw2.1
install -d "$target"
mounts=$(mktemp -d /run/k60-wifi-stock.XXXXXX)
mkdir "$mounts/modem" "$mounts/persist"
cleanup() {
    if mountpoint -q "$mounts/persist"; then umount "$mounts/persist"; fi
    if mountpoint -q "$mounts/modem"; then umount "$mounts/modem"; fi
    rmdir "$mounts/modem" "$mounts/persist" "$mounts"
}
trap cleanup EXIT
mount -t vfat -o ro,nodev,nosuid,noexec "$modem" "$mounts/modem"
mount -t ext4 -o ro,noload,nodev,nosuid,noexec "$persist" "$mounts/persist"
stock=$mounts/modem/image/qca6490
install -m 0644 "$stock/amss20.bin" "$target/amss.bin"
install -m 0644 "$stock/m3.bin" "$target/m3.bin"
install -m 0644 "$stock/regdb_xiaomi.bin" "$target/regdb.bin"
umask 077
python3 "$tools/ath11k-board2.py" --mac-file "$mounts/persist/qca6490/wlan_mac.bin" \
    "$stock/$board" "$target/board-2.bin" \
    'bus=pci,vendor=17cb,device=1103,subsystem-vendor=17cb,subsystem-device=0108,qmi-chip-id=18,qmi-board-id=255'
cleanup
trap - EXIT
install -m 0644 "$tools/lib/firmware/regulatory.db" "$tools/lib/firmware/regulatory.db.p7s" "$firmware/"
printf '%s' "$firmware" > /sys/module/firmware_class/parameters/path
printf 'STOCK_BOARD_DATA=%s\n' "$board"
modprobe qrtr_mhi
modprobe ath11k_pci
for _ in $(seq 1 20); do
    if [[ -e /sys/class/net/wlp1s0/phy80211 ]]; then exit 0; fi
    sleep 1
done
echo 'ath11k did not register wlp1s0' >&2
exit 1
