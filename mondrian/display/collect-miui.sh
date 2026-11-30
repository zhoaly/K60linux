#!/usr/bin/env bash
# Host-side, read-only MIUI inventory. Uses the single USB-attached device.
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
out=${1:-$repo/out/mondrian/display/miui-$(date +%Y%m%d-%H%M%S)}
mkdir -p "$out"
adb -d get-state | grep -qx device
[[ $(adb -d shell getprop ro.product.device | tr -d '\r') == mondrian ]]
capture() {
    local name=$1 command=$2
    adb -d shell "$command" > "$out/$name.txt" 2> "$out/$name.stderr" || true
}
adb version > "$out/adb-version.txt"
capture identity 'for p in ro.product.device ro.product.model ro.boot.slot_suffix sys.boot_completed ro.build.version.incremental ro.boot.hwversion ro.boot.hwc; do echo "$p=$(getprop "$p")"; done; wm size; wm density'
capture input 'getevent -lp'
capture display 'dumpsys SurfaceFlinger --display-id; ls -l /sys/class/drm/; ls -l /sys/class/backlight/; ls -l /sys/class/mi_display/; cat /sys/class/mi_display/disp-DSI-0/panel_info; cat /sys/class/drm/card0-DSI-1/modes; cat /sys/class/drm/card0-DSI-1/status'
capture touch 'ls -l /sys/bus/spi/devices/; ls -l /sys/bus/spi/devices/spi0.0/; ls -l /sys/class/touch/touch_dev/; cat /sys/bus/spi/devices/spi0.0/of_node/compatible; cat /sys/class/touch/touch_dev/panel_vendor /sys/class/touch/touch_dev/touch_vendor /sys/class/touch/touch_dev/touch_ic_buffer'
capture access 'id; getenforce; cat /proc/cmdline; dmesg | head -n 8; ls /vendor/firmware'
(cd "$out" && shasum -a 256 ./*.txt ./*.stderr > SHA256SUMS)
printf '%s\n' "$out"
