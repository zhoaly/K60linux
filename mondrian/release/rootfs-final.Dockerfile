FROM k60-public-rootfs:preparation
ENV DEBIAN_FRONTEND=noninteractive
COPY mondrian /opt/k60-source/mondrian
COPY XIAOMI-MONDRIAN-tplg.bin /usr/lib/firmware/qcom/sm8450/XIAOMI-MONDRIAN-tplg.bin
ADD k60-kernel-modules.tar /usr/lib/modules/
RUN apt-get update && apt-get install -y --no-install-recommends build-essential meson ninja-build pkg-config gettext curl libglib2.0-dev libgnome-desktop-3-dev libgmobile-dev libinput-dev libudev-dev libdrm-dev libpixman-1-dev libwayland-dev wayland-protocols libxkbcommon-dev libgles-dev libwlroots-0.19-dev gsettings-desktop-schemas-dev && apt-get clean && rm -rf /var/lib/apt/lists/*
RUN mkdir -p /tmp/phoc-build && cd /tmp/phoc-build && curl -fsSL http://archive.ubuntu.com/ubuntu/pool/universe/p/phoc/phoc_0.54.0.orig.tar.xz -o phoc.tar.xz && tar xf phoc.tar.xz && cd phoc-0.54.0 && patch -p1 < /opt/k60-source/mondrian/display/desktop/touch-rotation/phoc-touch-rotation.patch && patch -p1 < /opt/k60-source/mondrian/release/phoc-im-observer.patch && meson setup build -Dembed-wlroots=disabled -Dxwayland=disabled -Dtests=false -Dgtk_doc=false -Dman=false --prefix=/usr && ninja -C build src/phoc && install -m 0755 build/src/phoc /usr/bin/phoc && cd / && rm -rf /tmp/phoc-build
RUN /opt/k60-source/mondrian/release/configure-rootfs.sh && depmod -a 7.2.10-diting && truncate -s 0 /etc/machine-id && rm -f /var/lib/dbus/machine-id /etc/ssh/ssh_host_*
