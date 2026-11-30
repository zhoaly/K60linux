#!/usr/bin/env python3
"""Read-only, timestamped snapshots of power, thermal and ADSP state."""
import argparse
import json
import time
from pathlib import Path


def read(path):
    try:
        return Path(path).read_text().strip()
    except OSError as exc:
        return {"error": str(exc)}


def snapshot():
    supplies = {}
    for supply in Path('/sys/class/power_supply').glob('*'):
        fields = {}
        for field in ('type', 'status', 'health', 'present', 'online', 'capacity',
                      'temp', 'voltage_now', 'current_now', 'charge_counter',
                      'charge_full', 'charge_full_design', 'model_name',
                      'constant_charge_current', 'constant_charge_current_max',
                      'charge_control_limit', 'charge_control_limit_max',
                      'input_current_limit', 'usb_type'):
            if (supply / field).exists():
                fields[field] = read(supply / field)
        supplies[supply.name] = fields
    thermal = {zone.name: {'type': read(zone / 'type'), 'temp': read(zone / 'temp')}
               for zone in Path('/sys/class/thermal').glob('thermal_zone*')}
    cooling = {dev.name: {'type': read(dev / 'type'), 'state': read(dev / 'cur_state')}
               for dev in Path('/sys/class/thermal').glob('cooling_device*')}
    frequency = {policy.name: {field: read(policy / field) for field in
                              ('scaling_cur_freq', 'scaling_min_freq',
                               'scaling_max_freq', 'scaling_governor')}
                 for policy in Path('/sys/devices/system/cpu/cpufreq').glob('policy*')}
    remoteproc = {dev.name: {'name': read(dev / 'name'), 'state': read(dev / 'state')}
                  for dev in Path('/sys/class/remoteproc').glob('remoteproc*')}
    return {'unix_time': time.time(), 'boot_id': read('/proc/sys/kernel/random/boot_id'),
            'uptime': read('/proc/uptime'), 'power_supply': supplies,
            'thermal': thermal, 'cooling': cooling, 'frequency': frequency,
            'remoteproc': remoteproc}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--duration', type=float, default=120)
    parser.add_argument('--interval', type=float, default=5)
    args = parser.parse_args()
    if args.duration < 0 or args.interval <= 0:
        parser.error('duration must be nonnegative and interval must be positive')
    deadline = time.monotonic() + args.duration
    while True:
        print(json.dumps(snapshot(), sort_keys=True), flush=True)
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            break
        time.sleep(min(args.interval, remaining))
