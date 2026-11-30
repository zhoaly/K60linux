#!/bin/bash
set -euo pipefail
export LC_ALL=C

firmware=/run/k60-wifi-fw
test -r "$firmware/qca/mondrian/hpbtfw21.tlv"
printf '%s' "$firmware" > /sys/module/firmware_class/parameters/path
modprobe uhid
modprobe hidp
modprobe hci_uart

bt_management() {
    # btmgmt needs a terminal when systemd starts the unit with stdin closed.
    timeout 6s script -qec "exec /usr/bin/btmgmt --timeout 3 $*" /dev/null </dev/null
}

address=
for _ in $(seq 1 40); do
    for adapter in /sys/class/bluetooth/hci[0-9]*; do
        test -e "$adapter" || continue
        [[ $(readlink -f "$adapter") == */894000.serial/* ]] || continue
        index=${adapter##*/hci}
        if bt_management -i "$index" info 2>/dev/null | grep -F 'current settings:' >/dev/null; then
            printf 'MONDRIAN_BLUETOOTH_READY=1 hci%s\n' "$index"
            exit 0
        fi
        if [[ -z $address ]] && bt_management -i "$index" config 2>/dev/null | grep -E 'missing options:.*public-address' >/dev/null; then
            address=$(python3 - <<'PY'
from hashlib import sha256
from pathlib import Path

machine_id = Path("/etc/machine-id").read_bytes().strip()
if len(machine_id) != 32:
    raise SystemExit("Invalid machine ID")
address = bytearray(sha256(b"mondrian-bt-v1\0" + machine_id).digest()[:6])
address[0] = (address[0] & 0xFC) | 2
print(address.hex(":"))
PY
)
            bt_management -i "$index" public-addr "$address" >/dev/null 2>&1
        fi
    done
    sleep .25
done
echo 'The Mondrian Bluetooth controller did not finish initialization' >&2
exit 1
