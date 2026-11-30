#!/bin/sh
set -eu
cd -- "$(dirname -- "$0")"

test "$(id -u)" -eq 0
test "$(cat /sys/class/tty/tty0/active)" = tty1
test -r /sys/bus/platform/devices/b8000000.framebuffer/k60_abl_status
systemctl is-active --quiet mondrian-return.timer
systemctl is-active --quiet k60-abl-display.service
! pgrep -x phoc

install -D -m 0644 phoc.ini /run/k60-phoc90/phoc.ini
cat > /run/k60-phoc90/session <<'SH'
#!/bin/sh
/usr/bin/squeekboard &
exec /usr/libexec/phosh --unlocked
SH
chmod 0755 /run/k60-phoc90/session
install -d -o k60 -g k60 -m 0700 /run/k60-phoc90/state

systemd-run --unit=k60-phosh90-test \
    --property=User=k60 --property=PAMName=login \
    --property=TTYPath=/dev/tty7 --property=StandardInput=tty-fail \
    --property=StandardOutput=journal --property=StandardError=journal \
    --property=TTYReset=yes --property=TTYVHangup=yes \
    --property=RuntimeMaxSec=8min \
    --property='ExecStartPre=+/usr/bin/chvt 7' \
    --property='ExecStopPost=+/usr/bin/chvt 1' \
    --setenv=XDG_SESSION_TYPE=wayland --setenv=XDG_CURRENT_DESKTOP=Phosh:GNOME \
    --setenv=XDG_STATE_HOME=/run/k60-phoc90/state \
    --setenv=LIBSEAT_BACKEND=logind --setenv=WLR_BACKENDS=drm,libinput \
    --setenv=WLR_RENDERER=pixman --setenv=RUST_LOG=glycin=warn \
    /bin/sh -c 'exec > /run/k60-phoc90/state/session.log 2>&1
        exec /usr/bin/setpriv --ambient-caps=-all --inh-caps=-all \
            /usr/bin/dbus-run-session -- /usr/bin/phoc -v -S \
            -C /run/k60-phoc90/phoc.ini -E /run/k60-phoc90/session'
