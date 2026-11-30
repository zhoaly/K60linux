#!/usr/bin/env bash
# Package an already-built, firmware-free K60 Image into an Android v4 boot image.
set -euo pipefail
[[ $# == 3 ]] || { echo 'Usage: build-boot.sh KERNEL_IMAGE GEN_INIT_CPIO OUTPUT_IMAGE' >&2; exit 2; }
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
kernel=$(realpath "$1"); gen=$(realpath "$2"); out=$(realpath -m "$3")
[[ -s "$kernel" && -x "$gen" ]]
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp /usr/bin/busybox "$work/busybox"
cp "$repo/mondrian/ubuntu-ram/init" "$work/init"
cp "$repo/mondrian/ubuntu-ram/ufs-read-only-guard" "$work/guard"
cp "$repo/mondrian/release/mount-root.sh" "$work/mount-root"
cat > "$work/list" <<LIST
dir /bin 0755 0 0
dir /dev 0755 0 0
dir /proc 0755 0 0
dir /sys 0755 0 0
dir /newroot 0755 0 0
nod /dev/console 0600 0 0 c 5 1
nod /dev/null 0666 0 0 c 1 3
file /bin/busybox $work/busybox 0755 0 0
file /init $work/init 0755 0 0
file /ufs-read-only-guard $work/guard 0755 0 0
file /k60-mount-root $work/mount-root 0755 0 0
LIST
for app in ln mkdir mount umount reboot seq sleep switch_root tar; do
    printf 'slink /bin/%s busybox 0777 0 0\n' "$app" >> "$work/list"
done
"$gen" -t 0 "$work/list" | lz4 -l -9 -c > "$work/ramdisk.lz4"
mkbootimg --header_version 4 --kernel "$kernel" --ramdisk "$work/ramdisk.lz4" --output "$out"
