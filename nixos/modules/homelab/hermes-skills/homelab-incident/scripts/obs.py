#!/usr/bin/env python3
"""Read-only queries against the homelab's Prometheus and Loki. Stdlib only."""

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter

PROMETHEUS = os.environ.get("PROMETHEUS_URL", "http://shikisha:8443/prometheus").rstrip("/")
LOKI = os.environ.get("LOKI_URL", "http://shikisha:8443/loki").rstrip("/")
ALWAYS_ON = ("shikisha", "badgey", "ds9")

REDACT = re.compile(
    r"(?i)((?:token|secret|password|passwd|api[_-]?key|authorization|topic|bearer)[\"']?\s*[:= ]\s*[\"']?)[^\s\"',;]{6,}"
)
DISK = ('100 * (1 - max by (instance, mountpoint) (node_filesystem_avail_bytes{fstype!~"%s"})'
        ' / max by (instance, mountpoint) (node_filesystem_size_bytes{fstype!~"%s"})) > 85')
VIRTUAL = "tmpfs|ramfs|overlay|squashfs|nfs.*|fuse.*"

# (title, severity, expression, label names to show, value format)
CHECKS = [
    ("Host down", "bad", 'max by (instance) (up{job=~"node.*"}) == 0', ["instance"], None),
    ("Probe failing", "bad", 'probe_success{job=~"blackbox.*"} == 0', ["instance", "job"], None),
    ("Failed unit", "bad", 'max by (instance, name) (node_systemd_unit_state{state="failed"}) == 1',
     ["instance", "name"], None),
    ("Root file system read-only", "bad", 'max by (instance) (node_filesystem_readonly{mountpoint="/"}) == 1',
     ["instance"], None),
    ("Disk over 85%", "warn", DISK % (VIRTUAL, VIRTUAL), ["instance", "mountpoint"], "{:.0f}%"),
    ("Memory under 5% free", "warn",
     "100 * max by (instance) (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes) < 5",
     ["instance"], "{:.1f}%"),
    ("Killed for memory, last 6 h", "warn", "max by (instance) (increase(node_vmstat_oom_kill[6h])) > 0",
     ["instance"], "{:.0f}"),
    ("Deploy failing: eval", "bad", "max by (instance) (comin_eval_success) == 0", ["instance"], None),
    ("Deploy failing: build", "bad", "max by (instance) (comin_build_success) == 0", ["instance"], None),
    ("Deploy failing: switch", "bad", "max by (instance) (comin_deploy_success) == 0", ["instance"], None),
    ("Home Assistant entity unavailable", "warn", "ha_entity_available == 0",
     ["entity_id", "entity", "name"], None),
    ("Rebooted, last 24 h", "info", "max by (instance) (time() - node_boot_time_seconds) / 3600 < 24",
     ["instance"], "{:.1f} h ago"),
    ("System switched or booted, last 24 h", "info",
     "max by (instance) (time() - nixos_rebuild_timestamp_seconds) / 3600 < 24", ["instance"], "{:.1f} h ago"),
]


def die(message, code=1):
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(code)


def get(url, params):
    token = os.environ.get("GLAP_TOKEN") or die("GLAP_TOKEN is not set in this profile")
    request = urllib.request.Request(f"{url}?{urllib.parse.urlencode(params)}",
                                     headers={"Authorization": f"Bearer {token}"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)["data"]
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"HTTP {e.code}: {e.read().decode(errors='replace')[:300]}")
    except (OSError, ValueError, KeyError) as e:
        raise RuntimeError(f"{type(e).__name__}: {e}")


def seconds(text):
    match = re.fullmatch(r"(\d+)([smhdw])", text)
    if not match:
        raise argparse.ArgumentTypeError("use a duration such as 30m, 6h or 2d")
    return int(match[1]) * {"s": 1, "m": 60, "h": 3600, "d": 86400, "w": 604800}[match[2]]


def moment(text):
    """Accept a Unix time or an ISO 8601 time; without a zone it is local."""
    from datetime import datetime
    try:
        return float(text)
    except ValueError:
        pass
    try:
        return datetime.fromisoformat(text).timestamp()
    except ValueError:
        raise argparse.ArgumentTypeError("use a Unix time or ISO 8601, such as 2026-12-26T03:15")


def clock(t):
    return time.strftime("%m-%d %H:%M:%S", time.localtime(float(t)))


def labels(metric):
    return ", ".join(f"{k}={v}" for k, v in sorted(metric.items())) or "(no labels)"


def cmd_snapshot(args):
    print(f"Snapshot at {time.strftime('%Y-%m-%d %H:%M %Z')}")
    failures, bad = [], 0
    for title, severity, expression, names, form in CHECKS:
        try:
            result = get(f"{PROMETHEUS}/api/v1/query", {"query": expression})["result"]
        except RuntimeError as e:
            failures.append(f"{title}: {e}")
            continue
        for series in result[:15]:
            metric = series["metric"]
            shown = " ".join(metric[n] for n in names if n in metric) or labels(metric)
            level = severity
            if title == "Host down" and metric.get("instance", "").split(":")[0] not in ALWAYS_ON:
                level = "info"
            bad += level == "bad"
            value = f" {form.format(float(series['value'][1]))}" if form else ""
            print(f"[{level}] {title}: {shown}{value}")
        if len(result) > 15:
            print(f"[{severity}] {title}: {len(result) - 15} more")
    if failures:
        print("\nChecks that did not run, so their absence above means nothing:")
        print("\n".join(f"  {f}" for f in failures))
        sys.exit(2)
    if not bad:
        print("No bad findings.")


def cmd_query(args):
    params = {"query": args.expression}
    if args.at:
        params["time"] = args.at
    data = get(f"{PROMETHEUS}/api/v1/query", params)
    if data["resultType"] == "scalar":
        print(data["result"][1])
        return
    for series in data["result"][:args.limit]:
        print(f"{series['value'][1]}  {labels(series['metric'])}")
    print(f"({len(data['result'])} series)")


def cmd_range(args):
    end = args.until or time.time()
    start = end - args.since
    step = max(15, args.since // 240)
    data = get(f"{PROMETHEUS}/api/v1/query_range",
               {"query": args.expression, "start": start, "end": end, "step": step})
    for series in data["result"][:args.limit]:
        points = [(t, float(v)) for t, v in series["values"]]
        values = [v for _, v in points]
        low, high = min(points, key=lambda p: p[1]), max(points, key=lambda p: p[1])
        print(labels(series["metric"]))
        print(f"  first {values[0]:g}  last {values[-1]:g}  min {low[1]:g} at {clock(low[0])}"
              f"  max {high[1]:g} at {clock(high[0])}")
        if len(set(values)) <= 6:
            changes = [(t, v) for i, (t, v) in enumerate(points) if i == 0 or v != points[i - 1][1]]
            print("  changes: " + "; ".join(f"{clock(t)} -> {v:g}" for t, v in changes[-12:]))
        gaps = [(a[0], b[0]) for a, b in zip(points, points[1:]) if b[0] - a[0] > 2 * step]
        if gaps:
            print("  no data: " + "; ".join(f"{clock(a)} to {clock(b)}" for a, b in gaps[-5:]))
    print(f"({len(data['result'])} series, one point per {step} s)")


def shape(line):
    """Collapse the parts of a line that vary, so repeats count together."""
    line = re.sub(r"\b[0-9a-f]{8}-[0-9a-f-]{27}\b|\b[0-9a-f]{12,}\b", "<id>", line)
    return re.sub(r"\d+", "#", line)[:200]


def selector(args):
    parts = ['job="systemd-journal"']
    for name in ("host", "unit"):
        value = getattr(args, name)
        if value:
            parts.append(f"{name}=~{json.dumps(value)}")
    if args.errors:
        parts.append('level=~"emerg|alert|crit.*|err.*"')
    query = "{" + ", ".join(parts) + "}"
    if args.match:
        query += f" |~ {json.dumps('(?i)' + args.match)}"
    return query


def cmd_logs(args):
    end = args.until or time.time()
    query = args.query or selector(args)
    data = get(f"{LOKI}/api/v1/query_range", {
        "query": query, "start": int((end - args.since) * 1e9), "end": int(end * 1e9),
        "limit": 5000, "direction": "backward"})
    lines = sorted((int(ts), s["stream"].get("host", "?"), s["stream"].get("unit", "-"), REDACT.sub(r"\1<redacted>", text))
                   for s in data["result"] for ts, text in s["values"])
    print(query)
    if not lines:
        print("No lines. Check the host and unit names, and that the time is within the last 30 days.")
        return
    capped = ", capped: narrow the time or the filter" if len(lines) >= 5000 else ""
    print(f"{len(lines)} lines from {clock(lines[0][0] / 1e9)} to {clock(lines[-1][0] / 1e9)}{capped}\n")
    shapes, first, example = Counter(), {}, {}
    for ts, host, unit, text in lines:
        key = (host, unit, shape(text))
        shapes[key] += 1
        first.setdefault(key, ts)
        example[key] = text
    print("Most frequent:")
    for key, count in shapes.most_common(args.top):
        print(f"  {count:>5}x since {clock(first[key] / 1e9)} [{key[0]} {key[1]}] {example[key][:300]}")
    print(f"\nLast {min(args.tail, len(lines))}:")
    for ts, host, unit, text in lines[-args.tail:]:
        print(f"  {clock(ts / 1e9)} [{host} {unit}] {text[:400]}")


def cmd_units(args):
    """List unit names that sent logs, for finding the right filter."""
    end = time.time()
    data = get(f"{LOKI}/api/v1/series", {
        "match[]": f'{{job="systemd-journal", host=~{json.dumps(args.host)}}}',
        "start": int((end - args.since) * 1e9), "end": int(end * 1e9)})
    print("\n".join(sorted({s.get("unit", "") for s in data} - {""})))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("snapshot", help="run the standard checks").set_defaults(run=cmd_snapshot)
    p = sub.add_parser("query", help="instant PromQL")
    p.add_argument("expression")
    p.add_argument("--at", type=moment)
    p.add_argument("--limit", type=int, default=50)
    p.set_defaults(run=cmd_query)
    p = sub.add_parser("range", help="PromQL over time, summarized")
    p.add_argument("expression")
    p.add_argument("--since", type=seconds, default=21600, help="length of the window")
    p.add_argument("--until", type=moment, help="end of the window; default now")
    p.add_argument("--limit", type=int, default=20)
    p.set_defaults(run=cmd_range)
    p = sub.add_parser("logs", help="journal lines from Loki, grouped")
    p.add_argument("--host", default="")
    p.add_argument("--unit", default="", help="regular expression, such as docker-.* or caddy.service")
    p.add_argument("--match", default="", help="regular expression, ignoring case")
    p.add_argument("--errors", action="store_true", help="priority error and above")
    p.add_argument("--since", type=seconds, default=3600)
    p.add_argument("--until", type=moment)
    p.add_argument("--top", type=int, default=12)
    p.add_argument("--tail", type=int, default=15)
    p.add_argument("--query", help="raw LogQL instead of the filters")
    p.set_defaults(run=cmd_logs)
    p = sub.add_parser("units", help="list units that logged on a host")
    p.add_argument("--host", required=True)
    p.add_argument("--since", type=seconds, default=86400)
    p.set_defaults(run=cmd_units)
    args = parser.parse_args()
    try:
        args.run(args)
    except RuntimeError as e:
        die(str(e))


if __name__ == "__main__":
    main()
