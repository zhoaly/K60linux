FROM scratch
ADD ubuntu-base-26.04.1-base-arm64.tar.gz /

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        dbus iproute2 libkmod2 systemd-sysv \
    && rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*.deb

COPY mondrian-serial.service mondrian-usb-network.service mondrian-return.service mondrian-return.timer /etc/systemd/system/
RUN systemctl --root=/ enable mondrian-serial.service mondrian-usb-network.service mondrian-return.timer \
    && mkdir -p /etc/systemd/system-generators \
    && ln -sf /dev/null /etc/systemd/system-generators/systemd-gpt-auto-generator \
    && ln -sf /dev/null /etc/systemd/system/serial-getty@ttyGS0.service \
    && printf 'k60-ubuntu-ram\n' > /etc/hostname \
    && truncate -s 0 /etc/machine-id
