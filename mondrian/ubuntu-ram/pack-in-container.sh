#!/usr/bin/env bash
set -euo pipefail

obj=/work/references/diting-ubuntu/ubuntu-diting/work/kernel-obj
ramdisk=initramfs-mondrian-ubuntu-ram.cpio.lz4
image=boot-mondrian-ubuntu-ram.img
busybox=$(command -v busybox)
"$busybox" sh -n init

unpack_bootimg --boot_img boot-mondrian-handoff.img --out reference >&2
tar -tJf ubuntu-rootfs.tar.xz > rootfs-files.txt
for entry in ./usr/lib/systemd/systemd ./proc/ ./sys/ ./dev/; do
    grep -qxF "$entry" rootfs-files.txt
done

cat > initramfs.list <<EOF
dir /bin 0755 0 0
dir /dev 0755 0 0
dir /proc 0555 0 0
dir /sys 0555 0 0
dir /newroot 0755 0 0
nod /dev/console 0600 0 0 c 5 1
nod /dev/null 0666 0 0 c 1 3
file /bin/busybox $busybox 0755 0 0
file /mondrian-init $PWD/init 0755 0 0
slink /init mondrian-init 0777 0 0
file /ubuntu-rootfs.tar.xz $PWD/ubuntu-rootfs.tar.xz 0644 0 0
EOF
applets=$("$busybox" --list)
for applet in ln mkdir mount reboot seq sleep switch_root tar; do
    grep -qx "$applet" <<< "$applets"
    printf 'slink /bin/%s busybox 0777 0 0\n' "$applet" >> initramfs.list
done

"$obj/usr/gen_init_cpio" -t 0 initramfs.list | lz4 -l -9 -c > "$ramdisk"
lz4 -dc "$ramdisk" | cpio -it --quiet > initramfs-files.txt
grep -qx mondrian-init initramfs-files.txt
grep -qx init initramfs-files.txt
grep -qx ubuntu-rootfs.tar.xz initramfs-files.txt
test "$(( $(stat -c %s "$ramdisk") + 21607578 ))" -lt "$((128 * 1024 * 1024))"
mkbootimg --header_version 4 --kernel reference/kernel --ramdisk "$ramdisk" --output "$image"
test "$(stat -c %s "$image")" -lt "$((192 * 1024 * 1024))"
unpack_bootimg --boot_img "$image" --out unpacked > verification.txt
cmp unpacked/kernel reference/kernel
cmp unpacked/ramdisk "$ramdisk"
printf '\nKernel matches the verified early FDT shell boot image.\n' >> verification.txt
sha256sum "$image" "$ramdisk" ubuntu-rootfs.tar.xz > SHA256SUMS
tar -cf - "$image" "$ramdisk" verification.txt SHA256SUMS
