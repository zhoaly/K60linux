#!/bin/sh
set -eu

# No GTK/Qt IM env vars: apps must use wayland text-input-v3 so the relay
# sees focus. fcitx5 (waylandim) is the primary input method; squeekboard
# connects second and stays a state-only observer via the phoc IM-observer
# patch, which is what makes the OSK show while fcitx5 converts.
pkill -x fcitx5 || true
/usr/bin/fcitx5 -d
/usr/bin/squeekboard &
exec /usr/libexec/phosh --locked