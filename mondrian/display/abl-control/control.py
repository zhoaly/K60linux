#!/usr/bin/env python3
"""Power-key and suspend handling for the verified K60 ABL display path."""

import argparse
from contextlib import contextmanager
import fcntl
import os
from pathlib import Path
import re
import struct
import subprocess
import time


RUN = Path("/run/k60-abl-display")
PROBE = Path("/usr/local/libexec/k60-abl-display/abl-display")
PANEL_POWER = Path("/sys/bus/platform/devices/b8000000.framebuffer/k60_abl_power")
DESKTOP_REFRESH = RUN / "desktop-refresh"
EVENT = struct.Struct("@llHHi")
EVIOCGRAB = 0x40044590
EV_KEY = 1
KEY_POWER = 116
SCREENSAVER = "org.gnome.ScreenSaver"
POWER_REPLY = re.compile(r"^ABL_DCS_REPLY req=0a type=21 length=1 data=(98|9c)$", re.M)


def probe(action):
    for attempt in range(4):
        result = subprocess.run(
            [PROBE, action, "--m11a-confirmed"],
            capture_output=True, text=True, timeout=2, check=False,
        )
        if result.returncode == 0:
            return result.stdout
        if attempt < 3:
            time.sleep(0.15)
    raise RuntimeError(f"{action}: {(result.stderr or result.stdout).strip()}")


def screen_on():
    if PANEL_POWER.exists():
        return PANEL_POWER.read_text().strip() == "on"
    response = probe("read-power")
    match = POWER_REPLY.search(response)
    if not match:
        raise RuntimeError(f"Unexpected M11A power-mode reply: {response.strip()}")
    return match[1] == "9c"


def set_refresh(fast):
    probe("refresh-fast" if fast else "refresh-normal")


def set_screen(on, *, restore_refresh=True):
    fast = DESKTOP_REFRESH.exists() and not PANEL_POWER.exists()
    if fast:
        set_refresh(False)
    current = screen_on()
    if on is None:
        on = not current
    if on != current:
        if PANEL_POWER.exists():
            PANEL_POWER.write_text("on\n" if on else "off\n")
        else:
            probe("display-on" if on else "display-off")
        time.sleep(0.12)
        if screen_on() != on:
            raise RuntimeError("Panel power mode did not change")
    if on and fast and restore_refresh:
        set_refresh(True)
    return on


@contextmanager
def serialized():
    with (RUN / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def session_refresh(active):
    if PANEL_POWER.exists() or not (RUN / "ready").exists():
        return
    with serialized():
        if active and not DESKTOP_REFRESH.exists():
            DESKTOP_REFRESH.touch()
            if not (RUN / "suspending").exists() and screen_on():
                set_refresh(True)
                print("desktop autorefresh interval=1", flush=True)
        elif not active and DESKTOP_REFRESH.exists():
            set_screen(True, restore_refresh=False)
            DESKTOP_REFRESH.unlink()
            print("desktop autorefresh interval=60", flush=True)


def screensaver(address, method, *args):
    result = subprocess.run(
        [
            "runuser", "-u", "k60", "--", "busctl", f"--address={address}",
            "--timeout=2", "call", SCREENSAVER, "/org/gnome/ScreenSaver",
            SCREENSAVER, method, *args,
        ],
        capture_output=True, text=True, timeout=3, check=False,
    )
    if result.returncode:
        raise RuntimeError(f"Phosh {method}: {result.stderr.strip()}")
    return result.stdout.strip()


def screensaver_active(address):
    state = screensaver(address, "GetActive")
    if state not in ("b true", "b false"):
        raise RuntimeError(f"Unexpected Phosh screen state: {state}")
    return state == "b true"


def desktop_address():
    end = time.monotonic() + 15
    while time.monotonic() < end:
        pids = subprocess.run(
            ["pgrep", "-u", "k60", "-x", "phosh"], capture_output=True, text=True,
            check=False,
        ).stdout.split()
        if len(pids) == 1 and (RUN / "ready").exists():
            try:
                env = Path(f"/proc/{pids[0]}/environ").read_bytes().split(b"\0")
                for value in env:
                    if value.startswith(b"DBUS_SESSION_BUS_ADDRESS="):
                        address = os.fsdecode(value.split(b"=", 1)[1])
                        screensaver_active(address)
                        return address
            except (OSError, RuntimeError, subprocess.TimeoutExpired):
                pass
        time.sleep(0.2)
    raise RuntimeError("Phosh screensaver did not become ready")


def desktop_power_key(address):
    on = set_screen(True if screensaver_active(address) else None)
    if on:
        screensaver(address, "SetActive", "b", "false")
    else:
        try:
            screensaver(address, "Lock")
        except (RuntimeError, subprocess.TimeoutExpired):
            set_screen(True)
            raise
    return on


def power_device():
    devices = [
        Path("/dev/input") / entry.name
        for entry in Path("/sys/class/input").glob("event*")
        if (entry / "device/name").read_text().strip() == "pmic_pwrkey"
    ]
    if len(devices) != 1:
        raise RuntimeError("Expected one PMIC power-key input device")
    return devices[0]


def listen(address=None):
    dev = power_device()
    with dev.open("rb", buffering=0) as source:
        if address:
            # While Phosh is active, one handler coordinates both output states.
            fcntl.ioctl(source, EVIOCGRAB, 1)
            session_refresh(True)
            print(f"desktop power-key ready input={dev.name}", flush=True)
        else:
            with serialized():
                on = screen_on()
                (RUN / "ready").touch()
            print(f"ready input={dev.name} screen={'on' if on else 'off'}", flush=True)
        pressed_at = None
        while data := os.read(source.fileno(), EVENT.size * 16):
            for sec, usec, kind, code, value in EVENT.iter_unpack(data):
                if kind != EV_KEY or code != KEY_POWER:
                    continue
                timestamp = sec + usec / 1_000_000
                if value == 1:
                    pressed_at = timestamp
                if value != 0 or pressed_at is None:
                    continue
                duration = timestamp - pressed_at
                pressed_at = None
                if not 0 <= duration <= 1:
                    continue
                try:
                    with serialized():
                        deadline = RUN / "resume-ignore-until"
                        if (RUN / "suspending").exists() or (
                            deadline.exists() and time.monotonic() < float(deadline.read_text())
                        ):
                            continue
                        on = desktop_power_key(address) if address else set_screen(None)
                    owner = "desktop" if address else "console"
                    print(f"power-key owner={owner} screen={'on' if on else 'off'}", flush=True)
                except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
                    print(f"power-key failed: {error}", flush=True)
        raise RuntimeError("Power-key input closed")


def lifecycle(action):
    if not (RUN / "ready").exists():
        return
    with serialized():
        pending = RUN / "suspending"
        if action == "pre":
            pending.touch()
            set_screen(False)
            print("suspend screen=off", flush=True)
        elif action == "post":
            try:
                set_screen(True)
                print("resume screen=on", flush=True)
            finally:
                (RUN / "resume-ignore-until").write_text(str(time.monotonic() + 1))
                pending.unlink(missing_ok=True)
        else:
            set_screen(True, restore_refresh=False)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("listen", "desktop-listen", "pre", "post", "stop", "terminal"))
    action = parser.parse_args().action
    if action == "listen":
        listen()
    elif action == "desktop-listen":
        listen(desktop_address())
    elif action == "terminal":
        session_refresh(False)
    else:
        lifecycle(action)
