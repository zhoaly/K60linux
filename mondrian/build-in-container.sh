#!/usr/bin/env bash
set -euo pipefail

ref=/work/references/diting-ubuntu/ubuntu-diting
src=$PWD/kernel-src
obj=$PWD/kernel-obj
artifacts=$PWD/artifacts
test "$(uname -m)" = aarch64
mkdir "$obj" "$artifacts"
cp -a "$ref/work/kernel-src" "$src"
cp "$ref/output/kernel/config-7.2.10-diting" "$obj/.config"
cp sm8475-xiaomi-mondrian.dts "$src/arch/arm64/boot/dts/qcom/"
make -C "$src" ARCH=arm64 O="$obj" olddefconfig >&2
make -C "$src" -j4 ARCH=arm64 O="$obj" qcom/sm8475-xiaomi-mondrian.dtb >&2
dtb="$artifacts/sm8475-xiaomi-mondrian.dtb"
cp "$obj/arch/arm64/boot/dts/qcom/sm8475-xiaomi-mondrian.dtb" "$dtb"

# The reused kernel Image must contain these drivers before /init can configure USB.
for symbol in BLK_DEV_INITRD RD_GZIP DEVTMPFS CONFIGFS_FS USB_DWC3 USB_DWC3_QCOM \
    USB_GADGET USB_CONFIGFS USB_CONFIGFS_ACM I2C_QCOM_GENI QCOM_GPI_DMA PHY_SNPS_EUSB2 \
    PHY_NXP_PTN3222 REGULATOR_QCOM_RPMH PSTORE_CONSOLE PSTORE_RAM; do
    grep -qx "CONFIG_${symbol}=y" "$obj/.config"
done

busybox=$(command -v busybox)
"$busybox" sh -n init
readelf -h "$busybox" | grep -F AArch64 >&2
rez="$ref/work/kernel-obj/usr/gen_init_cpio"
cat > initramfs.list <<EOF
dir /bin 0755 0 0
dir /dev 0755 0 0
dir /proc 0555 0 0
dir /sys 0555 0 0
nod /dev/console 0600 0 0 c 5 1
nod /dev/null 0666 0 0 c 1 3
file /bin/busybox $busybox 0755 0 0
file /init $PWD/init 0755 0 0
EOF
applets=$($busybox --list)
for applet in cat dmesg ln ls mkdir mount reboot seq setsid sh sleep stty tr uname; do
    grep -qx "$applet" <<< "$applets"
    printf 'slink /bin/%s busybox 0777 0 0\n' "$applet" >> initramfs.list
done
initrd="$artifacts/initramfs-mondrian.cpio.gz"
"$rez" -t 0 initramfs.list | gzip -n > "$initrd"
printf 'dir /vendor 0755 0 0\n' > vendor-ramdisk.list
"$rez" -t 0 vendor-ramdisk.list | gzip -n > vendor-ramdisk.cpio.gz

kernel="$ref/output/kernel/Image-7.2.10-diting"
boot="$artifacts/boot-mondrian-offline.img"
vendor="$artifacts/vendor_boot-mondrian-offline.img"
# The merged stock base retains the Qualcomm ID properties of DTB #1.
cp "$dtb" vendor-abl.dtb
for property in qcom,msm-id qcom,board-id; do
    read -r -a identifiers <<< "$(fdtget -t x mondrian-stock-merged.dtb / "$property")"
    test "${#identifiers[@]}" -eq 2
    fdtput -t x vendor-abl.dtb / "$property" "${identifiers[@]}"
done
mkbootimg --header_version 4 --kernel "$kernel" --ramdisk "$initrd" \
    --cmdline 'rdinit=/init console=tty0 loglevel=7 ignore_loglevel mondrian.usb=1' --output "$boot"
mkbootimg --header_version 4 --pagesize 4096 --base 0 \
    --kernel_offset 0x8000 --ramdisk_offset 0x01000000 --tags_offset 0x100 --dtb_offset 0x01f00000 \
    --dtb vendor-abl.dtb --vendor_ramdisk vendor-ramdisk.cpio.gz --vendor_boot "$vendor"

report="$artifacts/verification.txt"
unpack_bootimg --boot_img "$boot" --out unpacked-boot > "$report"
unpack_bootimg --boot_img "$vendor" --out unpacked-vendor >> "$report"
cmp "$kernel" unpacked-boot/kernel
cmp "$initrd" unpacked-boot/ramdisk
cmp vendor-abl.dtb unpacked-vendor/dtb
gzip -dc "$initrd" | cpio -it --quiet > "$artifacts/initramfs-files.txt"
grep -qx init "$artifacts/initramfs-files.txt"
grep -qx dev/console "$artifacts/initramfs-files.txt"
printf '\nCandidate compatibles: ' >> "$report"
fdtget "$dtb" / compatible >> "$report"
test "$(fdtget "$dtb" / compatible)" = 'xiaomi,mondrian qcom,sm8475'
for property in qcom,msm-id qcom,board-id; do
    packed=$(fdtget -t x unpacked-vendor/dtb / "$property")
    test "$packed" = "$(fdtget -t x mondrian-stock-merged.dtb / "$property")"
    printf 'Packaged DTB %s: %s\n' "$property" "$packed" >> "$report"
done

python3 - "$dtb" >> "$report" <<'PY'
import json
import os
import struct
import subprocess
import sys

with open('layout.json', encoding='utf-8') as stock_file:
    stock_layout = json.load(stock_file)
with open('artifacts/boot-mondrian-offline.img', 'rb') as boot_file:
    boot = boot_file.read(4096)
with open('artifacts/vendor_boot-mondrian-offline.img', 'rb') as vendor_file:
    vendor = vendor_file.read(4096)
assert struct.unpack_from('<I', boot, 40)[0] == stock_layout['boot']['header_version']
stock_vendor = stock_layout['vendor_boot']
for field, offset, encoding in (
    ('header_version', 8, '<I'), ('page_size', 12, '<I'),
    ('kernel_address', 16, '<I'), ('ramdisk_address', 20, '<I'),
    ('tags_address', 2076, '<I'), ('dtb_load_address', 2104, '<Q'),
):
    expected = stock_vendor[field]
    if isinstance(expected, str):
        expected = int(expected, 16)
    assert struct.unpack_from(encoding, vendor, offset)[0] == expected, field
assert os.path.getsize('artifacts/boot-mondrian-offline.img') < 0xC000000
assert os.path.getsize('artifacts/vendor_boot-mondrian-offline.img') < 0x6000000
print('Boot v4 geometry matches stock, both images fit Fastboot partition sizes.')

def ranges(blob):
    nodes = subprocess.check_output(['fdtget', '-l', blob, '/reserved-memory'], text=True)
    regions = []
    for node in nodes.splitlines():
        values = subprocess.check_output(
            ['fdtget', '-d', '', '-t', 'x', blob, f'/reserved-memory/{node}', 'reg'],
            text=True,
        ).split()
        if values:
            high, low, size_high, size_low = (int(cell, 16) for cell in values)
            regions.append(((high << 32) | low, (size_high << 32) | size_low))
    return regions

stock = set(ranges('mondrian-stock-merged.dtb'))
candidate = ranges(sys.argv[1])
assert stock <= set(candidate), f'Missing stock ranges: {sorted(stock - set(candidate))}'
ordered = sorted(candidate)
assert all(start + size <= next_start for (start, size), (next_start, _) in zip(ordered, ordered[1:]))
print(f'{len(stock)} stock fixed reserved-memory ranges carried over; no overlapping candidate ranges.')
for start, size in sorted(set(candidate) - stock):
    print(f'Additional inherited SM8450 reservation: 0x{start:x} + 0x{size:x}')
PY

if fdtoverlay -i vendor-abl.dtb -o overlay-test.dtb dtbo-20.dtbo > overlay-test.log 2>&1; then
    printf 'Stock DTBO #20 merged in libfdt; its vendor properties still need review.\n' >> "$report"
else
    printf 'Stock DTBO #20 does not apply to the mainline DTB:\n' >> "$report"
    cat overlay-test.log >> "$report"
fi
printf 'Offline pair only. ABL DTB selection and USB are still untested.\n' >> "$report"
(
    cd "$artifacts"
    sha256sum -- *.img *.dtb *.cpio.gz *.txt > SHA256SUMS
    tar -cf - -- *.img *.dtb *.cpio.gz *.txt SHA256SUMS
)
