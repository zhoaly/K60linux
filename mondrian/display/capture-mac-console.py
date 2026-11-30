#!/usr/bin/env python3
"""Read a Mondrian probe over the Mac USB CDC ACM console."""
import argparse
import base64
import glob
import os
import select
import termios
import time
import tty

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("command", help="Command for the probe shell")
parser.add_argument("--timeout", type=int, default=75)
args = parser.parse_args()
deadline = time.monotonic() + args.timeout
while time.monotonic() < deadline:
    ports = glob.glob("/dev/cu.usbmodem*")
    if len(ports) > 1:
        raise SystemExit("More than one USB modem serial port")
    if not ports:
        time.sleep(0.25)
        continue

    try:
        fd = os.open(ports[0], os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    except FileNotFoundError:
        continue
    try:
        tty.setraw(fd)
        settings = termios.tcgetattr(fd)
        settings[2] |= termios.CLOCAL
        settings[4] = settings[5] = termios.B115200
        termios.tcsetattr(fd, termios.TCSANOW, settings)
        # Send short input lines so the initramfs tty can accept a multiline command.
        encoded = base64.b64encode(args.command.encode()).decode()
        lines = ["", "k60_cmd="]
        for offset in range(0, len(encoded), 160):
            lines.append('k60_cmd="$k60_cmd"' + encoded[offset:offset + 160])
        # Split the markers so a shell's echo of the command never matches.
        lines.append(
            "printf '\\nK60_%s\\n' BEGIN; "
            'eval "$(printf %s "$k60_cmd" | '
            '{ if command -v base64 >/dev/null; then base64 -d; else /bin/busybox base64 -d; fi; })"; '
            "printf '\\nK60_%s\\n' END"
        )
        for line in lines:
            payload = (line + "\r").encode()
            if os.write(fd, payload) != len(payload):
                raise SystemExit("Short write to probe console")
            time.sleep(0.1)
        data = b""
        while time.monotonic() < deadline:
            if not select.select([fd], [], [], 1)[0]:
                continue
            chunk = os.read(fd, 65536)
            if not chunk:
                break
            data += chunk.replace(b"\r", b"")
            if b"\nK60_BEGIN\n" in data and b"\nK60_END\n" in data:
                print(data.split(b"\nK60_BEGIN\n", 1)[1].split(b"\nK60_END\n", 1)[0].decode(errors="replace"))
                raise SystemExit(0)
    finally:
        os.close(fd)
raise SystemExit("Probe console response timed out")
