#!/usr/bin/env bash
set -euo pipefail
[[ $(id -un) == k60 && $(id -u) != 0 ]]
[[ $(findmnt -n -o SOURCE /) == /dev/sda38 ]]
[[ $(findmnt -n -o FSTYPE /) == ext4 ]]
[[ $(systemctl is-system-running) == running ]]
[[ -z $(systemctl --failed --no-legend --plain) ]]
for service in ssh mondrian-usb-network k60-boot-success systemd-resolved systemd-timesyncd; do
    systemctl is-active --quiet "$service.service"
done
sudo -n true
printf 'BOOT_ID='; cat /proc/sys/kernel/random/boot_id
printf 'USER='; id
printf 'ROOT='; findmnt -n -o SOURCE,FSTYPE,OPTIONS /
printf 'CLOCK='; date --iso-8601=seconds
ntp_sync=$(timedatectl show -p NTPSynchronized --value)
printf 'NTP_SYNCHRONIZED=%s\n' "$ntp_sync"
[[ $ntp_sync == yes ]]
printf 'DNS='; getent ahostsv4 ports.ubuntu.com | head -n 1
printf 'HTTPS='; curl --fail --silent --show-error --max-time 30 -o /dev/null -w '%{http_code}\n' https://ports.ubuntu.com/ubuntu-ports/dists/resolute/InRelease
printf 'SUDO='; sudo -n id -u
main_sum=$(sudo -n dd if=/dev/sde bs=32768 count=1 status=none | sha256sum)
backup_sum=$(sudo -n dd if=/dev/sde bs=32768 skip=89215 count=1 status=none | sha256sum)
printf 'MAIN=%s\nBACKUP=%s\n' "$main_sum" "$backup_sum"
[[ $main_sum == 'f0f416f7c811c899328b79abb9691e08248bf57ed4dc00cf6271ff143e0d6782  -' ]]
[[ $backup_sum == '0ac0acce6b845490935954208cf31ee156f6f6ab2c1a556a35143ce363b47dc7  -' ]]
readonly_state=$(sudo -n blockdev --getro /dev/sde)
printf 'BOOT_LUN_READONLY=%s\n' "$readonly_state"
[[ $readonly_state == 1 ]]
[[ -z $(sudo -n dpkg --audit) ]]
printf 'HEADLESS_VERSION='; cat /var/lib/k60-validation/headless-config-version
printf 'HEADLESS_HEALTH_OK=1\n'
