#!/bin/sh
set -eu

renderer=${1:?Specify gles2 or pixman}
case "$renderer" in gles2|pixman) ;; *) exit 2 ;; esac
root=/run/k60-adreno-desktop
test "$(id -u)" -eq 0
test "$(cat /sys/module/msm/parameters/separate_gpu_kms)" = Y
test -c /dev/dri/renderD128
test "$(cat /sys/class/tty/tty0/active)" = tty1
systemctl is-active --quiet mondrian-return.timer
systemctl is-active --quiet k60-abl-display.service
! pgrep -x phoc

install -d -m 0755 "$root"
install -d -o k60 -g k60 -m 0700 "$root/state"
cat > "$root/session" <<'SH'
#!/bin/sh
/usr/bin/squeekboard &
exec /usr/libexec/phosh --unlocked
SH
chmod 0755 "$root/session"

systemd-run --unit=k60-phosh-gpu-test \
    --property=User=k60 --property=SupplementaryGroups=render --property=PAMName=login \
    --property=TTYPath=/dev/tty7 --property=StandardInput=tty-fail \
    --property=TTYReset=yes --property=TTYVHangup=yes \
    --property=RuntimeMaxSec=8min \
    --property='ExecStartPre=+/usr/bin/chvt 7' \
    --property='ExecStopPost=+/usr/bin/chvt 1' \
    --setenv=XDG_SESSION_TYPE=wayland --setenv=XDG_CURRENT_DESKTOP=Phosh:GNOME \
    --setenv=LIBSEAT_BACKEND=logind --setenv=WLR_BACKENDS=drm,libinput \
    --setenv=WLR_DRM_DEVICES=/dev/dri/card0 --setenv=WLR_RENDER_DRM_DEVICE=/dev/dri/renderD128 \
    --setenv="WLR_RENDERER=$renderer" --setenv=RUST_LOG=glycin=warn \
    /bin/sh -c 'exec > "/run/k60-adreno-desktop/state/$WLR_RENDERER.log" 2>&1
        exec /usr/bin/setpriv --ambient-caps=-all --inh-caps=-all \
            /usr/bin/dbus-run-session -- /usr/bin/phoc -v -S \
            -C /usr/local/share/k60/desktop/phoc.ini -E /run/k60-adreno-desktop/session'

systemd-run --unit=k60-adreno-refresh-test \
    --property=BindsTo=k60-phosh-gpu-test.service \
    --property=After=k60-phosh-gpu-test.service \
    --property='ExecStopPost=/usr/bin/python3 -u /usr/local/libexec/k60-abl-display/control.py terminal' \
    /usr/bin/python3 -u /usr/local/libexec/k60-abl-display/control.py desktop-listen
