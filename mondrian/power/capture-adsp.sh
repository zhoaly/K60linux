#!/usr/bin/env bash
set -u
export LC_ALL=C
printf 'BOOT_ID='; cat /proc/sys/kernel/random/boot_id
printf 'ROOT='; findmnt -n -o SOURCE,FSTYPE,OPTIONS /
printf 'SYSTEM='; systemctl is-system-running
printf '\n[failures]\n'; systemctl --failed --no-legend --plain
printf '\n[candidate_node]\n'
if [[ -d /sys/firmware/devicetree/base/pmic-glink ]]; then
 tr '\0' '\n' < /sys/firmware/devicetree/base/pmic-glink/compatible
else
 echo CANDIDATE_DT_NODE_MISSING=1
fi
printf '\n[remoteproc]\n'
for d in /sys/class/remoteproc/remoteproc*; do
 [[ -e $d ]] || continue
 for field in name firmware state recovery; do
  [[ -r $d/$field ]] && printf '%s %s=%s\n' "${d##*/}" "$field" "$(cat "$d/$field")"
 done
done
printf '\n[rpmsg]\n'
for d in /sys/bus/rpmsg/devices/*; do
 [[ -e $d ]] || continue
 echo "$d"
 [[ ! -r $d/name ]] || cat "$d/name"
done
printf '\n[power_status]\n'
/usr/local/sbin/k60-power-status
printf '\n[driver_logs]\n'
sudo -n dmesg | grep -Ei 'adsp|remoteproc|glink|qcom.*batt|battery|charger|firmware|qmi|qrtr|pdr|iommu.*fault|panic|fatal' | tail -n 180
printf '\n[boot_lun_readonly]\n'; sudo -n blockdev --getro /dev/sde
