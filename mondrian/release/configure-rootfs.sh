#!/bin/sh
# Called inside a clean arm64 Ubuntu rootfs build, not on the running phone.
set -eu
src=/opt/k60-source/mondrian
usermod -aG sudo k60
install -Dm644 "$src/release/k60-runtime-init.service" /etc/systemd/system/k60-runtime-init.service
install -Dm644 "$src/release/k60-power-modules.conf" /etc/modules-load.d/k60-power.conf
install -Dm755 "$src/bluetooth/start-radio.sh" /usr/local/libexec/k60-bluetooth/start-radio.sh
install -Dm644 "$src/release/k60-bluetooth-radio.service" /etc/systemd/system/k60-bluetooth-radio.service
install -Dm644 "$src/bluetooth/radio.conf" /etc/systemd/system/bluetooth.service.d/50-k60-radio.conf
install -Dm644 "$src/cellular/units/k60-cellular-firmware.service" /etc/systemd/system/k60-cellular-firmware.service
install -Dm644 "$src/release/k60-cellular-modules.service" /etc/systemd/system/k60-cellular-modules.service
install -Dm644 "$src/cellular/units/k60-modem-start.service" /etc/systemd/system/k60-modem-start.service
install -Dm644 "$src/cellular/units/rmtfs-override.conf" /etc/systemd/system/rmtfs.service.d/50-k60.conf
install -Dm644 "$src/cellular/units/tqftpserv-override.conf" /etc/systemd/system/tqftpserv.service.d/50-k60.conf
install -Dm755 "$src/audio/enable-mic-capture.sh" /usr/local/libexec/k60-audio/enable-mic-capture.sh
install -Dm755 "$src/audio/configure-playback.sh" /usr/local/libexec/k60-audio/configure-playback.sh
install -Dm644 "$src/audio/k60-audio.service" /etc/systemd/system/k60-audio.service
printf "\n[Install]\nWantedBy=multi-user.target\n" >> /etc/systemd/system/k60-audio.service
install -Dm644 "$src/audio/desktop/XIAOMI-MONDRIAN.conf" /usr/share/alsa/ucm2/XIAOMI-MONDRIAN/XIAOMI-MONDRIAN.conf
install -Dm644 "$src/audio/desktop/XIAOMI-MONDRIAN-HiFi.conf" /usr/share/alsa/ucm2/XIAOMI-MONDRIAN/XIAOMI-MONDRIAN-HiFi.conf
install -Dm644 "$src/audio/desktop/90-k60-mondrian-mixer.conf" /usr/share/wireplumber/wireplumber.conf.d/90-k60-mondrian-mixer.conf
install -Dm644 "$src/ubuntu-ram/mondrian-usb-network.service" /etc/systemd/system/mondrian-usb-network.service
mkdir -p /etc/NetworkManager/conf.d
printf '[keyfile]\nunmanaged-devices=interface-name:usb0\n' > /etc/NetworkManager/conf.d/99-k60-usb.conf
printf 'LABEL=ubuntu_root / ext4 defaults 0 1\n' > /etc/fstab
printf 'k60-ubuntu\n' > /etc/hostname
systemctl --root=/ disable qrtr-ns.service || true
systemctl --root=/ enable k60-runtime-init.service k60-bluetooth-radio.service k60-cellular-firmware.service k60-cellular-modules.service k60-modem-start.service rmtfs.service tqftpserv.service k60-audio.service mondrian-usb-network.service
