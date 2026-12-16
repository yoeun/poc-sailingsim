#!/usr/bin/env python3
"""GPU and frame times from Metal's HUD log (#117); Godot's own GPU timer reads 0 on Metal.

Run the probe (or the game) with the HUD log on, keep the output, then read it:

    MTL_HUD_ENABLED=1 MTL_HUD_LOG_ENABLED=1 godot --path . res://tools/perf_probe.tscn \\
        -- --fs --gpu=none,ocean,msaa > probe.txt 2>&1
    python3 tools/perf_gpu.py probe.txt

Each "metal-HUD:" line covers about a second: the first frame's number, graphics memory (MB),
process memory (MB), then pairs of frame interval and GPU time (ms). The probe prints
"MARK <name>" when a part starts and "MARK skip" for the moments in between; the first line after
each mark straddles the switch and is left out. Without marks the whole log is one part. The
log is sometimes empty (a covered window): then this says so and exits 1; run again.
"""

import statistics
import sys


def parse(lines):
    """{part: ([frame interval ms], [gpu ms])} in the order the parts were marked."""
    parts = {}
    current = "all"
    straddles = False
    for line in lines:
        if line.startswith("MARK "):
            current = line.split()[1]
            straddles = True
        elif "metal-HUD:" in line and current != "skip":
            if straddles:
                straddles = False
                continue
            values = line.split("metal-HUD:")[1].strip().strip(",").split(",")[3:]
            intervals, gpu = parts.setdefault(current, ([], []))
            for i in range(0, len(values) - 1, 2):
                intervals.append(float(values[i]))
                gpu.append(float(values[i + 1]))
    return {name: p for name, p in parts.items() if p[1]}


def percentile(values, share):
    """The value that `share` (0..1) of the values lie at or below."""
    ordered = sorted(values)
    return ordered[min(int(len(ordered) * share), len(ordered) - 1)]


def main(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        parts = parse(f)
    if not parts:
        print("no Metal HUD samples in the log: run it again with the window in view")
        return 1
    base = statistics.median(parts.get("none", next(iter(parts.values())))[1])
    for name, (intervals, gpu) in parts.items():
        med = statistics.median(gpu)
        print(
            f"{name:<14} frames {len(gpu):5d}  frame {statistics.mean(intervals):6.2f}"
            f"  gpu median {med:6.2f}  p95 {percentile(gpu, 0.95):6.2f}  saved {base - med:6.2f}"
        )
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: perf_gpu.py LOG")
    sys.exit(main(sys.argv[1]))
