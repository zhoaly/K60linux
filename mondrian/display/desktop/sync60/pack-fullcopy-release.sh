#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd)
trial=${1:-"$repo/out/mondrian/display/fullcopy60-20261130"}
out=${2:-"$repo/out/mondrian/display/fullcopy60-release-20261130"}
mkdir -p "$out"
out=$(cd "$out" && pwd)
trial=$(cd "$trial" && pwd)
previous="$repo/out/mondrian/audio/persistent"
(cd "$trial" && shasum -a 256 -c SHA256SUMS)
(cd "$previous" && shasum -a 256 -c SHA256SUMS)

docker run --rm -i \
    --mount "type=bind,src=$repo/mondrian/display/desktop,dst=/desktop,readonly" \
    --mount "type=bind,src=$trial,dst=/trial,readonly" \
    --mount "type=bind,src=$previous,dst=/previous,readonly" \
    --mount "type=bind,src=$out,dst=/out" \
    --mount type=volume,src=k60-mondrian-kernel,dst=/work,readonly \
    k60-linux-dev:24.04 bash -se <<'BUILD'
set -euo pipefail
cd "$(mktemp -d)"
gen=/work/references/diting-ubuntu/ubuntu-diting/work/kernel-obj/usr/gen_init_cpio
unpack_bootimg --boot_img /previous/boot-mondrian-audio.img --out previous
unpack_bootimg --boot_img /trial/boot-mondrian-abl-fullcopy60-test.img --out trial
cmp -n "$(stat -c %s previous/ramdisk)" previous/ramdisk trial/ramdisk
fdtget -p /trial/fullcopy60.dtb /chosen/framebuffer@b8000000 | grep -qx xiaomi,abl-full-copy-test
python3 - <<'PY'
from pathlib import Path
assert Path("trial/kernel").read_bytes().count(Path("/trial/fullcopy60.dtb").read_bytes()) == 1
marker = b"# This overlay is for a Fastboot temporary boot."
hook = Path("/trial/k60-mount-root").read_bytes()
assert hook.count(marker) == 1 and b"k60-adreno-profile/load" in hook
Path("k60-mount-root").write_bytes(hook.split(marker)[0])
PY
cat /desktop/sync60/mount-fullcopy-release.sh >> k60-mount-root
cp /desktop/adreno/start-persistent.sh k60-fullcopy-start
busybox sh -n k60-mount-root
busybox sh -n k60-fullcopy-start
if grep -Eq 'system\.control|mondrian-return\.timer\.d|zz-sync60-trial' k60-mount-root; then
    exit 1
fi
cat > overlay.list <<EOF
file /k60-mount-root $PWD/k60-mount-root 0755 0 0
file /k60-fullcopy-start $PWD/k60-fullcopy-start 0755 0 0
EOF
"$gen" -t 0 overlay.list | lz4 -l -9 -c > overlay.lz4
cat previous/ramdisk overlay.lz4 > ramdisk
image=/out/boot-mondrian-abl-fullcopy60.img
mkbootimg --header_version 4 --kernel trial/kernel --ramdisk ramdisk --output "$image"
unpack_bootimg --boot_img "$image" --out verified > /out/header.txt
cmp trial/kernel verified/kernel
cmp ramdisk verified/ramdisk
test "$(stat -c %s "$image")" -lt 201326592
digest=$(sha256sum "$image" | cut -d ' ' -f1)
bytes=$(stat -c %s "$image")

python3 - "$bytes" "$digest" <<'PY'
from pathlib import Path
import sys
before = Path("/previous/k60-mark-slot-healthy").read_text()
start = before.index("digest=$(head -c")
finish = before.index("exec /usr/local/libexec/k60-mark-slot-success")
length, checksum = sys.argv[1:]
policy = (
    f"digest=$(head -c {length} /dev/sde43 | sha256sum)\n"
    f"if [[ ${{digest%% *}} != {checksum} ]]; then\n"
    + "\n".join("  " + line for line in before[start:finish].strip().splitlines())
    + "\nfi\n"
)
Path("k60-mark-slot-healthy").write_text(before[:start] + policy + before[finish:])
Path("verify-image-policy").write_text(policy.replace("/dev/sde43", '"$1"'))
PY
bash -n k60-mark-slot-healthy
bash -euo pipefail verify-image-policy "$image"
bash -euo pipefail verify-image-policy /previous/boot-mondrian-audio.img
if bash -euo pipefail verify-image-policy /trial/boot-mondrian-abl-fullcopy60-test.img; then
    exit 1
fi
install -m 0755 k60-mark-slot-healthy /out/
install -m 0644 k60-mount-root k60-fullcopy-start /out/
(cd /out && sha256sum "${image##*/}" k60-mark-slot-healthy header.txt k60-mount-root k60-fullcopy-start > SHA256SUMS)
BUILD
(cd "$out" && shasum -a 256 -c SHA256SUMS)
