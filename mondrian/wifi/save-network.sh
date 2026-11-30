#!/usr/bin/env bash
set -euo pipefail

test "$(id -u)" -eq 0 && test -t 0
test -e /run/k60-wifi/k60-wifi-associate.service

state=/var/lib/k60-wifi
install -d -m 0700 "$state"
IFS= read -rp 'Wi-Fi name (SSID): ' ssid
IFS= read -rsp 'Wi-Fi password: ' password
printf '\n'
umask 077
profile=$(mktemp "$state/wpa.conf.XXXXXX")
trap 'unlink "$profile" 2>/dev/null || true' EXIT
printf '%s\n' "$password" | python3 -c '
import hashlib
from pathlib import Path
import sys

ssid = sys.argv[1].encode()
password = sys.stdin.buffer.readline().removesuffix(b"\n")
if not 1 <= len(ssid) <= 32 or not 8 <= len(password) <= 63:
    sys.exit("Check the Wi-Fi name and WPA2 password length.")
psk = hashlib.pbkdf2_hmac("sha1", password, ssid, 4096, 32).hex()
Path(sys.argv[2]).write_text(
    "ctrl_interface=/run/k60-wifi-supplicant\n"
    f"network={{\n    ssid={ssid.hex()}\n    key_mgmt=WPA-PSK\n    psk={psk}\n}}\n"
)
' "$ssid" "$profile"
unset password
mv -fT "$profile" "$state/wpa.conf"
sync -f "$state"
systemctl restart k60-wifi-associate.service
printf '%s\n' 'Wi-Fi profile saved. The device will connect automatically at startup.'
