#!/usr/bin/env python3
"""Generate DCS command arrays from the stock Mondrian M11A 60 Hz timing."""
import argparse
import re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("dts", type=Path)
parser.add_argument("header", type=Path)
args = parser.parse_args()
source = args.dts.read_text()
panel = re.search(r"(?ms)^([ \t]*)qcom,mdss_dsi_m11a_42_02_0a_dsc_cmd \{\n(.*?)^\1\};", source)
if not panel:
    raise SystemExit("Missing stock M11A panel")
mode = re.search(r"(?ms)^([ \t]*)timing@0 \{\n(.*?)^\1\};", panel[2])
if not mode:
    raise SystemExit("Missing stock M11A timing@0")
for name, expected in {"framerate": 60, "width": 1440, "height": 3200}.items():
    prop = re.search(rf"qcom,mdss-dsi-panel-{name} = <(0x[0-9a-f]+)>;", mode[2])
    if not prop or int(prop[1], 16) != expected:
        raise SystemExit(f"Unexpected panel {name}")

lines = ["/* Generated from the stock M11A at 60 Hz. */"]
for name in ("on", "off"):
    prop = re.search(rf"qcom,mdss-dsi-{name}-command = \[([0-9a-f\s]+)\];", mode[2])
    if not prop or f'qcom,mdss-dsi-{name}-command-state = "dsi_lp_mode";' not in mode[2]:
        raise SystemExit(f"Missing low-power {name} command sequence")
    raw = bytes.fromhex(prop[1])
    lines.append(f"static const struct m11a_command m11a_{name}[] = {{")
    while raw:
        packet, end, channel, flags, delay, high, low = raw[:7]
        length = high * 256 + low
        data, raw = raw[7:7 + length], raw[7 + length:]
        if (packet not in (0x05, 0x15, 0x39) or end not in (0, 1) or channel
                or flags not in (0, 0x40) or not 1 <= len(data) == length <= 64
                or (packet in (0x05, 0x15) and length > 2)):
            raise SystemExit(f"Unsupported stock {name} command")
        payload = ", ".join(f"0x{byte:02x}" for byte in data)
        lines.append(f"\t{{ 0x{packet:02x}, {delay}, {length}, {{ {payload} }} }},")
    lines.append("};")
args.header.write_text("\n".join(lines) + "\n")
