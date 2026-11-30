#!/bin/sh
# Rebuild phoc 0.54.0 with the touch-rotation fallback patch and install it.
# Run as root on the phone. See README.md for the root cause.
set -eu
cd -- "$(dirname -- "$0")"
srcdir=$PWD

test "$(id -u)" -eq 0
test "$(dpkg-query -W -f '${Version}' phoc 2>/dev/null)" = "0.54.0-1"

work=/tmp/phoc-touch-rotation-build
mkdir -p "$work"
cd "$work"

if [ ! -d phoc-0.54.0 ]; then
    curl -sfL http://archive.ubuntu.com/ubuntu/pool/universe/p/phoc/phoc_0.54.0.orig.tar.xz -o phoc.tar
    tar xf phoc.tar
fi
cd phoc-0.54.0
patch -p1 --forward < "$srcdir/phoc-touch-rotation.patch" || test $? -eq 1
patch -p1 --forward < "$srcdir/../fcitx5-config/phoc-im-observer.patch" || test $? -eq 1

export DEBIAN_FRONTEND=noninteractive
apt-get install -y -qq build-essential meson ninja-build pkg-config gettext \
    libglib2.0-dev libgnome-desktop-3-dev libgmobile-dev libinput-dev libudev-dev \
    libdrm-dev libpixman-1-dev libwayland-dev wayland-protocols libxkbcommon-dev \
    libgles-dev libwlroots-0.19-dev gsettings-desktop-schemas-dev

meson setup build -Dembed-wlroots=disabled -Dxwayland=disabled -Dtests=false \
    -Dgtk_doc=false -Dman=false --prefix=/usr
ninja -C build src/phoc

if [ ! -e /usr/bin/phoc.pre-touch-rotation ]; then
    cp -a /usr/bin/phoc /usr/bin/phoc.pre-touch-rotation
fi
install -m 0755 build/src/phoc /usr/bin/phoc
systemctl restart k60-phosh.service