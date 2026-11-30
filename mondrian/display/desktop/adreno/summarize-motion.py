#!/usr/bin/env python3
"""Summarize one timed GTK animation against a Phoc/DRM capture."""

from pathlib import Path
import re
import statistics
import sys


def summarize(motion_path, trace_path):
    motion = Path(motion_path).read_text()
    begin = float(re.search(r"^MOTION_START ([\d.]+)$", motion, re.M)[1])
    finish = re.search(r"^MOTION_END ([\d.]+) ticks=(\d+) draws=(\d+)$", motion, re.M)
    end, draws = float(finish[1]), int(finish[3])
    elapsed = end - begin
    frames = 0
    commits = []
    flip_events = []
    starts = {}
    spans = {"render_end": [], "copy_end": []}
    pairs = {"render_end": "render_begin", "copy_end": "copy_begin", "commit_end": "commit_begin"}
    event_pattern = re.compile(r"^\s*\S+-(\d+)\s+\[\d+\]\s+\S+\s+([\d.]+): (\w+): (.*)")
    for line in Path(trace_path).read_text().splitlines():
        if line.startswith("# entries-in-buffer/entries-written:"):
            print(line)
        if line.startswith("DPU "):
            _, stamp, _, increment = line.split()
            if begin <= int(stamp) / 1e9 < end:
                frames += int(increment)
        elif event := event_pattern.match(line):
            pid, stamp, name, args = event.groups()
            time = float(stamp)
            if name in pairs.values():
                starts[pid, name] = (time, args)
            elif name in pairs:
                item = starts.pop((pid, pairs[name]), None)
                if item is None or not begin <= time < end:
                    continue
                start, start_args = item
                if name in spans:
                    spans[name].append((time - start) * 1000)
                elif "status=0" in args:
                    flags = int(re.search(r"flags=(\S+)", start_args)[1], 0)
                    if flags & 1 and not flags & 0x100:
                        commits.append(time)
            elif name == "drm_vblank_event_delivered" and begin <= time < end:
                flip_events.append(time)
    print(f"{elapsed:.3f}s, GTK={draws} ({draws / elapsed:.2f}/s), "
          f"DRM commits={len(commits)} ({len(commits) / elapsed:.2f}/s), "
          f"flip events={len(flip_events)}, DPU={frames} ({frames / elapsed:.2f}/s)")
    intervals = sorted((b - a) * 1000 for a, b in zip(commits, commits[1:]))
    if intervals:
        print(f"DRM gaps p50={statistics.median(intervals):.2f}ms "
              f"p95={intervals[round(.95 * (len(intervals) - 1))]:.2f}ms "
              f">25ms={sum(gap > 25 for gap in intervals)}/{len(intervals)}")
    for name, values in spans.items():
        if values:
            print(f"{name} p50={statistics.median(values):.2f}ms ({len(values)} samples)")


if __name__ == "__main__":
    summarize(*sys.argv[1:])
