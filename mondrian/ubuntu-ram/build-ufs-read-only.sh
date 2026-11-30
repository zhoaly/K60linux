#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
source_dir=$repo/mondrian/ubuntu-ram
output=${1:-$repo/out/mondrian/ubuntu-ufs-read-only}
install_plan=${2:-}
ram=$repo/out/mondrian/ubuntu-ram-retest
ufs=$repo/out/mondrian/ufs-read-only
mkdir -p "$output"
(cd "$ram" && shasum -a 256 -c SHA256SUMS)
(cd "$ufs" && shasum -a 256 -c SHA256SUMS)

stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
cp -- "$ram/initramfs-mondrian-ubuntu-ram.cpio.lz4" "$ufs/boot-mondrian-handoff.img" "$stage/"
cp -- "$source_dir/init" "$source_dir/ufs-read-only-guard" "$source_dir/ufs-ubuntu-test" "$stage/"
if [[ $install_plan == --boot-internal || $install_plan == --boot-internal-no-timer ]]; then
    cp -- "$source_dir/mount-internal-root" "$stage/k60-mount-root"
    rm -- "$stage/ufs-ubuntu-test"
    if [[ $install_plan == --boot-internal-no-timer ]]; then
        touch "$stage/k60-no-return-timer"
    fi
elif [[ -n $install_plan ]]; then
    mkdir "$stage/k60-install"
    cp -- "$source_dir/install-internal" "$stage/ufs-ubuntu-test"
    cp -- "$install_plan"/{original,proposed}-{backup,main}-{entries,header}.bin "$stage/k60-install/"
    cp -- "$install_plan/gpt-plan.txt" "$stage/k60-install/"
    awk "\$2 == \"ubuntu-rootfs.tar.xz\" {print \$1 \"  rootfs.tar.xz\"}" "$ram/SHA256SUMS" > "$stage/k60-install/rootfs.sha256"
fi
COPYFILE_DISABLE=1 tar --no-xattrs -C "$stage" -cf - . |
    docker run --rm -i --mount type=volume,src=k60-mondrian-kernel,dst=/work,readonly \
        k60-linux-dev:24.04 bash -ec '
set -o pipefail
cd "$(mktemp -d)"
tar -xf -
busybox sh -n init
busybox sh -n ufs-read-only-guard
if [[ -f ufs-ubuntu-test ]]; then bash -n ufs-ubuntu-test; fi

obj=/work/references/diting-ubuntu/ubuntu-diting/work/kernel-obj
cat > overlay.list <<EOF
file /mondrian-init $PWD/init 0755 0 0
file /ufs-read-only-guard $PWD/ufs-read-only-guard 0755 0 0
EOF
if [[ -f ufs-ubuntu-test ]]; then
    printf "file /ufs-ubuntu-test %s/ufs-ubuntu-test 0755 0 0\n" "$PWD" >> overlay.list
fi
if [[ -f k60-mount-root ]]; then
    busybox sh -n k60-mount-root
    printf "file /k60-mount-root %s/k60-mount-root 0755 0 0\n" "$PWD" >> overlay.list
fi
if [[ -f k60-no-return-timer ]]; then
    printf "file /k60-no-return-timer %s/k60-no-return-timer 0444 0 0\n" "$PWD" >> overlay.list
fi
if [[ -d k60-install ]]; then
    printf "dir /k60-install 0700 0 0\n" >> overlay.list
    for file in k60-install/*; do
        printf "file /%s %s/%s 0600 0 0\n" "$file" "$PWD" "$file" >> overlay.list
    done
fi
"$obj/usr/gen_init_cpio" -t 0 overlay.list | lz4 -l -9 -c > ufs-read-only-overlay.cpio.lz4
lz4 -dc ufs-read-only-overlay.cpio.lz4 | cpio -it --quiet > overlay-files.txt
for entry in mondrian-init ufs-read-only-guard; do
    grep -qxF "$entry" overlay-files.txt
done
ramdisk=initramfs-mondrian-ubuntu-ufs-read-only.cpio.lz4
image=boot-mondrian-ubuntu-ufs-read-only.img
cat initramfs-mondrian-ubuntu-ram.cpio.lz4 ufs-read-only-overlay.cpio.lz4 > "$ramdisk"
test "$(( $(stat -c %s "$ramdisk") + 21607578 ))" -lt "$((128 * 1024 * 1024))"

unpack_bootimg --boot_img boot-mondrian-handoff.img --out reference >&2
mkbootimg --header_version 4 --kernel reference/kernel --ramdisk "$ramdisk" --output "$image"
test "$(stat -c %s "$image")" -lt "$((192 * 1024 * 1024))"
unpack_bootimg --boot_img "$image" --out unpacked > verification.txt
cmp unpacked/kernel reference/kernel
cmp unpacked/ramdisk "$ramdisk"
printf "\nVerified UFS-enabled kernel and unchanged Ubuntu RAM archive followed by the read-only CPIO overlay.\n" >> verification.txt
sha256sum "$image" "$ramdisk" ufs-read-only-overlay.cpio.lz4 > SHA256SUMS
tar -cf - "$image" "$ramdisk" ufs-read-only-overlay.cpio.lz4 verification.txt SHA256SUMS
' | tar -xf - -C "$output"
(cd "$output" && shasum -a 256 -c SHA256SUMS)
