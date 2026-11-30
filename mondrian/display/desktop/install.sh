#!/bin/sh
set -eu
cd -- "$(dirname -- "$0")"

test "$(id -u)" -eq 0
test "$(findmnt -no SOURCE,FSTYPE /)" = "/dev/sda38 ext4"
test "$(cat /sys/class/graphics/fb0/name)" = simpledrmdrmfb
getent passwd k60 >/dev/null
systemctl is-active --quiet k60-abl-display.service
test "$(systemctl is-enabled phosh.service || true)" = disabled
test -x /usr/bin/phoc
test -x /usr/libexec/phosh
test -x /usr/bin/squeekboard

desktop=/usr/local/share/k60/desktop
units=/etc/systemd/system

check_target() {
    source=$1
    target=$2
    if [ -e "$target" ] && ! cmp -s "$source" "$target"; then
        printf 'Refusing to replace different installed file %s\n' "$target" >&2
        exit 1
    fi
}

check_target phoc.ini "$desktop/phoc.ini"
check_target 99-k60-desktop-profile.conf "$units/k60-phosh.service.d/99-k60-desktop-profile.conf"
check_target start-phosh.sh "$desktop/start-phosh.sh"
check_target k60-phosh-trial.service "$units/k60-phosh-trial.service"
check_target k60-phosh.service "$units/k60-phosh.service"
check_target k60-phosh-refresh.service "$units/k60-phosh-refresh.service"

systemd-analyze verify --man=no "$PWD/k60-phosh-trial.service" "$PWD/k60-phosh.service" \
    "$PWD/k60-phosh-refresh.service"
install -D -m 0644 phoc.ini "$desktop/phoc.ini"
install -D -m 0644 99-k60-desktop-profile.conf "$units/k60-phosh.service.d/99-k60-desktop-profile.conf"
install -D -m 0755 start-phosh.sh "$desktop/start-phosh.sh"
install -D -m 0644 k60-phosh-trial.service "$units/k60-phosh-trial.service"
install -D -m 0644 k60-phosh.service "$units/k60-phosh.service"
install -D -m 0644 k60-phosh-refresh.service "$units/k60-phosh-refresh.service"
systemctl daemon-reload
systemctl is-enabled k60-phosh-trial.service
