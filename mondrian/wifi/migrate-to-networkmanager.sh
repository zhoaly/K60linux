#!/bin/sh
set -eu

nm_config=/etc/NetworkManager/conf.d/99-k60-wifi-only.conf
networkd_override=/etc/systemd/network/00-k60-wifi-networkmanager.network
legacy_mask=/etc/systemd/system/k60-wifi-associate.service
nm_ordering=/etc/systemd/system/NetworkManager.service.d/90-k60-radio.conf
rollback=/run/k60-wifi-nm-rollback.sh
timer=k60-wifi-nm-rollback.timer

test "$(id -u)" -eq 0
test "$(systemctl is-active mondrian-usb-network.service)" = active
test "$(systemctl is-active k60-wifi-associate.service)" = active
test "$(systemctl is-active systemd-resolved.service)" = active
test -x /usr/sbin/wpa_supplicant
grep -qx 'unmanaged-devices=\*' "$nm_config"
for path in "$networkd_override" "$legacy_mask" "$nm_ordering" "$rollback"; do
    test ! -e "$path" && test ! -L "$path"
done

cat > "$rollback" <<'ROLLBACK'
#!/bin/sh
set -eu
systemctl disable --now NetworkManager.service || true
printf '%s\n' '[keyfile]' 'unmanaged-devices=*' > /etc/NetworkManager/conf.d/99-k60-wifi-only.conf
rm -f /etc/systemd/network/00-k60-wifi-networkmanager.network \
    /etc/systemd/system/k60-wifi-associate.service \
    /etc/systemd/system/NetworkManager.service.d/90-k60-radio.conf
systemctl daemon-reload
networkctl reload
networkctl reconfigure wlp1s0 || true
systemctl start k60-wifi-associate.service
ROLLBACK
chmod 0700 "$rollback"

rollback_on_failure() {
    status=$?
    if [ "$status" -ne 0 ]; then
        /bin/sh "$rollback" || true
    fi
    systemctl stop "$timer" || true
    rm -f "$rollback"
}
trap rollback_on_failure EXIT

python3 - <<'PY'
import os
from pathlib import Path
import re
from uuid import NAMESPACE_URL, uuid5

source = Path("/var/lib/k60-wifi/wpa.conf").read_text()
out = Path("/etc/NetworkManager/system-connections")
out.mkdir(parents=True, mode=0o700, exist_ok=True)
profiles = []
for block in re.findall(r"(?ms)^network\s*=\s*\{([^}]+)\}", source):
    fields = dict(re.findall(r"(?m)^\s*(\w+)\s*=\s*(\S+)\s*$", block))
    if fields.get("key_mgmt") != "WPA-PSK" or not re.fullmatch(r"[0-9a-fA-F]{64}", fields.get("psk", "")):
        raise SystemExit("Saved credentials do not match the existing WPA-PSK format")
    ssid = bytes.fromhex(fields["ssid"])
    if not 1 <= len(ssid) <= 32:
        raise SystemExit("Unexpected saved network identifier")
    identifier = uuid5(NAMESPACE_URL, "k60-wifi-" + ssid.hex())
    profile = f"""[connection]
id=K60 Wi-Fi {len(profiles)+1}
uuid={identifier}
type=wifi
interface-name=wlp1s0
autoconnect=true
autoconnect-priority={int(fields.get("priority", "0"))}

[wifi]
mode=infrastructure
ssid={''.join(f'{byte};' for byte in ssid)}
cloned-mac-address=permanent

[wifi-security]
key-mgmt=wpa-psk
psk={fields["psk"]}

[ipv4]
method=auto
route-metric=90

[ipv6]
method=link-local
route-metric=90
"""
    profiles.append((out / f"k60-wifi-{identifier}.nmconnection", profile))
if not profiles:
    raise SystemExit("No Wi-Fi profiles found")
for path, profile in profiles:
    if path.exists():
        if path.read_text() != profile or path.stat().st_mode & 0o077:
            raise SystemExit("An existing migrated profile differs")
        continue
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "w") as stream:
        stream.write(profile)
print(f"MIGRATED_WIFI_PROFILES={len(profiles)}")
PY

systemd-run --unit="${timer%.timer}" --on-active=120s /bin/sh "$rollback"
install -d -m 0755 "${nm_ordering%/*}" "${networkd_override%/*}"
cat > "$nm_ordering" <<'EOF'
[Unit]
Wants=k60-wifi-radio.service
After=k60-wifi-radio.service
EOF
cat > "$networkd_override" <<'EOF'
[Match]
Name=wlp1s0

[Link]
Unmanaged=yes
EOF
cat > "$nm_config" <<'EOF'
[main]
dns=systemd-resolved
no-auto-default=*

[keyfile]
unmanaged-devices=*,except:interface-name:wlp1s0

[device]
wifi.scan-rand-mac-address=no
EOF

systemctl mask --now k60-wifi-associate.service
networkctl reload
systemctl unmask --runtime NetworkManager.service
systemctl enable --now NetworkManager.service
nmcli radio wifi on
for n in $(seq 1 36); do
    if nmcli -g GENERAL.STATE device show wlp1s0 | grep -q '^100 ' &&
        ip -4 route show default dev wlp1s0 | grep -q .; then
        break
    fi
    test "$n" -lt 36
    sleep 1
done
nmcli -t -f DEVICE,TYPE,STATE device status
nmcli -t -f IN-USE,FREQ device wifi list ifname wlp1s0 --rescan no | grep '^\*:'
ip -4 route show default
resolvectl --cache=no -i wlp1s0 query -4 ports.ubuntu.com
curl -fsS --interface wlp1s0 --connect-timeout 6 --max-time 12 -o /dev/null \
    -w 'HTTPS_STATUS=%{http_code} LOCAL_IP=%{local_ip}\n' https://ports.ubuntu.com/ubuntu-ports/
test "$(systemctl is-active mondrian-usb-network.service)" = active
printf 'WIFI_MANAGED_BY_NETWORKMANAGER=1\n'
