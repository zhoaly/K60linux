#!/bin/sh
set -eu

profile=/run/k60-adreno-profile
state=/run/k60-phosh-render
export WLR_DRM_DEVICES=/dev/dri/card0
export WLR_RENDERER=pixman
unset WLR_RENDER_DRM_DEVICE

read -r uptime _ < /proc/uptime
now=${uptime%.*}
last_attempt=-20
if [ -f "$state/gpu-attempted" ]; then
    read -r last_attempt < "$state/gpu-attempted"
fi
if [ -r /dev/dri/renderD128 ] && [ -w /dev/dri/renderD128 ] &&
    [ "$((now - last_attempt))" -ge 20 ]; then
    printf '%s\n' "$now" > "$state/gpu-attempted"
    export WLR_RENDERER=gles2
    export WLR_RENDER_DRM_DEVICE=/dev/dri/renderD128
fi

printf '%s\n' "$WLR_RENDERER" > "$state/renderer"
printf 'K60 Phoc renderer: %s\n' "$WLR_RENDERER" >&2
start_phosh=$profile/start-phosh.sh
if [ "${K60_PHOC_PIN_PRIME:-0}" = 1 ] &&
   [ -x /usr/local/libexec/k60-phoc-prime-core ]; then
    shell_cpus=$(/usr/bin/awk '/^Cpus_allowed_list:/ { print $2 }' "/proc/$$/status")
    /usr/local/libexec/k60-phoc-prime-core "$$" &
    start_phosh="/usr/bin/taskset -c $shell_cpus $start_phosh"
fi
exec /usr/bin/setpriv --ambient-caps=-all --inh-caps=-all \
    /usr/bin/dbus-run-session -- /usr/bin/phoc -v -S \
    -C "$profile/phoc.ini" -E "$start_phosh"
