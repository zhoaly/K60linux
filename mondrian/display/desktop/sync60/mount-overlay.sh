
# This overlay is for a Fastboot temporary boot.
units=/newroot/run/systemd
test -f /newroot/etc/systemd/system/mondrian-return.timer
mkdir -p "$units/system.control" "$units/system/timers.target.wants" \
    "$units/system/mondrian-return.timer.d" "$units/system/k60-phosh.service.d"
ln -sfn /dev/null "$units/system.control/k60-boot-success.service"
ln -sfn /dev/null "$units/system.control/k60-boot-success.timer"
ln -sfn /etc/systemd/system/mondrian-return.timer "$units/system/timers.target.wants/mondrian-return.timer"
printf '%s\n' '[Timer]' 'OnBootSec=' 'OnBootSec=10min' > "$units/system/mondrian-return.timer.d/95-sync60.conf"
cat > "$units/system/k60-phosh.service.d/zz-sync60-trial.conf" <<'UNIT'
[Service]
ExecStart=
ExecStart=/bin/sh -ec 'if test -e /sys/module/simpledrm/parameters/k60_full_copy || /usr/bin/grep -qs "sync60=1" /sys/bus/platform/devices/b8000000.framebuffer/k60_abl_status; then exec /bin/sh /run/k60-adreno-profile/start-persistent.sh; fi; exec /usr/local/libexec/k60-start-pixman'
UNIT
