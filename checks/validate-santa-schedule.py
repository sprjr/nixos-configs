#!/usr/bin/env python3
"""Validate the Santa Tracker schedule invariants.

Run from the repo root:
    python3 checks/validate-santa-schedule.py
"""

import json
import math
import sys
from pathlib import Path


def haversine_km(lat1, lon1, lat2, lon2):
    R = 6371.0
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    dphi = math.radians(lat2 - lat1)
    dlambda = math.radians(lon2 - lon1)
    a = (
        math.sin(dphi / 2) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(dlambda / 2) ** 2
    )
    return 2 * R * math.asin(math.sqrt(a))


def parse_utc(ts):
    from datetime import datetime, timezone

    return datetime.fromisoformat(ts.replace("Z", "+00:00"))


def main():
    schedule_path = Path(__file__).parent.parent / "nixos" / "modules" / "homelab" / "santa-tracker" / "schedule.json"
    if not schedule_path.exists():
        print(f"ERROR: schedule not found at {schedule_path}", file=sys.stderr)
        return 1

    with schedule_path.open() as f:
        schedule = json.load(f)

    if not isinstance(schedule, list) or len(schedule) == 0:
        print("ERROR: schedule must be a non-empty list", file=sys.stderr)
        return 1

    # Utah centroid: Salt Lake City.
    utah_lat, utah_lon = 40.7608, -111.8910
    utah_radius_km = 300

    errors = []
    warnings = []

    # Invariant: timestamps are strictly increasing.
    prev_ts = None
    for i, stop in enumerate(schedule):
        ts = parse_utc(stop["utc"])
        if prev_ts is not None and ts <= prev_ts:
            errors.append(f"stop {i}: timestamp {stop['utc']} is not after previous {prev_ts.isoformat()}")
        prev_ts = ts

    # Invariant: headline bands line up with 20:00 local for their UTC offset,
    # except the held UTC-7 band, which must be >= 04:00 UTC.
    for i, stop in enumerate(schedule):
        if not stop.get("headline"):
            continue
        utc = parse_utc(stop["utc"])
        hour = utc.hour + utc.minute / 60
        for city in stop["cities"]:
            tz = city.get("timezone", "")
            if not tz.startswith("UTC"):
                continue
            sign = 1 if tz[3] == "+" else -1
            offset_h = sign * int(tz[4:])
            # local time = utc hour + offset
            local_hour = (hour + offset_h) % 24
            if offset_h == -7:
                if hour < 4.0:
                    errors.append(
                        f"stop {i}: UTC-7 headline at {stop['utc']} is before 04:00 UTC ( Utah gate )"
                    )
            else:
                # Must be 20:00 local within 5 minutes.
                if not (19.92 <= local_hour <= 20.08 or local_hour >= 19.92 + 24):
                    errors.append(
                        f"stop {i}: headline for {city['name']} ({tz}) local time is {local_hour:.2f}, not 20:00"
                    )

    # Invariant: no authored position before 04:00 UTC is within Utah radius.
    for i, stop in enumerate(schedule):
        utc = parse_utc(stop["utc"])
        if utc.hour + utc.minute / 60 >= 4.0:
            continue
        pos = stop.get("position", {})
        dist = haversine_km(pos["lat"], pos["lon"], utah_lat, utah_lon)
        if dist < utah_radius_km:
            errors.append(
                f"stop {i}: position ({pos['lat']}, {pos['lon']}) at {stop['utc']} is {dist:.0f} km from Utah, inside {utah_radius_km} km radius"
            )

    # Invariant: distance to Utah strictly decreases from first stop in the
    # 03:00-04:00 UTC window through the 04:00 UTC stop.
    approach_stops = [
        (i, stop)
        for i, stop in enumerate(schedule)
        if 3.0 <= parse_utc(stop["utc"]).hour + parse_utc(stop["utc"]).minute / 60 < 4.0
    ]
    arrival_idx = None
    for i, stop in enumerate(schedule):
        if parse_utc(stop["utc"]).hour == 4 and parse_utc(stop["utc"]).minute == 0:
            arrival_idx = i
            break
    if arrival_idx is None:
        errors.append("no 04:00 UTC stop found (Utah arrival)")
    else:
        approach_stops.append((arrival_idx, schedule[arrival_idx]))
        prev_dist = None
        for i, stop in approach_stops:
            pos = stop.get("position", {})
            dist = haversine_km(pos["lat"], pos["lon"], utah_lat, utah_lon)
            if prev_dist is not None and dist >= prev_dist:
                errors.append(
                    f"stop {i}: distance to Utah {dist:.0f} km is not strictly less than previous {prev_dist:.0f} km"
                )
            prev_dist = dist

    # Invariant: no recovery/lateness tag in the 60 min before a viewer's band arrival.
    # We approximate by checking that no stop in the last 60 minutes before any
    # headline band carries a recovery/lateness tag.
    negative_tags = {"late", "behind", "delay", "storm-delay", "catch-up"}
    for i, stop in enumerate(schedule):
        if not stop.get("headline"):
            continue
        arrival = parse_utc(stop["utc"])
        # Look back 60 minutes.
        for j in range(max(0, i - 20), i):
            cand = schedule[j]
            cand_ts = parse_utc(cand["utc"])
            delta = (arrival - cand_ts).total_seconds() / 60
            if delta <= 60 and any(t in (cand.get("tags") or []) for t in negative_tags):
                errors.append(
                    f"stop {j} has negative tag within {delta:.0f} min of headline arrival at stop {i}"
                )

    if errors:
        print("ERRORS:")
        for e in errors:
            print(f"  - {e}")
    if warnings:
        print("WARNINGS:")
        for w in warnings:
            print(f"  - {w}")
    if not errors and not warnings:
        print("OK")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
