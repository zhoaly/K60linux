#!/bin/sh
# Run on the verified M11A-equipped Redmi K60 with the bundled ARM64 probe.
set -eu
cd -- "$(dirname -- "$0")"
test "$(id -u)" -eq 0
test "$(findmnt -no SOURCE,FSTYPE /)" = "/dev/sda38 ext4"
test "$(cat /sys/class/graphics/fb0/name)" = simpledrmdrmfb
sha256sum -c SHA256SUMS
./abl-display read-power --m11a-confirmed |
    grep -E '^ABL_DCS_REPLY req=0a type=21 length=1 data=(98|9c)$'

lib=/usr/local/libexec/k60-abl-display
unit=/etc/systemd/system/k60-abl-display.service
hook=/usr/lib/systemd/system-sleep/k60-abl-display
check_target() {
    if [ -e "$2" ] && ! cmp -s "$1" "$2"; then
        printf 'Refusing to replace different installed file %s\n' "$2" >&2
        exit 1
    fi
}
check_target abl-display "$lib/abl-display"
check_target control.py "$lib/control.py"
check_target k60-abl-display.service "$unit"
check_target system-sleep "$hook"

install -D -m 0755 abl-display "$lib/abl-display"
install -D -m 0644 control.py "$lib/control.py"
install -D -m 0644 k60-abl-display.service "$unit"
install -D -m 0755 system-sleep "$hook"
systemd-analyze verify --man=no "$unit"
systemctl daemon-reload
systemctl enable --now k60-abl-display.service
for attempt in 1 2 3 4 5 6 7 8 9 10; do
    if [ -e /run/k60-abl-display/ready ] && systemctl is-active --quiet k60-abl-display.service; then
        journalctl -b -u k60-abl-display.service -o cat --no-pager -n 12
        exit 0
    fi
    sleep 1
done
journalctl -b -u k60-abl-display.service -o cat --no-pager -n 20 >&2
systemctl disable --now k60-abl-display.service
exit 1
