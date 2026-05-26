#!/usr/bin/env python3
"""Compare two network audit directories."""

from __future__ import annotations

import argparse
import html
import json
import re
import statistics
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


PING_LOSS_RE = re.compile(r"([0-9.]+)% packet loss")
PING_AVG_RE = re.compile(r"(?:round-trip|rtt) min/avg/max/(?:stddev|mdev) = ([0-9.]+)/([0-9.]+)/([0-9.]+)/([0-9.]+)")
WINDOWS_RTT_RE = re.compile(r"PingReplyDetails.*?RTT.*?:\s*([0-9.]+)\s*ms", re.I | re.S)
WINDOWS_PING_OK_RE = re.compile(r"PingSucceeded\s*:\s*(True|False)", re.I)
QUERY_RE = re.compile(r"Query time:\s*([0-9.]+)\s*msec")
ELAPSED_MS_RE = re.compile(r"ElapsedMilliseconds:\s*([0-9.]+)")
DNS_AVG_RE = re.compile(r"--- Resolver:\s*([^\n]+?)\s*---.*?Average:\s*([0-9.]+)ms", re.S)
PMTUD_RE = re.compile(r"MTU:\s*([0-9]+)")
LINUX_SYSCTL_RE = re.compile(r"^(net\.(?:ipv4\.tcp_congestion_control|core\.default_qdisc))\s*=\s*(.+)$", re.M)
RTT_RE = re.compile(r"\brtt:([0-9.]+)/")
CWND_RE = re.compile(r"\bcwnd:([0-9.]+)")
CC_RE = re.compile(r"\b(bbr|cubic|reno|dctcp|westwood|vegas|hybla|illinois)\b")

NETWORKQUALITY_PATTERNS = {
    "Downlink capacity": re.compile(r"Downlink capacity:\s*([0-9.]+)\s*([A-Za-z/]+)?", re.I),
    "Uplink capacity": re.compile(r"Uplink capacity:\s*([0-9.]+)\s*([A-Za-z/]+)?", re.I),
    "Idle latency": re.compile(r"Idle latency:\s*([0-9.]+)\s*([A-Za-z]+)?", re.I),
    "Loaded latency": re.compile(r"Loaded latency:\s*([0-9.]+)\s*([A-Za-z]+)?", re.I),
    "Responsiveness": re.compile(r"Responsiveness:\s*([^\n]+)", re.I),
}

LOWER_IS_BETTER = (
    "loss",
    "avg_ms",
    "jitter_ms",
    "dns",
    "latency",
    "errors",
    "dropped",
    "rtt",
)
HIGHER_IS_BETTER = ("capacity", "max_mtu", "cwnd")


class Colors:
    def __init__(self, enabled: bool) -> None:
        self.enabled = enabled

    def wrap(self, code: str, text: str) -> str:
        if not self.enabled:
            return text
        return f"\033[{code}m{text}\033[0m"

    def green(self, text: str) -> str:
        return self.wrap("32", text)

    def red(self, text: str) -> str:
        return self.wrap("31", text)

    def yellow(self, text: str) -> str:
        return self.wrap("33", text)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Compare before/after network audit runs",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""Examples:
  %(prog)s /var/tmp/network-audit-before-1234 /var/tmp/network-audit-after-5678
  %(prog)s --format json BEFORE_DIR AFTER_DIR
  %(prog)s --format html -o report.html BEFORE_DIR AFTER_DIR""",
    )
    parser.add_argument("before_dir", type=Path, help="Before audit directory")
    parser.add_argument("after_dir", type=Path, help="After audit directory")
    parser.add_argument("-f", "--format", choices=["text", "json", "html"], default="text", help="Output format")
    parser.add_argument("-o", "--output", type=Path, default=None, help="Output file (default: stdout)")
    color = parser.add_mutually_exclusive_group()
    color.add_argument("--color", action="store_true", help="Force colored text output")
    color.add_argument("--no-color", action="store_true", help="Disable colored text output")
    return parser.parse_args()


def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def numeric_prefix(value: Any) -> float | None:
    if isinstance(value, (int, float)):
        return float(value)
    match = re.match(r"^\s*([-+]?[0-9.]+)", str(value))
    if not match:
        return None
    try:
        return float(match.group(1))
    except ValueError:
        return None


def metric_direction(metric: str) -> str:
    lower = metric.lower()
    if any(token in lower for token in HIGHER_IS_BETTER):
        return "higher"
    if any(token in lower for token in LOWER_IS_BETTER):
        return "lower"
    return "neutral"


def parse_networkquality(root: Path) -> dict[str, Any]:
    text = read_text(root / "networkquality.txt")
    values: dict[str, Any] = {}
    for label, pattern in NETWORKQUALITY_PATTERNS.items():
        match = pattern.search(text)
        if not match:
            continue
        if label == "Responsiveness":
            values[label] = match.group(1).strip()
        else:
            number = float(match.group(1))
            unit = (match.group(2) or "").strip()
            values[label] = {"value": number, "unit": unit}
    return values


def parse_ping_file(path: Path) -> dict[str, Any]:
    text = read_text(path)
    loss = PING_LOSS_RE.search(text)
    avg = PING_AVG_RE.search(text)
    values: dict[str, Any] = {}
    if loss:
        values["loss_pct"] = float(loss.group(1))
    if avg:
        values["min_ms"] = float(avg.group(1))
        values["avg_ms"] = float(avg.group(2))
        values["max_ms"] = float(avg.group(3))
        values["jitter_ms"] = float(avg.group(4))
    else:
        windows_rtt = WINDOWS_RTT_RE.search(text)
        if windows_rtt:
            values["avg_ms"] = float(windows_rtt.group(1))
    windows_ok = WINDOWS_PING_OK_RE.search(text)
    if windows_ok and "loss_pct" not in values:
        values["loss_pct"] = 0.0 if windows_ok.group(1).lower() == "true" else 100.0
    return values


def parse_ping_category(root: Path, prefix: str) -> dict[str, Any]:
    values: dict[str, Any] = {}
    for path in sorted((root / "ping").glob(f"{prefix}*.txt")):
        parsed = parse_ping_file(path)
        if parsed:
            values[path.stem] = parsed
    return values


def parse_dns(root: Path) -> dict[str, Any]:
    values: dict[str, Any] = {}
    for path in sorted((root / "dns").glob("*.txt")):
        text = read_text(path)
        times = [float(match.group(1)) for match in QUERY_RE.finditer(text)]
        times.extend(float(match.group(1)) for match in ELAPSED_MS_RE.finditer(text))
        if times:
            values[path.stem] = {"avg_ms": round(statistics.mean(times), 1), "samples": len(times)}

    benchmark = read_text(root / "dns-benchmark.txt")
    for resolver, avg_ms in DNS_AVG_RE.findall(benchmark):
        values[f"benchmark-{resolver.strip()}"] = {"avg_ms": float(avg_ms)}
    return values


def parse_pmtud(root: Path) -> dict[str, Any]:
    values: dict[str, Any] = {}
    for path in sorted(root.glob("pmtud-*.txt")):
        text = read_text(path)
        match = PMTUD_RE.search(text)
        if match:
            values[path.stem] = {"max_mtu": int(match.group(1))}
    for path in sorted(root.glob("mtu-test-*.txt")):
        text = read_text(path)
        lowered = text.lower()
        if "packet needs to be fragmented" in lowered or "fragmentation needed" in lowered:
            values[path.stem] = {"probe": "blocked"}
        elif "reply from" in lowered or "bytes=" in lowered:
            values[path.stem] = {"probe": "ok"}
    return values


def parse_interface_stats(root: Path) -> dict[str, Any]:
    text = read_text(root / "interface-stats.txt") or read_text(root / "link-details.txt")
    if not text:
        return {}
    rx_errors = tx_errors = rx_dropped = tx_dropped = 0
    lines = text.splitlines()
    for idx, line in enumerate(lines):
        if line.strip().startswith("RX:") and idx + 2 < len(lines):
            parts = lines[idx + 2].split()
            if len(parts) >= 4 and all(part.isdigit() for part in parts[:4]):
                rx_errors += int(parts[2])
                rx_dropped += int(parts[3])
        if line.strip().startswith("TX:") and idx + 2 < len(lines):
            parts = lines[idx + 2].split()
            if len(parts) >= 4 and all(part.isdigit() for part in parts[:4]):
                tx_errors += int(parts[2])
                tx_dropped += int(parts[3])
    return {
        "total": {
            "rx_errors": rx_errors,
            "tx_errors": tx_errors,
            "rx_dropped": rx_dropped,
            "tx_dropped": tx_dropped,
        }
    }


def parse_tcp_state(root: Path) -> dict[str, Any]:
    text = read_text(root / "tcp-socket-details.txt")
    if not text:
        return {}
    rtts = [float(match.group(1)) for match in RTT_RE.finditer(text)]
    cwnds = [float(match.group(1)) for match in CWND_RE.finditer(text)]
    ccs = sorted(set(CC_RE.findall(text)))
    values: dict[str, Any] = {}
    if rtts:
        values["sockets"] = {"avg_rtt_ms": round(statistics.mean(rtts), 2)}
    if cwnds:
        values.setdefault("sockets", {})["avg_cwnd"] = round(statistics.mean(cwnds), 2)
    if ccs:
        values.setdefault("sockets", {})["congestion_controls"] = ", ".join(ccs)
    return values


def parse_linux_tcp_qdisc(root: Path) -> dict[str, Any]:
    values: dict[str, Any] = {}
    text = read_text(root / "sysctl-tcp-qdisc.txt") or read_text(root / "sysctl-tcp.txt")
    for key, value in LINUX_SYSCTL_RE.findall(text):
        values[key] = value.strip()
    return values


def collect(root: Path) -> dict[str, dict[str, Any]]:
    return {
        "networkquality": parse_networkquality(root),
        "ping_latency": parse_ping_category(root, "public-") | parse_ping_category(root, "router-"),
        "ipv6_connectivity": parse_ping_category(root, "ipv6-"),
        "dns_timing": parse_dns(root),
        "mtu_pmtud": parse_pmtud(root),
        "interface_errors": parse_interface_stats(root),
        "tcp_state": parse_tcp_state(root),
        "bbr_qdisc": parse_linux_tcp_qdisc(root),
    }


def flatten(prefix: str, data: Any) -> dict[str, Any]:
    if isinstance(data, dict):
        result: dict[str, Any] = {}
        for key, value in data.items():
            child_prefix = f"{prefix}.{key}" if prefix else str(key)
            result.update(flatten(child_prefix, value))
        return result
    return {prefix: data}


def display_value(value: Any) -> str:
    if value is None:
        return "n/a"
    if isinstance(value, float):
        return f"{value:.1f}"
    return str(value)


def delta_value(metric: str, before: Any, after: Any) -> dict[str, Any]:
    b_num = numeric_prefix(before)
    a_num = numeric_prefix(after)
    if b_num is None or a_num is None:
        if before == after:
            return {"text": "", "direction": "unchanged"}
        return {"text": "changed", "direction": "changed"}
    diff = a_num - b_num
    better = metric_direction(metric)
    if abs(diff) < 0.05:
        direction = "unchanged"
    elif better == "lower":
        direction = "improved" if diff < 0 else "degraded"
    elif better == "higher":
        direction = "improved" if diff > 0 else "degraded"
    else:
        direction = "changed"
    sign = "+" if diff > 0 else ""
    return {"value": round(diff, 2), "text": f"{sign}{diff:.1f}", "direction": direction}


def compare(before_root: Path, after_root: Path) -> dict[str, Any]:
    before = collect(before_root)
    after = collect(after_root)
    categories: dict[str, Any] = {}
    summary = {"improved": 0, "degraded": 0, "changed": 0, "unchanged": 0}

    for category in sorted(set(before) | set(after)):
        before_flat = flatten("", before.get(category, {}))
        after_flat = flatten("", after.get(category, {}))
        rows: dict[str, Any] = {}
        for metric in sorted(set(before_flat) | set(after_flat)):
            b_val = before_flat.get(metric)
            a_val = after_flat.get(metric)
            delta = delta_value(metric, b_val, a_val)
            summary[delta["direction"]] = summary.get(delta["direction"], 0) + 1
            rows[metric] = {"before": b_val, "after": a_val, "delta": delta}
        categories[category] = rows

    return {
        "tool": "network-optimizer-skill compare",
        "before_dir": str(before_root),
        "after_dir": str(after_root),
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "categories": categories,
        "summary": summary,
    }


def format_delta(delta: dict[str, Any], colors: Colors) -> str:
    text = delta.get("text", "")
    direction = delta.get("direction", "unchanged")
    if not text:
        return ""
    if direction == "improved":
        return colors.green(text)
    if direction == "degraded":
        return colors.red(text)
    if direction in {"changed", "unchanged"}:
        return colors.yellow(text)
    return text


def output_text(results: dict[str, Any], colors: Colors) -> str:
    lines = [
        "# Network Audit Comparison",
        "",
        f"- Before: `{results['before_dir']}`",
        f"- After: `{results['after_dir']}`",
        "",
        "| Category | Metric | Before | After | Delta |",
        "| --- | --- | --- | --- | --- |",
    ]
    for category, rows in results["categories"].items():
        for metric, values in rows.items():
            lines.append(
                "| "
                + " | ".join(
                    [
                        category,
                        metric,
                        display_value(values["before"]),
                        display_value(values["after"]),
                        format_delta(values["delta"], colors),
                    ]
                )
                + " |"
            )
    lines.extend(
        [
            "",
            "Interpret latency, packet loss, DNS, errors, drops, and RTT as lower-is-better.",
            "Interpret throughput/capacity, PMTUD max MTU, and cwnd as higher-is-better.",
        ]
    )
    return "\n".join(lines)


def output_json(results: dict[str, Any]) -> str:
    return json.dumps(results, indent=2, default=str)


def output_html(results: dict[str, Any]) -> str:
    rows: list[str] = []
    for category, metrics in results["categories"].items():
        for metric, values in metrics.items():
            direction = html.escape(values["delta"].get("direction", "unchanged"))
            rows.append(
                "<tr>"
                f"<td>{html.escape(category)}</td>"
                f"<td>{html.escape(metric)}</td>"
                f"<td>{html.escape(display_value(values['before']))}</td>"
                f"<td>{html.escape(display_value(values['after']))}</td>"
                f"<td class='{direction}'>{html.escape(values['delta'].get('text', ''))}</td>"
                "</tr>"
            )
    return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Network Audit Comparison</title>
  <style>
    body {{ font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; margin: 32px; color: #17202a; }}
    table {{ border-collapse: collapse; width: 100%; }}
    th, td {{ border: 1px solid #d7dee8; padding: 8px 10px; text-align: left; }}
    th {{ background: #f3f6fa; }}
    .improved {{ color: #087f5b; font-weight: 700; }}
    .degraded {{ color: #c92a2a; font-weight: 700; }}
    .changed {{ color: #9a6700; font-weight: 700; }}
    .unchanged {{ color: #5c6773; }}
    code {{ background: #f3f6fa; padding: 2px 4px; border-radius: 4px; }}
  </style>
</head>
<body>
  <h1>Network Audit Comparison</h1>
  <p><strong>Before:</strong> <code>{html.escape(results['before_dir'])}</code></p>
  <p><strong>After:</strong> <code>{html.escape(results['after_dir'])}</code></p>
  <table>
    <thead><tr><th>Category</th><th>Metric</th><th>Before</th><th>After</th><th>Delta</th></tr></thead>
    <tbody>
      {''.join(rows)}
    </tbody>
  </table>
</body>
</html>"""


def write_or_print(text: str, outfile: Path | None) -> None:
    if outfile:
        outfile.parent.mkdir(parents=True, exist_ok=True)
        outfile.write_text(text, encoding="utf-8")
    else:
        print(text)


def main() -> int:
    args = parse_args()
    before_root = args.before_dir.expanduser().resolve()
    after_root = args.after_dir.expanduser().resolve()
    results = compare(before_root, after_root)
    use_color = args.color or (not args.no_color and sys.stdout.isatty() and args.format == "text")
    colors = Colors(use_color)

    if args.format == "json":
        write_or_print(output_json(results), args.output)
    elif args.format == "html":
        write_or_print(output_html(results), args.output)
    else:
        write_or_print(output_text(results, colors), args.output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
