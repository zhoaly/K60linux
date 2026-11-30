#!/usr/bin/env bash
set -euo pipefail

work=/work/references/diting-ubuntu/ubuntu-diting/work
src=$work/kernel-src
obj=$work/kernel-obj
arch=$src/arch/arm64/kernel
fdt=$src/scripts/dtc/libfdt

cp sm8475-xiaomi-mondrian.dts "$src/arch/arm64/boot/dts/qcom/"
make -C "$src" O="$obj" ARCH=arm64 -j4 qcom/sm8475-xiaomi-mondrian.dtb >&2
cp "$obj/arch/arm64/boot/dts/qcom/sm8475-xiaomi-mondrian.dtb" .
for symbol in SCSI BLK_DEV_SD SCSI_UFSHCD SCSI_UFSHCD_PLATFORM SCSI_UFS_QCOM PHY_QCOM_QMP_UFS EFI_PARTITION; do
    grep -qx "CONFIG_${symbol}=y" "$obj/.config"
done

gcc -O2 -I "$fdt" merge.c test.c "$fdt"/{fdt,fdt_ro,fdt_rw,fdt_sw,fdt_wip,fdt_strerror,fdt_addresses}.c -o test-merge
./test-merge mondrian-stock-merged.dtb sm8475-xiaomi-mondrian.dtb >&2

if ! grep -q 'mondrian_early_fdt(dt_virt)' "$arch/setup.c"; then
    patch -d "$src" -p1 < setup.patch >&2
fi
objects='obj-y += mondrian-early.o mondrian-merge.o mondrian-dtb.o'
if ! grep -qxF "$objects" "$arch/Makefile"; then
    printf '\n%s\n' "$objects" >> "$arch/Makefile"
fi
cp early.c "$arch/mondrian-early.c"
cp merge.c "$arch/mondrian-merge.c"
cp handoff.h "$arch/handoff.h"
cp sm8475-xiaomi-mondrian.dtb "$arch/mondrian-mainline.dtb"
cat > "$arch/mondrian-dtb.S" <<EOF
.section .init.rodata,"a"
.balign 8
.global mondrian_compiled_dtb
mondrian_compiled_dtb:
.incbin "$arch/mondrian-mainline.dtb"
EOF

make -C "$src" O="$obj" ARCH=arm64 -j8 \
    KBUILD_BUILD_USER=diting KBUILD_BUILD_HOST=ubuntu-diting \
    KBUILD_BUILD_TIMESTAMP=2026-10-11 KBUILD_BUILD_VERSION=46 LOCALVERSION= Image >&2
nm "$obj/vmlinux" > kernel-symbols.txt
grep -E ' [tTrRdD] mondrian_(early_fdt|compiled_dtb)$' kernel-symbols.txt >&2
test "$(grep -Ec ' [tTrRdD] mondrian_(early_fdt|compiled_dtb)$' kernel-symbols.txt)" -eq 2

busybox=$(command -v busybox)
"$busybox" sh -n init
"$busybox" sh -n ufs-check
cat > initramfs.list <<EOF
dir /bin 0755 0 0
dir /dev 0755 0 0
dir /proc 0555 0 0
dir /sys 0555 0 0
dir /tmp 0755 0 0
nod /dev/console 0600 0 0 c 5 1
nod /dev/null 0666 0 0 c 1 3
file /bin/busybox $busybox 0755 0 0
file /mondrian-init $PWD/init 0755 0 0
file /bin/ufs-check $PWD/ufs-check 0755 0 0
EOF
applets=$($busybox --list)
for applet in awk blockdev cat dd dmesg ln ls mkdir mount readlink reboot seq setsid sha256sum sh sleep stty tr uname; do
    grep -qx "$applet" <<< "$applets"
    printf 'slink /bin/%s busybox 0777 0 0\n' "$applet" >> initramfs.list
done
"$obj/usr/gen_init_cpio" -t 0 initramfs.list | lz4 -l -9 -c > initramfs-mondrian-handoff.cpio.lz4
lz4 -dc initramfs-mondrian-handoff.cpio.lz4 | cpio -it --quiet > initramfs-files.txt
grep -qx mondrian-init initramfs-files.txt
grep -qx bin/ufs-check initramfs-files.txt

mkbootimg --header_version 4 --kernel "$obj/arch/arm64/boot/Image" \
    --ramdisk initramfs-mondrian-handoff.cpio.lz4 --output boot-mondrian-handoff.img
test "$(stat -c %s boot-mondrian-handoff.img)" -lt 201326592
unpack_bootimg --boot_img boot-mondrian-handoff.img --out unpacked > verification.txt
cmp unpacked/kernel "$obj/arch/arm64/boot/Image"
cmp unpacked/ramdisk initramfs-mondrian-handoff.cpio.lz4
printf '\nEmbedded DTB and handoff symbols confirmed. Initramfs legacy LZ4 matches the stock vendor format.\n' >> verification.txt
sha256sum boot-mondrian-handoff.img initramfs-mondrian-handoff.cpio.lz4 sm8475-xiaomi-mondrian.dtb verification.txt > SHA256SUMS
tar -cf - boot-mondrian-handoff.img initramfs-mondrian-handoff.cpio.lz4 sm8475-xiaomi-mondrian.dtb verification.txt SHA256SUMS
