#!/usr/bin/env python3
"""Temporarily route K60's physical power key to the Phosh test session."""

import fcntl
import os
from pathlib import Path
import struct
import subprocess
import sys
import time


EVENT = struct.Struct("@llHHi")
EVIOCGRAB = 0x40044590
EV_KEY = 1
KEY_POWER = 116
PANEL_POWER = Path("/sys/bus/platform/devices/b8000000.framebuffer/k60_abl_power")
RUN = Path("/run/k60-abl-display")
SCREEN_SAVER = "org.gnome.ScreenSaver"


def screensaver(address, method, *args):
    return subprocess.check_output(
        [
            "runuser", "-u", "k60", "--",
            "busctl", f"--address={address}", "--timeout=2", "call",
            SCREEN_SAVER, "/org/gnome/ScreenSaver", SCREEN_SAVER, method, *args,
        ],
        text=True,
    ).strip()


def main():
    address = sys.argv[1]
    if not PANEL_POWER.exists():
        raise RuntimeError("The temporary 90 Hz driver is required")
    if screensaver(address, "GetActive") not in ("b true", "b false"):
        raise RuntimeError("Phosh screensaver is unavailable")

    (device,) = [
        Path("/dev/input") / entry.name
        for entry in Path("/sys/class/input").glob("event*")
        if (entry / "device/name").read_text().strip() == "pmic_pwrkey"
    ]
    with device.open("rb", buffering=0) as key:
        # Keep Phosh and the console listener from both handling this test key.
        fcntl.ioctl(key, EVIOCGRAB, 1)
        print(f"ready input={device.name}", flush=True)
        pressed = None
        while data := os.read(key.fileno(), EVENT.size * 16):
            for seconds, micros, kind, code, value in EVENT.iter_unpack(data):
                if (kind, code) != (EV_KEY, KEY_POWER):
                    continue
                timestamp = seconds + micros / 1_000_000
                if value == 1:
                    pressed = timestamp
                    continue
                if value != 0 or pressed is None:
                    continue
                held = timestamp - pressed
                pressed = None
                if not 0 <= held <= 1:
                    continue

                with (RUN / "lock").open("a") as lock:
                    fcntl.flock(lock, fcntl.LOCK_EX)
                    ignore = RUN / "resume-ignore-until"
                    if (RUN / "suspending").exists() or (
                        ignore.exists() and time.monotonic() < float(ignore.read_text())
                    ):
                        continue
                    if screensaver(address, "GetActive") == "b true":
                        PANEL_POWER.write_text("on\n")
                        screensaver(address, "SetActive", "b", "false")
                        print("power-key wake lock screen", flush=True)
                    else:
                        screensaver(address, "Lock")
                        PANEL_POWER.write_text("off\n")
                        print("power-key lock and blank", flush=True)


if __name__ == "__main__":
    main()
