#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
out=${1:-$repo/out/mondrian/wifi/pcie-probe}
mkdir -p "$out"
out=$(cd "$out" && pwd)

docker run --rm -i \
    --env "K60_BLUETOOTH_PROBE=${K60_BLUETOOTH_PROBE:-0}" \
    --env "K60_AUDIO_PROBE=${K60_AUDIO_PROBE:-0}" \
    --mount "type=bind,src=$repo,dst=/repo,readonly" \
    --mount "type=bind,src=$repo/out/mondrian/adreno-render/firmware-mondrian,dst=/firmware,readonly" \
    --mount "type=bind,src=$out,dst=/out" \
    --mount type=volume,src=k60-mondrian-kernel,dst=/work \
    k60-linux-dev:24.04 bash -se <<'BUILD'
set -euo pipefail
cd "$(mktemp -d)"
stage=$PWD
tree=/work/references/diting-ubuntu/ubuntu-diting/work
src=$tree/kernel-src
obj=$tree/kernel-obj
arch=$src/arch/arm64/kernel
goodix=$src/drivers/input/touchscreen/goodix_berlin_core.c
display=/repo/mondrian/display
adreno=/repo/out/mondrian/adreno-render/candidate-mondrian
persistent=/repo/out/mondrian/adreno-persistent
power=/repo/out/mondrian/power/candidate
version=7.2.10-diting
(cd "$adreno" && sha256sum -c SHA256SUMS)
(cd "$persistent" && sha256sum -c SHA256SUMS)
(cd /firmware && sha256sum -c SHA256SUMS)

cp "$adreno/adreno.dtb" base.dtb
pcie=/soc@0/pcie@1c00000
phy=/soc@0/phy@1c06000
rsc=/soc@0/rsc@17a00000
test "$(fdtget base.dtb "$pcie" status)" = disabled
test "$(fdtget base.dtb "$phy" compatible)" = qcom,sm8475-qmp-gen3x1-pcie-phy
if fdtget base.dtb "$pcie" msi-map >/dev/null 2>&1; then exit 1; fi
dtc -qqq -I dtb -O dts -o base.dts base.dtb
next_phandle=$(python3 -c 'import re; from pathlib import Path; print(1 + max(int(v, 16) for v in re.findall(r"\bphandle = <0x([0-9a-f]+)>;", Path("base.dts").read_text())))')
fdtput -c base.dtb /__symbols__
while read -r label path; do
    fdtget -p base.dtb "$path" >/dev/null
    if ! fdtget base.dtb "$path" phandle >/dev/null 2>&1; then
        fdtput -t x base.dtb "$path" phandle "$(printf '%x' "$next_phandle")"
        next_phandle=$((next_phandle + 1))
    fi
    fdtput -t s base.dtb /__symbols__ "$label" "$path"
done < <(
cat <<MAP
pcie0 $pcie
pcie0_phy $phy
pcieport0 $pcie/pcie@0
apps_rsc $rsc
tlmm /soc@0/pinctrl@f100000
pm8350_regulators $rsc/regulators-0
pm8350c_regulators $rsc/regulators-1
vreg_s10b $rsc/regulators-0/smps10
vreg_l5b $rsc/regulators-0/ldo5
vreg_l10c $rsc/regulators-1/ldo10
MAP
if [[ $K60_AUDIO_PROBE == capture || $K60_AUDIO_PROBE == speaker ]]; then
    gpr=/soc@0/remoteproc@3000000/glink-edge/gpr
    printf '%s\n' "q6apm $gpr/service@1" "q6apmbedai $gpr/service@1/bedais" \
        'swr2 /soc@0/soundwire@33b0000' 'txmacro /soc@0/codec@3220000'
    if [[ $K60_AUDIO_PROBE == speaker ]]; then
        printf '%s\n' "q6prmcc $gpr/service@2/clock-controller"
    fi
fi
)
dtc -@ -I dts -O dtb -o pcie0.dtbo /repo/mondrian/wifi/pcie0.dtso
fdtoverlay -i base.dtb -o mondrian-wifi.dtb pcie0.dtbo
test "$(fdtget mondrian-wifi.dtb "$pcie" status)" = okay
test "$(fdtget mondrian-wifi.dtb "$phy" status)" = okay
test "$(fdtget mondrian-wifi.dtb "$pcie/pcie@0/wifi@0" compatible)" = pci17cb,1103
test "$(fdtget mondrian-wifi.dtb /wcn6855-pmu compatible)" = qcom,wcn6855-pmu
test "$(fdtget mondrian-wifi.dtb /soc@0/pcie@1c08000 status)" = disabled
if [[ $K60_BLUETOOTH_PROBE == 1 ]]; then
    dtc -@ -I dts -O dtb -o bluetooth.dtbo /repo/mondrian/bluetooth/bluetooth.dtso
    fdtoverlay -i mondrian-wifi.dtb -o mondrian-bluetooth.dtb bluetooth.dtbo
    uart=/soc@0/geniqup@8c0000/serial@894000
    test "$(fdtget mondrian-bluetooth.dtb "$uart" status)" = okay
    test "$(fdtget mondrian-bluetooth.dtb "$uart/bluetooth" compatible)" = qcom,wcn6855-bt
    cp mondrian-bluetooth.dtb mondrian-wifi.dtb
fi
if [[ $K60_AUDIO_PROBE != 0 ]]; then
    dtc -@ -I dts -O dtb -o codec-probe.dtbo /repo/mondrian/audio/codec-probe.dtso
    dtc -@ -I dts -O dtb -o wcd938x-probe.dtbo /repo/mondrian/audio/wcd938x-probe.dtso
    fdtoverlay -i mondrian-wifi.dtb -o mondrian-audio.dtb codec-probe.dtbo wcd938x-probe.dtbo
    i2c=/soc@0/geniqup@8c0000/i2c@880000
    test "$(fdtget mondrian-audio.dtb "$i2c" status)" = okay
    test "$(fdtget mondrian-audio.dtb /audio-codec compatible)" = qcom,wcd9385-codec
    if [[ $K60_AUDIO_PROBE == capture || $K60_AUDIO_PROBE == speaker ]]; then
        dtc -@ -I dts -O dtb -o mic-capture.dtbo /repo/mondrian/audio/mic-capture.dtso
        fdtoverlay -i mondrian-audio.dtb -o mondrian-capture.dtb mic-capture.dtbo
        test "$(fdtget mondrian-capture.dtb /sound model)" = XIAOMI-MONDRIAN
        cp mondrian-capture.dtb mondrian-audio.dtb
        if [[ $K60_AUDIO_PROBE == speaker ]]; then
            dtc -@ -I dts -O dtb -o speaker-playback.dtbo /repo/mondrian/audio/speaker-playback.dtso
            fdtoverlay -i mondrian-audio.dtb -o mondrian-speaker.dtb speaker-playback.dtbo
            for address in 34 35; do
                test "$(fdtget mondrian-speaker.dtb "$i2c/speaker-amplifier@$address" compatible)" = awinic,aw88261
            done
            cp mondrian-speaker.dtb mondrian-audio.dtb
        fi
    else
        ! fdtget mondrian-audio.dtb /sound compatible >/dev/null 2>&1
    fi
    cp mondrian-audio.dtb mondrian-wifi.dtb
fi

cp "$goodix" original-goodix.c
cp "$arch/mondrian-merge.c" original-merge.c
cp "$arch/mondrian-mainline.dtb" original.dtb
cp "$obj/.config" original.config
restore() {
    cp "$stage/original-goodix.c" "$goodix"
    cp "$stage/original-merge.c" "$arch/mondrian-merge.c"
    cp "$stage/original.dtb" "$arch/mondrian-mainline.dtb"
    cp "$stage/original.config" "$obj/.config"
    if [[ $K60_AUDIO_PROBE == speaker && -f "$stage/original-aw88261.c" ]]; then
        cp "$stage/original-aw88261.c" "$src/sound/soc/codecs/aw88261.c"
        cp "$stage/original-aw88261.h" "$src/sound/soc/codecs/aw88261.h"
        cp "$stage/original-sc8280xp.c" "$src/sound/soc/qcom/sc8280xp.c"
    fi
}
trap restore EXIT
patch --batch --forward -d "$src" -p1 < "$display/goodix-report-probe.patch"
patch --batch --forward -d "$src" -p1 < "$display/goodix-coordinate-probe.patch"
grep -q 'mondrian.usb=1"' "$arch/mondrian-merge.c"
sed -i 's/mondrian.usb=1"/mondrian.usb=1 clk_ignore_unused pd_ignore_unused regulator_ignore_unused msm.separate_gpu_kms=1"/' "$arch/mondrian-merge.c"
cp "$adreno/kernel.config" "$obj/.config"
cp mondrian-wifi.dtb "$arch/mondrian-mainline.dtb"
touch "$arch/mondrian-dtb.S"
make -C "$src" O="$obj" ARCH=arm64 -j8 KBUILD_BUILD_USER=diting KBUILD_BUILD_HOST=ubuntu-diting \
    KBUILD_BUILD_TIMESTAMP=2026-10-11 KBUILD_BUILD_VERSION=46 LOCALVERSION= Image
cmp "$adreno/kernel.config" "$obj/.config"
python3 - "$obj/arch/arm64/boot/Image" <<'PY'
from pathlib import Path
import sys

if Path(sys.argv[1]).read_bytes().count(Path('mondrian-wifi.dtb').read_bytes()) != 1:
    raise SystemExit('Built image does not contain the Mondrian Wi-Fi DTB')
PY

mkdir modules-stage kernel-modules overlay
awk '$2 == "modules.tar.xz"' "$power/SHA256SUMS" | (cd "$power" && sha256sum -c -)
tar -xJf "$power/modules.tar.xz" -C kernel-modules
if [[ $K60_AUDIO_PROBE == speaker ]]; then
    cp "$src/sound/soc/codecs/aw88261.c" original-aw88261.c
    cp "$src/sound/soc/codecs/aw88261.h" original-aw88261.h
    cp "$src/sound/soc/qcom/sc8280xp.c" original-sc8280xp.c
    patch --batch --forward -d "$src" -p1 < /repo/mondrian/audio/speaker-kernel.patch
    patch --batch --forward -d "$src" -p1 < /repo/mondrian/audio/speaker-trigger.patch
    "$src/scripts/config" --file "$obj/.config" -m SND_SOC_AW88261
    make -C "$src" O="$obj" ARCH=arm64 olddefconfig
    grep -qx CONFIG_SND_SOC_AW88261=m "$obj/.config"
    grep -qx CONFIG_SND_SOC_AW88395_LIB=m "$obj/.config"
    headers=$obj/debian/linux-headers-$version/usr/src/linux-headers-$version
    amp_modules=(
        sound/soc/codecs/snd-soc-aw88261.ko
        sound/soc/codecs/snd-soc-aw88395-lib.ko
        sound/soc/qcom/snd-soc-sc8280xp.ko
    )
    make -C "$src" O="$obj" ARCH=arm64 -j8 KBUILD_BUILD_USER=diting KBUILD_BUILD_HOST=ubuntu-diting \
        KBUILD_BUILD_TIMESTAMP=2026-10-11 KBUILD_BUILD_VERSION=46 LOCALVERSION= \
        KBUILD_MODPOST_WARN=1 "${amp_modules[@]}"
    {
        awk '{print $2}' "$headers/Module.symvers"
        for file in "${amp_modules[@]}"; do
            nm --defined-only "$obj/$file" | awk '$3 ~ /^__ksymtab_/ {sub(/^__ksymtab_/, "", $3); print $3}'
        done
    } | sort -u > available-symbols
    for file in "${amp_modules[@]}"; do nm -u "$obj/$file"; done | awk 'NF {print $NF}' | sort -u > needed-symbols
    comm -23 needed-symbols available-symbols > missing-symbols
    if [[ -s missing-symbols ]]; then
        cat missing-symbols >&2
        exit 1
    fi
    for file in "${amp_modules[@]}"; do
        test "$(modinfo -F vermagic "$obj/$file" | cut -d' ' -f1)" = "$version"
        destination="$stage/kernel-modules/lib/modules/$version/kernel/$file"
        install -d "$(dirname "$destination")"
        strip --strip-debug -o "$destination" "$obj/$file"
    done
    depmod -b "$stage/kernel-modules" "$version"
fi
module_dir=$stage/modules-stage/lib/modules/$version
install -d "$module_dir"
cp -a "$persistent/profile/modules/." "$module_dir/"
modules=(phy_qcom_qmp_pcie pwrseq_qcom_wcn pci_pwrctrl_pwrseq ath11k_pci qrtr_mhi)
if [[ $K60_BLUETOOTH_PROBE == 1 ]]; then modules+=(hci_uart bluetooth ecdh_generic uhid hidp); fi
if [[ $K60_AUDIO_PROBE != 0 ]]; then
    modules+=(qcom_pd_mapper apr snd_q6apm q6apm_dai q6apm_lpass_dais q6prm_clocks fastrpc)
    modules+=(pinctrl_sm8450_lpass_lpi soundwire_qcom snd_soc_lpass_rx_macro snd_soc_lpass_tx_macro snd_soc_lpass_va_macro snd_soc_wcd938x snd_soc_wcd938x_sdw)
fi
if [[ $K60_AUDIO_PROBE == capture || $K60_AUDIO_PROBE == speaker ]]; then modules+=(snd_soc_sc8280xp); fi
if [[ $K60_AUDIO_PROBE == speaker ]]; then modules+=(snd_soc_aw88261); fi
for module in "${modules[@]}"; do
    modprobe -d "$stage/kernel-modules" -S "$version" --show-depends "$module"
done > wifi-dependencies.txt
awk '$1 == "insmod" {print $2}' wifi-dependencies.txt | sort -u | while read -r file; do
    relative=${file#"$stage/kernel-modules/lib/modules/$version/"}
    test "$relative" != "$file"
    if grep -Fxq "$relative" "$module_dir/modules.builtin" || test -f "$module_dir/$relative"; then
        continue
    fi
    install -D -m 0644 "$file" "$module_dir/$relative"
done
find "$module_dir" -name '*.ko' -type f -printf '%P\n' | sort > "$module_dir/modules.order"
depmod -b "$stage/modules-stage" "$version"
for module in "${modules[@]}" qcom_q6v5_pas; do
    modprobe -d "$stage/modules-stage" -S "$version" --show-depends "$module"
done > probe-dependencies.txt
mv "$module_dir" overlay/k60-wifi-modules

cp "$persistent/trial-mount-root" overlay/k60-mount-root
cat >> overlay/k60-mount-root <<'SH'

# The Adreno trial profile has already bound this tmpfs directory to /lib/modules.
busybox cp -a /k60-wifi-modules/. /newroot/run/k60-adreno-profile/modules/
mkdir -p /newroot/run/modprobe.d
printf '%s\n' 'blacklist ath11k_pci' > /newroot/run/modprobe.d/k60-pcie-probe.conf
SH
chmod 0755 overlay/k60-mount-root
busybox sh -n overlay/k60-mount-root
unpack_bootimg --boot_img "$persistent/boot-mondrian-adreno-persistent-test.img" --out adreno-trial >/dev/null
base_ramdisk=adreno-trial/ramdisk
image=/out/boot-mondrian-wifi-pcie-test.img
if [[ $K60_BLUETOOTH_PROBE == 1 ]]; then
    bt=/repo/out/mondrian/bluetooth/stock-fw
    wifi=/repo/out/mondrian/wifi/persistent
    (cd "$bt" && sha256sum -c SHA256SUMS)
    (cd "$wifi" && sha256sum -c SHA256SUMS)
    unpack_bootimg --boot_img "$wifi/boot-mondrian-wifi-test.img" --out wifi-trial >/dev/null
    prefix=$(stat -c %s "$base_ramdisk")
    cmp -n "$prefix" "$base_ramdisk" wifi-trial/ramdisk
    tail -c "+$((prefix + 1))" wifi-trial/ramdisk | lz4 -dc > wifi-profile.cpio
    cpio -i --quiet --to-stdout k60-mount-root < wifi-profile.cpio > overlay/k60-mount-root
    grep -q 'k60-wifi-associate.service' overlay/k60-mount-root
    mkdir overlay/k60-bluetooth-fw
    cp -p "$bt"/hpbtfw21.tlv "$bt"/hpnv21.* "$bt"/hpnv21g.* overlay/k60-bluetooth-fw/
    cat >> overlay/k60-mount-root <<'SH'

mkdir -p /newroot/run/k60-wifi-fw/qca/mondrian
busybox cp -a /k60-bluetooth-fw/. /newroot/run/k60-wifi-fw/qca/mondrian/
printf '%s\n' 'blacklist hci_uart' > /newroot/run/modprobe.d/k60-bluetooth-probe.conf
SH
    base_ramdisk=wifi-trial/ramdisk
    image=/out/boot-mondrian-bluetooth-test.img
fi
if [[ $K60_AUDIO_PROBE == 1 ]]; then image=/out/boot-mondrian-audio-codec-test.img; fi
if [[ $K60_AUDIO_PROBE == capture || $K60_AUDIO_PROBE == speaker ]]; then
    image=/out/boot-mondrian-mic-capture-test.img
    topology=/repo/out/mondrian/audio/topology/XIAOMI-MONDRIAN-tplg.bin
    if [[ $K60_AUDIO_PROBE == speaker ]]; then
        image=/out/boot-mondrian-speaker-test.img
        topology=/repo/out/mondrian/audio/topology/XIAOMI-MONDRIAN-speaker-tplg.bin
        stock=/repo/out/mondrian/audio/speaker-fw
        (cd "$stock" && sha256sum -c SHA256SUMS)
        install -D -m 0644 "$stock/aw882xx_acf.bin" overlay/k60-audio/aw882xx_acf.bin
    fi
    install -D -m 0644 "$topology" \
        overlay/k60-audio/qcom/sm8450/XIAOMI-MONDRIAN-tplg.bin
    cat >> overlay/k60-mount-root <<'SH'

# This firmware path is also used by the Wi-Fi profile.
mkdir -p /newroot/run/k60-wifi-fw
busybox cp -a /k60-audio/. /newroot/run/k60-wifi-fw/
printf '%s' /run/k60-wifi-fw > /sys/module/firmware_class/parameters/path
SH
fi
busybox sh -n overlay/k60-mount-root
(cd overlay && find . -mindepth 1 -print0 | sort -z |
    cpio -o -H newc --null --reproducible --owner 0:0 --quiet | lz4 -l -9 -c) > wifi.cpio.lz4
cat "$base_ramdisk" wifi.cpio.lz4 > ramdisk
mkbootimg --header_version 4 --kernel "$obj/arch/arm64/boot/Image" --ramdisk ramdisk --output "$image"
test "$(stat -c %s "$image")" -lt 201326592
unpack_bootimg --boot_img "$image" --out verified > /out/verification.txt
cmp verified/kernel "$obj/arch/arm64/boot/Image"
cmp verified/ramdisk ramdisk
cp mondrian-wifi.dtb probe-dependencies.txt /out/
cd /out
sha256sum "${image##*/}" mondrian-wifi.dtb probe-dependencies.txt > SHA256SUMS
BUILD
(cd "$out" && shasum -a 256 -c SHA256SUMS)
