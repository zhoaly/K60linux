#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
source_dir=$repo/mondrian/ubuntu-ram
output=${1:-$repo/out/mondrian/ubuntu-ram}
shell_boot=${2:-$repo/out/mondrian/early-fdt-shell/boot-mondrian-handoff.img}
base=ubuntu-base-26.04.1-base-arm64.tar.gz
release=https://cdimage.ubuntu.com/ubuntu-base/releases/26.04/release
build_image=k60-ubuntu-ram:26.04

test -f "$shell_boot"
mkdir -p "$output"
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/context" "$stage/pack"

curl -fLsS --retry 2 "$release/SHA256SUMS" -o "$stage/ubuntu-sha256"
if [[ ! -f "$output/$base" ]]; then
    curl -fLsS --retry 2 "$release/$base" -o "$stage/$base"
    mv -- "$stage/$base" "$output/$base"
fi
(
    cd "$output"
    awk -v file="$base" '$2 == file || $2 == "*" file' "$stage/ubuntu-sha256" | shasum -a 256 -c
)

cp -- "$output/$base" "$source_dir/Dockerfile" "$source_dir/"*.service "$source_dir/"*.timer "$stage/context/"
export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"
docker build --platform linux/arm64 -t "$build_image" "$stage/context"
docker run --rm --pull never "$build_image" /bin/bash -ec '
    . /etc/os-release
    printf "%s\n" "$PRETTY_NAME"
    dpkg --print-architecture
    readlink -f /sbin/init
    /usr/lib/systemd/systemd --version
    systemctl --root=/ is-enabled mondrian-serial.service mondrian-usb-network.service mondrian-return.timer
    systemd-analyze verify /etc/systemd/system/mondrian-*.service /etc/systemd/system/mondrian-return.timer
' | tee "$output/rootfs-verification.txt"

docker run --rm --pull never --entrypoint /bin/tar "$build_image" --numeric-owner \
    --exclude=./.dockerenv '--exclude=./proc/*' '--exclude=./sys/*' '--exclude=./dev/*' \
    '--exclude=./run/*' --exclude=./etc/resolv.conf --exclude=./etc/hosts -C / -cf - . \
    | xz -T4 -4 > "$stage/pack/ubuntu-rootfs.tar.xz"
cp -- "$shell_boot" "$stage/pack/boot-mondrian-handoff.img"
cp -- "$source_dir/init" "$source_dir/pack-in-container.sh" "$stage/pack/"
COPYFILE_DISABLE=1 tar --no-xattrs -C "$stage/pack" -cf - . \
    | docker run --rm -i --mount type=volume,src=k60-mondrian-kernel,dst=/work,readonly \
        k60-linux-dev:24.04 bash -ec 'cd "$(mktemp -d)"; tar -xf -; bash pack-in-container.sh' \
    | tar -xf - -C "$output"
mv -- "$stage/pack/ubuntu-rootfs.tar.xz" "$output/"
(cd "$output" && shasum -a 256 -c SHA256SUMS)
