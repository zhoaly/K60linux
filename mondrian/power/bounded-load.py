#!/usr/bin/env python3
"""Brief CPU frequency/temperature observation with bounded load and guardrails."""
import hashlib
import json
import multiprocessing
import os
import runpy
import time
from pathlib import Path

snapshot = runpy.run_path(str(Path(__file__).with_name('sample-power.py')))['snapshot']


def worker(cpu):
    os.nice(10)
    os.sched_setaffinity(0, {cpu})
    data = bytes(1024 * 1024)
    while True:
        hashlib.sha256(data).digest()


def check(row, boot_id):
    if row['boot_id'] != boot_id:
        raise RuntimeError('Boot ID changed')
    temps = [zone['temp'] for zone in row['thermal'].values()]
    if not temps or any(not isinstance(value, str) for value in temps):
        raise RuntimeError('Thermal telemetry unavailable')
    if max(map(int, temps)) >= 70000:
        raise RuntimeError('SoC guard temperature reached (70 C)')
    battery = row['power_supply'].get('qcom-battmgr-bat', {})
    temp = battery.get('temp')
    if not isinstance(temp, str) or not 0 < int(temp) < 420:
        raise RuntimeError('Battery telemetry missing or guard temperature reached (42 C)')
    if not any(dev['name'] == 'adsp' and dev['state'] == 'running'
               for dev in row['remoteproc'].values()):
        raise RuntimeError('ADSP not running')


if __name__ == '__main__':
    initial = snapshot()
    boot_id = initial['boot_id']
    check(initial, boot_id)
    cpus = sorted(os.sched_getaffinity(0))
    # Exercise each policy and one extra middle core, where available.
    selected = [cpu for cpu in (0, 4, 6, 7) if cpu in cpus]
    if not selected:
        raise RuntimeError('No expected CPUs available')
    workers = []
    try:
        for phase, duration in [('baseline', 10), ('load', 60), ('recovery', 20)]:
            if phase == 'load':
                for cpu in selected:
                    process = multiprocessing.Process(target=worker, args=(cpu,))
                    process.start()
                    workers.append(process)
            elif phase == 'recovery':
                for process in workers:
                    process.terminate()
                for process in workers:
                    process.join(timeout=3)
            deadline = time.monotonic() + duration
            while True:
                row = snapshot()
                row['phase'] = phase
                row['load_cpus'] = selected
                print(json.dumps(row, sort_keys=True), flush=True)
                check(row, boot_id)
                if phase == 'load' and any(not proc.is_alive() for proc in workers):
                    raise RuntimeError('Load worker exited early')
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    break
                time.sleep(min(2, remaining))
    finally:
        for process in workers:
            if process.is_alive():
                process.terminate()
        for process in workers:
            process.join(timeout=3)
            if process.is_alive():
                process.kill()
                process.join(timeout=3)
