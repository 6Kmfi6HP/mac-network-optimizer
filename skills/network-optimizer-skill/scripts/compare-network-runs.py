#!/usr/bin/env python3
"""Compare two network audit directories and print Markdown."""

from __future__ import annotations

import re
import statistics
import sys
from pathlib import Path


PING_LOSS_RE = re.compile(r"([0-9.]+)% packet loss")
PING_AVG_RE = re.compile(r"(?:round-trip|rtt) min/avg/max/(?:stddev|mdev) = [0-9.]+/([0-9.]+)/")
QUERY_RE = re.compile(r"Query time:\s*([0-9.]+)\s*msec")
ELAPSED_MS_RE = re.compile(r"ElapsedMilliseconds:\s*([0-9.]+)")
LINUX_SYSCTL_RE = re.compile(r"^(net\.(?:ipv4\.tcp_congestion_control|core\.default_qdisc))\s*=\s*(.+)$", re.M)

NETWORKQUALITY_PATTERNS = {
    "Downlink capacity": re.compile(r"Downlink capacity:\s*([0-9.]+)\s*([A-Za-z/]+)?", re.I),
    "Uplink capacity": re.compile(r"Uplink capacity:\s*([0-9.]+)\s*([A-Za-z/]+)?", re.I),
    "Idle latency": re.compile(r"Idle latency:\s*([0-9.]+)\s*([A-Za-z]+)?", re.I),
    "Loaded latency": re.compile(r"Loaded latency:\s*([0-9.]+)\s*([A-Za-z]+)?", re.I),
    "Responsiveness": re.compile(r"Responsiveness:\s*([^\n]+)", re.I),
}


def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def parse_networkquality(root: Path) -> dict[str, str]:
    text = read_text(root / "networkquality.txt")
    values: dict[str, str] = {}
    for label, pattern in NETWORKQUALITY_PATTERNS.items():
        match = pattern.search(text)
        if not match:
            continue
        if label == "Responsiveness":
            values[label] = match.group(1).strip()
        else:
            number = match.group(1)
            unit = (match.group(2) or "").strip()
            values[label] = f"{number} {unit}".strip()
    return values


def parse_ping_file(path: Path) -> tuple[str, str]:
    text = read_text(path)
    loss = PING_LOSS_RE.search(text)
    avg = PING_AVG_RE.search(text)
    loss_value = f"{loss.group(1)}%" if loss else "n/a"
    avg_value = f"{avg.group(1)} ms" if avg else "n/a"
    return loss_value, avg_value


def parse_ping(root: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for path in sorted((root / "ping").glob("*.txt")):
        loss, avg = parse_ping_file(path)
        stem = path.stem
        values[f"{stem} loss"] = loss
        values[f"{stem} avg"] = avg
    return values


def parse_dns(root: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for path in sorted((root / "dns").glob("*.txt")):
        text = read_text(path)
        times = [float(match.group(1)) for match in QUERY_RE.finditer(text)]
        times.extend(float(match.group(1)) for match in ELAPSED_MS_RE.finditer(text))
        if times:
            values[f"DNS {path.stem}"] = f"{statistics.mean(times):.1f} ms"
        else:
            values[f"DNS {path.stem}"] = "n/a"
    return values


def parse_linux_tcp_qdisc(root: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    text = read_text(root / "sysctl-tcp-qdisc.txt")
    for key, value in LINUX_SYSCTL_RE.findall(text):
        values[key] = value.strip()
    return values


def collect(root: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    values.update(parse_networkquality(root))
    values.update(parse_ping(root))
    values.update(parse_dns(root))
    values.update(parse_linux_tcp_qdisc(root))
    return values


def numeric_prefix(value: str) -> float | None:
    match = re.match(r"^\s*([0-9.]+)", value)
    if not match:
        return None
    try:
        return float(match.group(1))
    except ValueError:
        return None


def delta(before: str, after: str) -> str:
    b_num = numeric_prefix(before)
    a_num = numeric_prefix(after)
    if b_num is None or a_num is None:
        return ""
    diff = a_num - b_num
    sign = "+" if diff > 0 else ""
    return f"{sign}{diff:.1f}"


def main() -> int:
    if len(sys.argv) != 3:
        print("Usage: compare-network-runs.py BEFORE_DIR AFTER_DIR", file=sys.stderr)
        return 2

    before_root = Path(sys.argv[1]).expanduser().resolve()
    after_root = Path(sys.argv[2]).expanduser().resolve()
    before = collect(before_root)
    after = collect(after_root)
    keys = sorted(set(before) | set(after))

    print("# Network Audit Comparison")
    print()
    print(f"- Before: `{before_root}`")
    print(f"- After: `{after_root}`")
    print()
    print("| Metric | Before | After | Delta |")
    print("| --- | --- | --- | --- |")
    for key in keys:
        b_val = before.get(key, "n/a")
        a_val = after.get(key, "n/a")
        print(f"| {key} | {b_val} | {a_val} | {delta(b_val, a_val)} |")
    print()
    print("Interpret latency, packet loss, and DNS deltas as lower-is-better. Interpret throughput as higher-is-better.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
