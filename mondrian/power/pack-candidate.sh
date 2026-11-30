#!/usr/bin/env bash
set -euo pipefail
work=/work/references/diting-ubuntu/ubuntu-diting/work
src=$work/kernel-src
obj=$work/kernel-obj
strings "$obj/drivers/power/supply/qcom_battmgr.ko" | grep -x xiaomi,mondrian >/dev/null
unpack_bootimg --boot_img internal-reference.img --out internal >&2
mkbootimg --header_version 4 --kernel "$obj/arch/arm64/boot/Image" --ramdisk internal/ramdisk --output boot-mondrian-power-candidate.img
unpack_bootimg --boot_img boot-mondrian-power-candidate.img --out candidate >&2
cmp candidate/ramdisk internal/ramdisk
cmp candidate/kernel "$obj/arch/arm64/boot/Image"
# The known working internal root initramfs and USB descriptor remain identical.
test "$(stat -c %s boot-mondrian-power-candidate.img)" -lt 201326592
make -C "$src" O="$obj" ARCH=arm64 INSTALL_MOD_PATH="$PWD/modules-root" INSTALL_MOD_STRIP=1 modules_install >&2
rm -f modules-root/lib/modules/*/build modules-root/usr/lib/modules/*/build
COPYFILE_DISABLE=1 tar -C modules-root -cJf modules.tar.xz .
cp "$obj/.config" kernel.config
cp "$obj/arch/arm64/boot/dts/qcom/sm8475-xiaomi-mondrian.dtb" candidate.dtb
sha256sum boot-mondrian-power-candidate.img modules.tar.xz kernel.config candidate.dtb > SHA256SUMS
tar -cf - boot-mondrian-power-candidate.img modules.tar.xz kernel.config candidate.dtb SHA256SUMS
