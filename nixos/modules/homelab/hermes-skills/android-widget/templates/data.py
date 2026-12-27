#!/usr/bin/env python3
"""Publish the data document for the EXAMPLE widget."""

import json
import os
import time
import urllib.parse
import urllib.request
from pathlib import Path

OUT = Path("/opt/data/nightshift-site/widget-data/example.json")


def collect():
    url = os.environ["PROMETHEUS_URL"] + "/api/v1/query?" + urllib.parse.urlencode(
        {"query": 'max by (instance) (up{job=~"node.*"})'})
    request = urllib.request.Request(url, headers={"Authorization": "Bearer " + os.environ["GLAP_TOKEN"]})
    with urllib.request.urlopen(request, timeout=20) as response:
        results = json.load(response)["data"]["result"]
    down = sorted(r["metric"].get("instance", "?") for r in results if r["value"][1] == "0")
    return {
        "title": "Hosts",
        "big": "All up" if not down else f"{len(down)} down",
        "tone": "bad" if down else "ok",
        "caption": f"{len(results)} monitored",
        "rows": [{"label": name, "value": "down", "tone": "bad"} for name in down[:8]],
        "updated": int(time.time()),
        "stale_minutes": 90,
    }


def publish(document):
    OUT.parent.mkdir(parents=True, exist_ok=True)
    temporary = OUT.with_suffix(".tmp")
    temporary.write_text(json.dumps(document, ensure_ascii=False))
    temporary.chmod(0o644)
    os.replace(temporary, OUT)


if __name__ == "__main__":
    # Prints nothing on success, so a no-agent cron job stays silent.
    publish(collect())
