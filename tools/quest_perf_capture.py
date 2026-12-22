"""Pull and summarize Quest OVR Metrics captures for Dungeon Stomp.

Copies the newest OVR Metrics CSV for the game from the connected headset into
tests/performance/ (unmodified) and writes a Markdown summary next to it.

Usage examples:
    python tools/quest_perf_capture.py                  # pull + summarize latest capture
    python tools/quest_perf_capture.py --list           # list captures on the headset
    python tools/quest_perf_capture.py --capture 20261213_215752
    python tools/quest_perf_capture.py --csv tests/performance/quest3-20261213-215752.csv --no-write
    python tools/quest_perf_capture.py --compare tests/performance/quest3-20261213-125309.csv

The OVR Metrics overlay/recording must be enabled on the headset while playing.
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import math
import os
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "tests" / "performance"
PACKAGE = "com.moonwho101.dungeonstomp"
DEVICE_DIR = "/sdcard/Android/data/com.oculus.ovrmonitormetricsservice/files/CapturedMetrics/"
DEFAULT_ADB = r"C:\platform-tools\adb.exe"
FPS_FLOOR = 60.0
SEGMENT_SECONDS = 300
CAPTURE_RE = re.compile(r"[-_](\d{8})_(\d{6})\.csv$")


# ---------------------------------------------------------------- adb helpers

def find_adb(explicit: str | None) -> str:
    for candidate in (explicit, os.environ.get("ADB"), shutil.which("adb"), DEFAULT_ADB):
        if candidate and (Path(candidate).exists() or shutil.which(candidate)):
            return candidate
    sys.exit("adb not found: pass --adb or put adb on PATH")


def adb(adb_path: str, serial: str | None, *args: str) -> str:
    cmd = [adb_path] + (["-s", serial] if serial else []) + list(args)
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        sys.exit(f"adb failed ({' '.join(args)}): {result.stderr.strip() or result.stdout.strip()}")
    return result.stdout


def list_device_captures(adb_path: str, serial: str | None) -> list[str]:
    out = adb(adb_path, serial, "shell", "ls", DEVICE_DIR)
    names = [n.strip() for n in out.split() if n.strip().startswith(PACKAGE) and CAPTURE_RE.search(n.strip())]
    return sorted(names, key=lambda n: CAPTURE_RE.search(n).groups())


def device_slug(adb_path: str, serial: str | None) -> tuple[str, str]:
    model = adb(adb_path, serial, "shell", "getprop", "ro.product.model").strip() or "Quest"
    slug = re.sub(r"[^a-z0-9]", "", model.lower()) or "quest"
    return model, slug


def device_mtime(adb_path: str, serial: str | None, name: str) -> str:
    out = adb(adb_path, serial, "shell", "stat", "-c", "%y", DEVICE_DIR + name).strip()
    return out.split(".")[0] if out else "unknown"


# ---------------------------------------------------------------- statistics

def nearest_rank(values: list[float], pct: float) -> float:
    ordered = sorted(values)
    rank = max(1, math.ceil(pct / 100.0 * len(ordered)))
    return ordered[rank - 1]


def mean(values: list[float]) -> float:
    return sum(values) / len(values) if values else float("nan")


def fmt_duration(seconds: float) -> str:
    seconds = int(round(seconds))
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    return f"{h}h {m}m {s}s" if h else f"{m}m {s}s"


@dataclass
class Stats:
    samples: int
    duration_s: float
    max_gap_s: float
    fps_mean: float
    fps_weighted_mean: float
    fps_median: float
    fps_p5: float
    fps_min: float
    fps_max: float
    below_count: int
    below_seconds: float
    longest_run_s: float
    longest_run_start_s: float
    longest_run_end_s: float
    gpu_mean_ms: float
    gpu_median_ms: float
    gpu_p95_ms: float
    gpu_p99_ms: float
    gpu_max_ms: float
    gpu_util_mean: float
    gpu_util_median: float
    gpu_util_p95: float
    cpu_util_mean: float
    cpu_util_max: float
    temp_start: str
    temp_end: str
    refresh: list[str]
    eye_buffers: list[str]
    render_scale: list[str]
    dynamic_foveation: list[str]
    segments: list[tuple[str, int, float, float]]


def num(row: dict, key: str) -> float | None:
    value = (row.get(key) or "").strip()
    try:
        return float(value)
    except ValueError:
        return None


def distinct(rows: list[dict], *keys: str) -> list[str]:
    seen: list[str] = []
    for row in rows:
        value = " x ".join((row.get(k) or "").strip() for k in keys)
        if value not in seen:
            seen.append(value)
    return seen


def analyze(path: Path) -> Stats:
    with path.open(newline="", encoding="utf-8-sig") as handle:
        rows = [r for r in csv.DictReader(handle) if num(r, "Time Stamp") is not None and num(r, "average_frame_rate") is not None]
    if not rows:
        sys.exit(f"No usable samples in {path}")

    times = [num(r, "Time Stamp") / 1000.0 for r in rows]
    fps = [num(r, "average_frame_rate") for r in rows]
    # Each row represents the interval since the previous timestamp (starting at zero).
    weights = [t - (times[i - 1] if i else 0.0) for i, t in enumerate(times)]
    gpu_ms = [v / 1000.0 for r in rows if (v := num(r, "app_gpu_time_microseconds")) is not None]
    gpu_util = [v for r in rows if (v := num(r, "gpu_utilization_percentage")) is not None]
    cpu_util = [v for r in rows if (v := num(r, "cpu_utilization_percentage")) is not None]

    longest = (0.0, 0.0, 0.0)
    run_len, run_start = 0.0, 0.0
    for i, f in enumerate(fps):
        if f < FPS_FLOOR:
            if run_len == 0.0:
                run_start = times[i - 1] if i else 0.0
            run_len += weights[i]
            if run_len > longest[0]:
                longest = (run_len, run_start, times[i])
        else:
            run_len = 0.0

    segments = []
    duration = times[-1]
    start = 0.0
    while start < duration:
        end = min(start + SEGMENT_SECONDS, duration)
        idx = [i for i, t in enumerate(times) if start < t <= end]
        if idx:
            seg_gpu = [num(rows[i], "app_gpu_time_microseconds") for i in idx]
            seg_gpu = [g / 1000.0 for g in seg_gpu if g is not None]
            label = f"{fmt_duration(start)} - {fmt_duration(end)}"
            segments.append((label, len(idx), mean([fps[i] for i in idx]), mean(seg_gpu)))
        start = end

    total_weight = sum(weights)
    return Stats(
        samples=len(rows),
        duration_s=duration,
        max_gap_s=max(weights[1:], default=weights[0]),
        fps_mean=mean(fps),
        fps_weighted_mean=sum(f * w for f, w in zip(fps, weights)) / total_weight if total_weight else mean(fps),
        fps_median=nearest_rank(fps, 50),
        fps_p5=nearest_rank(fps, 5),
        fps_min=min(fps),
        fps_max=max(fps),
        below_count=sum(1 for f in fps if f < FPS_FLOOR),
        below_seconds=sum(w for f, w in zip(fps, weights) if f < FPS_FLOOR),
        longest_run_s=longest[0],
        longest_run_start_s=longest[1],
        longest_run_end_s=longest[2],
        gpu_mean_ms=mean(gpu_ms),
        gpu_median_ms=nearest_rank(gpu_ms, 50) if gpu_ms else float("nan"),
        gpu_p95_ms=nearest_rank(gpu_ms, 95) if gpu_ms else float("nan"),
        gpu_p99_ms=nearest_rank(gpu_ms, 99) if gpu_ms else float("nan"),
        gpu_max_ms=max(gpu_ms, default=float("nan")),
        gpu_util_mean=mean(gpu_util),
        gpu_util_median=nearest_rank(gpu_util, 50) if gpu_util else float("nan"),
        gpu_util_p95=nearest_rank(gpu_util, 95) if gpu_util else float("nan"),
        cpu_util_mean=mean(cpu_util),
        cpu_util_max=max(cpu_util, default=float("nan")),
        temp_start=rows[0].get("battery_temperature_celcius", "?"),
        temp_end=rows[-1].get("battery_temperature_celcius", "?"),
        refresh=distinct(rows, "display_refresh_rate"),
        eye_buffers=distinct(rows, "eye_buffer_width", "eye_buffer_height"),
        render_scale=distinct(rows, "render_scale"),
        dynamic_foveation=distinct(rows, "dynamic_foveation_enabled"),
        segments=segments,
    )


# ---------------------------------------------------------------- reporting

def metric_rows(s: Stats) -> list[tuple[str, str]]:
    pct = 100.0 * s.below_count / s.samples
    return [
        ("Recorded duration", fmt_duration(s.duration_s)),
        ("Samples", f"{s.samples:,}"),
        ("Mean app FPS", f"{s.fps_mean:.2f}"),
        ("Median app FPS", f"{s.fps_median:g}"),
        ("5th-percentile app FPS", f"{s.fps_p5:g}"),
        ("Minimum / maximum sampled FPS", f"{s.fps_min:g} / {s.fps_max:g}"),
        (f"Samples below {FPS_FLOOR:g} FPS", f"{s.below_count:,} / {s.samples:,} ({pct:.2f}%)"),
        (f"Represented time below {FPS_FLOOR:g} FPS", f"{s.below_seconds:.1f} s ({fmt_duration(s.below_seconds)})"),
        (f"Longest consecutive sub-{FPS_FLOOR:g} interval", f"{s.longest_run_s:.0f} s"),
        ("Mean app GPU time", f"{s.gpu_mean_ms:.2f} ms"),
        ("p95 app GPU time", f"{s.gpu_p95_ms:.2f} ms"),
        ("Mean GPU utilization", f"{s.gpu_util_mean:.2f}%"),
    ]


def render_summary(title: str, csv_path: Path, s: Stats, source: dict[str, str],
                   compare: tuple[Path, Stats] | None) -> str:
    refresh = ", ".join(s.refresh)
    budget_ms = 1000.0 / float(s.refresh[0]) if len(s.refresh) == 1 and s.refresh[0] else 1000.0 / 72.0
    lines = [f"# {title}", "", "## Source", ""]
    lines.append(f"- Raw recording: [{csv_path.name}]({csv_path.name}).")
    for key, value in source.items():
        lines.append(f"- {key}: {value}.")
    lines += [
        "",
        f"The CSV contains **{s.samples:,}** approximately one-second samples covering "
        f"**{fmt_duration(s.duration_s)}** (largest inter-sample gap {s.max_gap_s:.2f} s).",
        "",
        "Statistics use OVR's one-second `average_frame_rate` aggregates, not individual",
        "frame timings. Percentiles use nearest rank. Represented durations weight each",
        "row by the elapsed time since the preceding timestamp, starting at zero.",
        "",
        "## Results",
        "",
    ]
    if compare:
        cpath, cs = compare
        lines += [f"Compared with [{cpath.name}]({os.path.relpath(cpath, csv_path.parent).replace(os.sep, '/')}). "
                  "Routes and workloads may differ, so this is descriptive, not a controlled test.", "",
                  "| Metric | This test | Comparison |", "|---|---:|---:|"]
        for (name, value), (_, other) in zip(metric_rows(s), metric_rows(cs)):
            lines.append(f"| {name} | **{value}** | {other} |")
    else:
        lines += ["| Metric | Value |", "|---|---:|"]
        lines += [f"| {name} | **{value}** |" for name, value in metric_rows(s)]

    lines += [
        "",
        f"Timestamp-weighted mean FPS: **{s.fps_weighted_mean:.2f}**. The longest sub-{FPS_FLOOR:g} run spans "
        f"approximately **{fmt_duration(s.longest_run_start_s)} to {fmt_duration(s.longest_run_end_s)}** into the recording.",
        "",
        f"- Display refresh: **{refresh} Hz**; eye buffers **{', '.join(s.eye_buffers)}**; "
        f"render scale **{', '.join(s.render_scale)}**; dynamic foveation **{', '.join(s.dynamic_foveation)}**.",
        f"- App GPU time: median **{s.gpu_median_ms:.2f} ms**, p99 **{s.gpu_p99_ms:.2f} ms**, "
        f"maximum **{s.gpu_max_ms:.2f} ms** (frame budget at {refresh} Hz: {budget_ms:.2f} ms).",
        f"- GPU utilization: median **{s.gpu_util_median:g}%**, p95 **{s.gpu_util_p95:g}%**.",
        f"- CPU utilization: mean **{s.cpu_util_mean:.2f}%**, maximum **{s.cpu_util_max:g}%** "
        "(not main-thread execution time).",
        f"- Battery temperature: **{s.temp_start} C at start, {s.temp_end} C at end** "
        "(does not by itself prove thermal throttling).",
        "",
        "| Relative segment | Samples | Mean FPS | Mean app GPU time |",
        "|---|---:|---:|---:|",
    ]
    lines += [f"| {label} | {n} | **{f:.2f}** | **{g:.2f} ms** |" for label, n, f, g in s.segments]

    verdict = ("meets" if s.below_count == 0 else "does **not** establish")
    lines += [
        "",
        "## Interpretation",
        "",
        f"Mean FPS **{s.fps_mean:.2f}** at {refresh} Hz with {s.below_count:,} samples below {FPS_FLOOR:g} FPS; "
        f"this capture {verdict} a sustained {FPS_FLOOR:g} FPS result for Meta VRC.Quest.Performance.1.",
        f"Mean app GPU time is {'above' if s.gpu_mean_ms > budget_ms else 'within'} the {budget_ms:.2f} ms budget.",
        "Samples are not annotated with scene/loading/menu state; check loading, fades and system",
        "overlays before treating every low sample as a gameplay violation.",
        "",
    ]
    return "\n".join(lines)


def print_console(name: str, s: Stats) -> None:
    print(f"\n{name}")
    for label, value in metric_rows(s):
        print(f"  {label:<40} {value}")


# ---------------------------------------------------------------- main

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--adb", help="Path to adb (default: $ADB, PATH, or C:\\platform-tools\\adb.exe)")
    parser.add_argument("--serial", help="adb device serial when several devices are connected")
    parser.add_argument("--list", action="store_true", help="List game captures on the headset and exit")
    parser.add_argument("--capture", help="Capture to pull: full device filename or its YYYYMMDD_HHMMSS suffix (default: newest)")
    parser.add_argument("--csv", type=Path, help="Analyze an existing local CSV instead of pulling from the headset")
    parser.add_argument("--compare", type=Path, help="Comparison CSV (default: previous capture in tests/performance)")
    parser.add_argument("--no-compare", action="store_true", help="Do not include a comparison table")
    parser.add_argument("--out-dir", type=Path, default=OUT_DIR, help="Destination folder (default: tests/performance)")
    parser.add_argument("--no-write", action="store_true", help="Print stats only; do not write a summary file")
    parser.add_argument("--force", action="store_true", help="Overwrite an existing CSV/summary")
    args = parser.parse_args()

    out_dir: Path = args.out_dir
    source: dict[str, str] = {}

    if args.csv:
        csv_path = args.csv.resolve()
        if not csv_path.exists():
            sys.exit(f"CSV not found: {csv_path}")
        title = f"OVR Metrics capture - {csv_path.stem}"
    else:
        adb_path = find_adb(args.adb)
        captures = list_device_captures(adb_path, args.serial)
        if args.list:
            for name in captures:
                print(name)
            return 0
        if not captures:
            sys.exit(f"No {PACKAGE} captures found in {DEVICE_DIR}")
        if args.capture:
            matches = [c for c in captures if c == args.capture or c.endswith(f"{args.capture}.csv")]
            if not matches:
                sys.exit(f"Capture '{args.capture}' not found; use --list")
            name = matches[-1]
        else:
            name = captures[-1]

        model, slug = device_slug(adb_path, args.serial)
        date, clock = CAPTURE_RE.search(name).groups()
        out_dir.mkdir(parents=True, exist_ok=True)
        csv_path = out_dir / f"{slug}-{date}-{clock}.csv"
        if csv_path.exists() and not args.force:
            print(f"{csv_path.name} already exists; re-analyzing it (use --force to re-pull).")
        else:
            adb(adb_path, args.serial, "pull", DEVICE_DIR + name, str(csv_path))
        stamp = datetime.strptime(date + clock, "%Y%m%d%H%M%S")
        title = f"{model} OVR Metrics capture - {stamp:%B %d, %Y, %H:%M}"
        source = {
            "Original filename": f"`{name}`",
            "Device directory": f"`{DEVICE_DIR}`",
            "Device modification time": device_mtime(adb_path, args.serial, name),
            "Device model": model,
        }

    data = csv_path.read_bytes()
    source["Size"] = f"{len(data):,} bytes"
    source["SHA-256"] = f"`{hashlib.sha256(data).hexdigest().upper()}`"

    stats = analyze(csv_path)
    print_console(csv_path.name, stats)

    compare = None
    if not args.no_compare:
        cpath = args.compare.resolve() if args.compare else None
        if cpath is None:
            previous = sorted(p for p in out_dir.glob("*.csv")
                              if p.resolve() != csv_path and p.name < csv_path.name and p.stat().st_size > 20_000)
            cpath = previous[-1].resolve() if previous else None
        if cpath and cpath.exists():
            compare = (cpath, analyze(cpath))
            print_console(f"compare: {cpath.name}", compare[1])

    if not args.no_write:
        summary_path = out_dir / f"{csv_path.stem}-summary.md"
        if summary_path.exists() and not args.force:
            print(f"\n{summary_path} exists; pass --force to overwrite.")
        else:
            summary_path.write_text(render_summary(title, csv_path, stats, source, compare), encoding="utf-8")
            print(f"\nWrote {summary_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
