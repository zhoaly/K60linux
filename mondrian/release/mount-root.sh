#!/bin/busybox sh
# Initramfs hook. Resolve a unique ubuntu_root partition by GPT label.
set -eu
root=
for entry in /sys/class/block/sd*; do
    [ -f "$entry/partition" ] || continue
    busybox grep -qx 'PARTNAME=ubuntu_root' "$entry/uevent" || continue
    [ -z "$root" ] || { echo 'Multiple ubuntu_root partitions' >&2; exit 1; }
    root=/dev/${entry##*/}
done
[ -n "$root" ] && [ -b "$root" ]
case "$(busybox readlink -f "/sys/class/block/${root##*/}")" in
    */1d84000.*/*) ;;
    *) echo 'ubuntu_root is not on the expected UFS controller' >&2; exit 1 ;;
esac
mount -t ext4 -o ro,noload "$root" /newroot
test -x /newroot/usr/lib/systemd/systemd
umount /newroot
parent=$(busybox readlink -f "/sys/class/block/${root##*/}/..")
disk=/dev/${parent##*/}
busybox blockdev --setrw "$disk"
for entry in "$parent"/sd*; do
    [ -f "$entry/partition" ] || continue
    node=/dev/${entry##*/}
    [ "$node" = "$root" ] || busybox blockdev --setro "$node"
done
busybox blockdev --setrw "$root"
mount -t ext4 "$root" /newroot
mount -t tmpfs -o mode=0755 tmpfs /newroot/run
