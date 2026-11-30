#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
base="$repo/out/mondrian/display/splash-probe"
out=${1:-$repo/out/mondrian/display/abl-retained}
mkdir -p "$out"

(cd "$base" && shasum -a 256 -c SHA256SUMS >&2)
docker run --rm \
    --mount "type=bind,src=$base,dst=/splash,readonly" \
    --mount "type=bind,src=$repo/mondrian/display,dst=/probe,readonly" \
    --mount type=volume,src=k60-mondrian-kernel,dst=/work,readonly \
    k60-linux-dev:24.04 bash -ec '
        set -euo pipefail
        cd "$(mktemp -d)"
        unpack_bootimg --boot_img /splash/boot-mondrian-handoff.img --out base >&2
        cmp base/ramdisk /splash/initramfs-mondrian-handoff.cpio.lz4
        gcc -Wall -Wextra -Werror -Os -static -s /probe/abl-display-probe.c -o abl-display
        lz4 -dc base/ramdisk | cpio -i --to-stdout mondrian-init > original-init
        grep -qxF "    (sleep 120; reboot -f) &" original-init
        sed -e "\|mount -t proc proc /proc|a echo 10 > /proc/sys/kernel/panic" \
            -e "s/sleep 120; reboot -f/sleep 240; reboot -f/" original-init > probe-init
        busybox sh -n probe-init
        grep -qxF "    (sleep 240; reboot -f) &" probe-init
        printf "file /bin/abl-display %s/abl-display 0755 0 0\n" "$PWD" > override.list
        printf "file /mondrian-init %s/probe-init 0755 0 0\n" "$PWD" >> override.list
        obj=/work/references/diting-ubuntu/ubuntu-diting/work/kernel-obj
        "$obj/usr/gen_init_cpio" -t 0 override.list | lz4 -l -9 -c > override.cpio.lz4
        cat base/ramdisk override.cpio.lz4 > initramfs-mondrian-handoff.cpio.lz4
        mkbootimg --header_version 4 --kernel base/kernel --ramdisk initramfs-mondrian-handoff.cpio.lz4 \
            --output boot-mondrian-handoff.img
        unpack_bootimg --boot_img boot-mondrian-handoff.img --out verified > verification.txt
        cmp base/kernel verified/kernel
        cmp initramfs-mondrian-handoff.cpio.lz4 verified/ramdisk
        cp /splash/sm8475-xiaomi-mondrian.dtb .
        printf "\nRetained ABL kernel and DTB are byte-identical to the verified splash probe.\n" >> verification.txt
        printf "Only the initramfs diagnostic and 240-second return timer were added.\n" >> verification.txt
        sha256sum boot-mondrian-handoff.img initramfs-mondrian-handoff.cpio.lz4 \
            sm8475-xiaomi-mondrian.dtb verification.txt > SHA256SUMS
        tar -cf - boot-mondrian-handoff.img initramfs-mondrian-handoff.cpio.lz4 \
            sm8475-xiaomi-mondrian.dtb verification.txt SHA256SUMS
    ' | tar -xf - -C "$out"
(cd "$out" && shasum -a 256 -c SHA256SUMS)
