#!/usr/bin/env python3
"""Set the phoc output transform/scale via Mutter DisplayConfig (persistent).

Usage: set-transform.py <0|1|2|3> [scale]   (normal, 90, 180, 270; scale e.g. 3)
Run as the phosh user (k60); talks to phosh's private session bus.
"""
import os
import subprocess
import sys

import gi
from gi.repository import Gio, GLib

transform = int(sys.argv[1]) if len(sys.argv) > 1 else 0
scale = float(sys.argv[2]) if len(sys.argv) > 2 else 3.0

phosh_pid = subprocess.check_output(["pidof", "phosh"]).decode().split()[0]
with open(f"/proc/{phosh_pid}/environ", "rb") as f:
    env = dict(kv.split(b"=", 1) for kv in f.read().split(b"\0") if b"=" in kv)
os.environ["DBUS_SESSION_BUS_ADDRESS"] = env[b"DBUS_SESSION_BUS_ADDRESS"].decode()

conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
proxy = Gio.DBusProxy.new_sync(
    conn, Gio.DBusProxyFlags.NONE, None,
    "org.gnome.Mutter.DisplayConfig",
    "/org/gnome/Mutter/DisplayConfig",
    "org.gnome.Mutter.DisplayConfig", None)

state = proxy.call_sync("GetCurrentState", None,
                        Gio.DBusCallFlags.NONE, -1, None)
serial = state.get_child_value(0).get_uint32()
monitor = state.get_child_value(1).get_child_value(0)
name = monitor.get_child_value(0).get_child_value(0).get_string()
modes = monitor.get_child_value(1)
mode_id = None
for i in range(modes.n_children()):
    m = modes.get_child_value(i)
    props = m.get_child_value(6)
    for j in range(props.n_children()):
        k, v = props.get_child_value(j).get_child_value(0).get_string(), \
               props.get_child_value(j).get_child_value(1).get_variant()
        if k == "is-current" and v.get_boolean():
            mode_id = m.get_child_value(0).get_string()
if mode_id is None:
    mode_id = modes.get_child_value(0).get_child_value(0).get_string()
print(f"serial={serial} output={name} mode={mode_id} -> transform={transform}")

lm = (0, 0, scale, transform, True, [(name, mode_id, {})])
# phosh only applies method 2 (persistent); method 1 validates and no-ops
args = GLib.Variant("(uua(iiduba(ssa{sv}))a{sv})", (serial, 2, [lm], {}))
reply = proxy.call_sync("ApplyMonitorsConfig", args,
                        Gio.DBusCallFlags.NONE, -1, None)
print("applied:", reply.unpack())