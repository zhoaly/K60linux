#!/usr/bin/env bash
set -euo pipefail
key=${1:?Usage: configure.sh PUBLIC_KEY_FILE}
dns_servers=${K60_DNS_SERVERS:-192.168.137.1}
[[ $dns_servers =~ ^[0-9.\ ]+$ ]]
[[ $(id -u) == 0 && $(findmnt -n -o SOURCE /) == /dev/sda38 ]]
grep -qE '^ssh-ed25519 [A-Za-z0-9+/=]+( |$)' "$key"
for package in openssh-server sudo systemd-resolved systemd-timesyncd; do
    [[ $(dpkg-query -W -f='${db:Status-Status}' "$package") == installed ]]
done
if ! id k60 >/dev/null 2>&1; then useradd --create-home --shell /bin/bash --groups sudo k60; fi
[[ $(getent passwd k60 | cut -d: -f6) == /home/k60 ]]
install -d -m 0700 -o k60 -g k60 /home/k60/.ssh
if [[ -f /home/k60/.ssh/authorized_keys ]]; then
    grep -qxF "$(cat "$key")" /home/k60/.ssh/authorized_keys || cat "$key" >> /home/k60/.ssh/authorized_keys
else
    install -m 0600 -o k60 -g k60 "$key" /home/k60/.ssh/authorized_keys
fi
chown k60:k60 /home/k60/.ssh/authorized_keys
chmod 0600 /home/k60/.ssh/authorized_keys
install -d -m 0755 /etc/ssh/sshd_config.d /etc/sudoers.d
cat > /etc/ssh/sshd_config.d/00-k60-headless.conf <<'CONF'
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
CONF
printf 'k60 ALL=(ALL:ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/90-k60-development
chmod 0440 /etc/sudoers.d/90-k60-development
visudo -cf /etc/sudoers.d/90-k60-development
if [[ -f /etc/apt/sources.list.d/ubuntu.sources.k60-before && ! -e /etc/apt/sources.list.d/ubuntu.sources.k60-before.save ]]; then
    mv /etc/apt/sources.list.d/ubuntu.sources.k60-before /etc/apt/sources.list.d/ubuntu.sources.k60-before.save
fi
install -d /run/sshd
ssh-keygen -A
/usr/sbin/sshd -t
install -d /etc/systemd/system/mondrian-usb-network.service.d
cat > /etc/systemd/system/mondrian-usb-network.service.d/50-headless.conf <<'CONF'
[Service]
ExecStart=/usr/sbin/ip -4 addr replace 192.168.137.2/24 dev usb0
ExecStart=/usr/sbin/ip -4 route replace default via 192.168.137.1 dev usb0
CONF
install -d /etc/systemd/resolved.conf.d
cat > /etc/systemd/resolved.conf.d/60-k60-usb.conf <<CONF
[Resolve]
DNS=$dns_servers
FallbackDNS=
CONF
if [[ -f /etc/resolv.conf && ! -L /etc/resolv.conf && ! -e /etc/resolv.conf.k60-before ]]; then
    cp -p /etc/resolv.conf /etc/resolv.conf.k60-before
fi
ln -sfn /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
systemctl daemon-reload
systemctl enable systemd-resolved.service systemd-timesyncd.service
systemctl restart systemd-resolved.service
systemctl restart mondrian-usb-network.service
# A persistent ssh.service is predictable for this development system.
systemctl disable --now ssh.socket || true
systemctl enable --now ssh.service
systemctl restart ssh.service
# The hardware RTC is not yet adapted; use network time and retain the last sync.
timedatectl set-timezone Asia/Shanghai
timedatectl set-ntp true
systemctl restart systemd-timesyncd.service
install -d -m 0755 /var/lib/k60-validation
printf 'headless-config-v1\n' > /var/lib/k60-validation/headless-config-version
sync
printf 'HEADLESS_CONFIGURED=1\n'
