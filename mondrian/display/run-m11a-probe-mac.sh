#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
out=${1:-$repo/out/mondrian/display/m11a-probe}
[[ $(adb -d shell -n getprop ro.product.device | tr -d '\r') == mondrian ]]
[[ $(adb -d shell -n getprop ro.boot.slot_suffix | tr -d '\r') == _a ]]
serial=$(adb -d get-serialno)
[[ -n "$serial" ]]
(cd "$out" && shasum -a 256 -c SHA256SUMS)

adb -d reboot bootloader
for ((attempt=0; attempt<40; attempt++)); do
    devices=$(fastboot devices | awk '$2 == "fastboot" {print $1}')
    [[ -z "$devices" ]] || break
    sleep 1
done
[[ "$devices" == "$serial" ]]
bootvar() {
    fastboot -s "$serial" getvar "$1" 2>&1 | awk -v key="$1:" '$1 == key {print $2}'
}
[[ $(bootvar product) == mondrian && $(bootvar current-slot) == a && $(bootvar is-userspace) == no ]]
fastboot -s "$serial" boot "$out/boot-mondrian-handoff.img"
[[ ${2:-} != --boot-only ]] || exit 0

python3 "$repo/mondrian/display/capture-mac-console.py" '
    uname -r
    counter=0
    while [ ! -c /dev/fb0 ] && [ "$counter" -lt 12 ]; do
        counter=$((counter + 1))
        sleep 1
    done
    for path in /sys/class/drm/card*-* /sys/class/graphics/fb0; do
        [ -e "$path" ] || continue
        echo "$path"
        for name in status enabled modes name virtual_size bits_per_pixel; do
            [ ! -r "$path/$name" ] || { echo "$name:"; cat "$path/$name"; }
        done
    done
    if [ -c /dev/fb0 ] && [ -c /dev/tty1 ]; then
        case "$(cat /sys/class/graphics/fb0/name)" in
            simple*|*simple*) label="BOOTLOADER FRAMEBUFFER" ;;
            *) label="M11A 1440 x 3200 @ 60 Hz" ;;
        esac
        printf "\033[44;97m\033[2J\033[H\n\n   REDMI K60 / MONDRIAN\n\n   Ubuntu display test\n   %s\n\n   \033[41m      RED      \033[42m     GREEN     \033[44m      BLUE     \033[0m\n" "$label" > /dev/tty1
        echo FBCON_PATTERN_WRITTEN=1
    fi
    if [ -d /sys/class/backlight/m11a-panel ]; then
        (
            bl=/sys/class/backlight/m11a-panel
            initial=$(cat "$bl/brightness")
            trap "printf \"%s\\n\" \"$initial\" > \"$bl/brightness\"" EXIT
            for value in 32 128; do
                printf "%s\n" "$value" > "$bl/brightness" || exit 1
                echo "DCS_BRIGHTNESS_REQUEST=$value"
                cat "$bl/actual_brightness"
                sleep 2
            done
        )
    fi
    cat /proc/bus/input/devices
    for path in /sys/bus/spi/devices/spi*; do
        [ -L "$path/driver" ] || continue
        echo "$path driver=$(readlink "$path/driver")"
    done
    [ -d /sys/kernel/debug/dri ] || mount -t debugfs debugfs /sys/kernel/debug
    for path in /sys/kernel/debug/dri/*/state; do
        [ ! -r "$path" ] || awk "/^crtc|^connector|active=|mode:|DSI-/" "$path"
    done
    [ ! -r /sys/kernel/debug/devices_deferred ] || cat /sys/kernel/debug/devices_deferred
    dmesg | awk "tolower(\$0) ~ /m11a|dsi|dsc:|msm_drm|mdss|dpu|fbcon|drm|display|regulator.*failed|dispcc|goodix|geni.*spi/"
' | tee "$out/live.txt"
