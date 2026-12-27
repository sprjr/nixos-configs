#!/usr/bin/env python3
"""Report backup freshness and restore drills. Read-only apart from the drill log. Stdlib only."""

import argparse
import json
import os
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

PROMETHEUS = os.environ.get("PROMETHEUS_URL", "http://shikisha:8443/prometheus").rstrip("/")
DRILLS = Path(os.environ.get("BACKUP_DRILL_LOG", "/opt/data/workspace/backup-drills.json"))
DAY = 86400
MAX_AGE = {"immich-hetzner": 8, "immich-unraid": 8, "authentik": 8, "hermes-local": 2}
DRILL_DAYS = 180


def prometheus(expression):
    token = os.environ.get("GLAP_TOKEN")
    if not token:
        raise RuntimeError("GLAP_TOKEN is not set in this profile")
    url = f"{PROMETHEUS}/api/v1/query?" + urllib.parse.urlencode({"query": expression})
    request = urllib.request.Request(url, headers={"Authorization": f"Bearer {token}"})
    with urllib.request.urlopen(request, timeout=20) as response:
        return json.load(response)["data"]["result"]


def value(expression):
    result = prometheus(expression)
    return float(result[0]["value"][1]) if result else None


def failed(unit):
    return value(f'max(node_systemd_unit_state{{name="{unit}",state="failed"}})') == 1


def aged(name, finished, now):
    if finished is None:
        return "bad", "no completed run on record"
    days = (now - finished) / DAY
    text = f"last completed {time.strftime('%Y-%m-%d %H:%M', time.localtime(finished))} ({days:.1f} days ago)"
    return ("bad" if days > MAX_AGE[name] else "ok"), text


def immich(target, now):
    name = f"immich-{target}"
    age = value("borgmatic_status_age_seconds")
    if age is None:
        return "unknown", "no borgmatic metrics; check borg-status-metrics on shikisha"
    if age > 3600 or value("borgmatic_collector_error") == 1:
        return "unknown", f"status from wopr is {age / 3600:.1f} h old, so newer runs are not visible"
    select = f'{{target="{target}"}}'
    code = value(f"borgmatic_state_code{select}")
    if code is None:
        return "unknown", "target is missing from the status feed"
    if code == 0:
        return "bad", "never run"
    if code == 2:
        return "bad", "last run failed"
    finished = value(f"borgmatic_last_run_finish_timestamp_seconds{select}")
    if code in (3, 4):
        note = "running now" if code == 3 else "waiting to retry after a failure"
        level, text = aged(name, finished, now)
        # The feed may drop the previous finish time while a run is active.
        return ("ok" if finished is None and code == 3 else "warn" if code == 4 else level), f"{note}; {text}"
    level, text = aged(name, finished, now)
    if code == 6:
        return ("bad" if level == "bad" else "unknown"), f"result unknown; {text}"
    if value(f"borgmatic_next_run_timestamp_seconds{select}") is None:
        return "bad", f"no next run is scheduled; {text}"
    return level, text


def authentik(now):
    level, text = aged("authentik", value("max(authentik_backup_last_dump_timestamp_seconds)"), now)
    # The timestamp is written before the off-host copy, so a failed unit can mean a missing copy.
    if failed("authentik-backup.service"):
        return "bad", f"the unit failed, so the copy to the Nextcloud share may be missing; {text}"
    return level, text


def hermes(now):
    if failed("hermes-backup.service"):
        return "bad", "the unit failed"
    fired = value('max(node_systemd_timer_last_trigger_seconds{name="hermes-backup.timer"})')
    level, text = aged("hermes-local", fired, now)
    return level, text.replace("last completed", "last started") + "; same disk as the original"


SETS = {
    "immich-hetzner": ("Immich on wopr, to Hetzner", lambda now: immich("hetzner", now)),
    "immich-unraid": ("Immich on wopr, to Unraid", lambda now: immich("unraid", now)),
    "authentik": ("Authentik database, to the Nextcloud share", authentik),
    "hermes-local": ("Hermes state, local snapshot only", hermes),
}


def load_drills():
    try:
        return json.loads(DRILLS.read_text())
    except FileNotFoundError:
        return []


def drill_note(name, now):
    passed = [d for d in load_drills() if d["set"] == name and d["result"] == "pass"]
    if not passed:
        return True, "restore never tested"
    days = (now - max(d["time"] for d in passed)) / DAY
    return days > DRILL_DAYS, f"restore tested {days:.0f} days ago"


def cmd_status(args):
    now, problems, lines = time.time(), 0, []
    for name, (title, check) in SETS.items():
        try:
            level, text = check(now)
        except (OSError, RuntimeError, ValueError, KeyError) as e:
            level, text = "unknown", f"check failed: {type(e).__name__}: {e}"
        overdue, drill = drill_note(name, now)
        if level != "ok":
            problems += 1
        if level != "ok" or not args.problems_only:
            suffix = f"; {drill}" if not args.problems_only else ""
            lines.append(f"[{level}] {title} ({name}): {text}{suffix}")
    if lines:
        print("\n".join(["Backup problems:"] * args.problems_only + lines))
    if not args.problems_only:
        print("\nThis covers only what the repository defines or measures. "
              "Read references/coverage.md for what has no off-host backup.")
        sys.exit(1 if problems else 0)


def cmd_drill(args):
    drills = load_drills()
    drills.append({"set": args.set, "result": args.result, "time": int(time.time()), "note": args.note})
    DRILLS.parent.mkdir(parents=True, exist_ok=True)
    temporary = DRILLS.with_suffix(".tmp")
    temporary.write_text(json.dumps(drills, indent=2, ensure_ascii=False))
    os.replace(temporary, DRILLS)
    print(f"recorded {args.set}: {args.result}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    # A no-agent cron job runs this file with no arguments and delivers what it prints.
    parser.set_defaults(run=cmd_status, problems_only=True)
    sub = parser.add_subparsers(dest="command")
    p = sub.add_parser("status", help="every backup set, with restore drills")
    p.set_defaults(run=cmd_status, problems_only=False)
    p = sub.add_parser("record-drill", help="log a restore drill the user carried out")
    p.add_argument("set", choices=sorted(SETS))
    p.add_argument("result", choices=("pass", "fail"))
    p.add_argument("--note", default="")
    p.set_defaults(run=cmd_drill)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
