#!/usr/bin/env bash
set -euo pipefail
archive=${1:?Usage: prepare-ubuntu.sh MODULES_ARCHIVE EXPECTED_SHA256}
expected=${2:?Expected module archive SHA256 required}
[[ $(id -u) == 0 && $(uname -r) == 7.2.10-diting ]]
[[ $(findmnt -n -o SOURCE /) == /dev/sda38 ]]
[[ $(sha256sum "$archive" | cut -d' ' -f1) == "$expected" ]]
python3 -c 'import lzma'
command -v depmod >/dev/null
command -v modprobe >/dev/null
grep -qx PARTNAME=modem_a /sys/class/block/sde7/uevent
[[ $(blockdev --getro /dev/sde7) == 1 ]]
mountpoint=/run/k60-modem-firmware
mkdir -p "$mountpoint"
if ! mountpoint -q "$mountpoint"; then
    mount -t vfat -o ro,nodev,nosuid,noexec /dev/sde7 "$mountpoint"
fi
findmnt -n -o OPTIONS "$mountpoint" | grep -q '^ro,'
trap 'umount "$mountpoint"' EXIT
source_dir=$mountpoint/image
firmware_dir=/usr/lib/firmware/qcom/sm8475/xiaomi/mondrian
mkdir -p "$firmware_dir"
for file in "$source_dir"/adsp.mdt "$source_dir"/adsp.b[0-9][0-9] "$source_dir"/adspr.jsn "$source_dir"/adspua.jsn; do
    [[ -f $file ]]
    if ! cmp -s "$file" "$firmware_dir/${file##*/}"; then
        install -m 0644 "$file" "$firmware_dir/${file##*/}"
    fi
    cmp "$file" "$firmware_dir/${file##*/}"
done
sha256sum "$firmware_dir"/*
umount "$mountpoint"
trap - EXIT
# Merge only the dependency closure from this build; do not install distro kernels.
backup=/var/lib/k60-validation/power-before-modules.tar.gz
mkdir -p /var/lib/k60-validation
if [[ -d /usr/lib/modules/7.2.10-diting && ! -e $backup ]]; then
    tar -czf "$backup" -C /usr/lib/modules 7.2.10-diting
fi
[[ -L /lib ]]
power_stage=$(mktemp -d /var/tmp/k60-power-modules.XXXXXX)
trap 'rm -rf -- "$power_stage"' EXIT
python3 -c 'import lzma,shutil,sys; f=lzma.open(sys.argv[1],"rb"); shutil.copyfileobj(f,sys.stdout.buffer)' "$archive" | tar -xf - -C "$power_stage"
install -d /usr/lib/modules/7.2.10-diting
cp -a "$power_stage/lib/modules/7.2.10-diting/." /usr/lib/modules/7.2.10-diting/
rm -rf -- "$power_stage"
trap - EXIT
depmod -a 7.2.10-diting
for module in qcom_pd_mapper qrtr_smd qcom_glink_smem pmic_glink qcom_battmgr qcom_q6v5_pas; do
    modprobe --show-depends "$module"
done
cat > /etc/modules-load.d/k60-power-candidate.conf <<'CONF'
qcom_pd_mapper
qrtr_smd
qcom_glink_smem
pmic_glink
qcom_battmgr
qcom_q6v5_pas
CONF
sync
echo POWER_CANDIDATE_PREREQUISITES_INSTALLED=1
