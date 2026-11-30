#!/usr/bin/env bash
set -euo pipefail

test "$(id -u)" -eq 0 && test -t 0
test -f /run/modprobe.d/k60-pcie-probe.conf
iface=wlp1s0
tools=/run/k60-radio-tools
state=/run/k60-wifi-association
test -d "/sys/class/net/$iface/phy80211"
test -x "$tools/usr/sbin/wpa_supplicant"
export LD_LIBRARY_PATH="$tools/usr/lib/aarch64-linux-gnu"

IFS= read -rp 'Wi-Fi name (SSID): ' ssid
IFS= read -rsp 'Wi-Fi password: ' password
printf '\n'
install -d -m 0700 "$state"
(umask 077; printf '%s\n' "$password" | python3 -c '
import hashlib
from pathlib import Path
import sys

ssid = sys.argv[1].encode()
password = sys.stdin.buffer.readline().removesuffix(b"\n")
if not 1 <= len(ssid) <= 32 or not 8 <= len(password) <= 63:
    sys.exit("Check the Wi-Fi name and WPA2 password length.")
psk = hashlib.pbkdf2_hmac("sha1", password, ssid, 4096, 32).hex()
Path(sys.argv[2]).write_text(
    f"ctrl_interface={sys.argv[3]}\n"
    f"network={{\n    ssid={ssid.hex()}\n    key_mgmt=WPA-PSK\n    psk={psk}\n}}\n"
)
' "$ssid" "$state/wpa.conf" "$state/control")
unset password

systemctl stop k60-wifi-probe-wpa.service 2>/dev/null || true
systemctl reset-failed k60-wifi-probe-wpa.service 2>/dev/null || true
ip link set dev "$iface" up
systemd-run --quiet --unit=k60-wifi-probe-wpa --collect \
    --property=StandardOutput=null --property=StandardError=null \
    --setenv="LD_LIBRARY_PATH=$LD_LIBRARY_PATH" \
    "$tools/usr/sbin/wpa_supplicant" -i "$iface" -D nl80211 -c "$state/wpa.conf"

for _ in $(seq 1 25); do
    if "$tools/usr/sbin/wpa_cli" -p "$state/control" -i "$iface" status 2>/dev/null | grep -qx 'wpa_state=COMPLETED'; then
        printf '%s\n' 'Wi-Fi associated. Starting DHCP.'
        break
    fi
    sleep 1
done
if ! "$tools/usr/sbin/wpa_cli" -p "$state/control" -i "$iface" status 2>/dev/null | grep -qx 'wpa_state=COMPLETED'; then
    printf '%s\n' 'Wi-Fi association timed out. Check the network name and password.' >&2
    exit 1
fi

install -d -m 0755 /run/systemd/network
cat > /run/systemd/network/10-k60-wifi-probe.network <<'NETWORK'
[Match]
Name=wlp1s0

[Network]
DHCP=ipv4

[DHCPv4]
RouteMetric=90
NETWORK
chmod 0644 /run/systemd/network/10-k60-wifi-probe.network
systemctl start systemd-networkd
networkctl reload
networkctl reconfigure "$iface"
for _ in $(seq 1 25); do
    if ip -4 -o addr show dev "$iface" scope global | grep -q 'inet '; then
        printf '%s\n' 'Wi-Fi connected and IPv4 address obtained.'
        exit 0
    fi
    sleep 1
done
printf '%s\n' 'Wi-Fi associated, but DHCP did not provide an IPv4 address.' >&2
exit 1
