#!/usr/bin/env python3
"""Read unread Miniflux entries and save picks to linkding. Stdlib only."""

import argparse
import html
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

MINIFLUX = os.environ.get("MINIFLUX_URL", "http://shikisha:8989").rstrip("/")
LINKDING = os.environ.get("LINKDING_URL", "https://ld.rawliyosh.com").rstrip("/")
STATE = Path(os.environ.get("DIGEST_STATE", "/opt/data/workspace/reading-digest.json"))


def die(message, code=1):
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(code)


def call(method, url, headers, payload=None):
    request = urllib.request.Request(
        url, method=method, data=None if payload is None else json.dumps(payload).encode(),
        headers={"Accept": "application/json", "Content-Type": "application/json",
                 "User-Agent": "hermes-reading-digest", **headers})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            body = response.read()
            return json.loads(body) if body else None
    except urllib.error.HTTPError as e:
        die(f"{method} {url.split('?')[0]}: HTTP {e.code} {e.read().decode(errors='replace')[:300]}")
    except (OSError, ValueError) as e:
        die(f"{url.split('?')[0]}: {e}")


def miniflux(method, path, params=None, payload=None):
    key = os.environ.get("RSS_API_KEY") or die("RSS_API_KEY is not set in this profile")
    query = f"?{urllib.parse.urlencode(params)}" if params else ""
    return call(method, f"{MINIFLUX}/v1/{path}{query}", {"X-Auth-Token": key}, payload)


def linkding(method, path, params=None, payload=None):
    key = os.environ.get("LD_API_KEY") or die("LD_API_KEY is not set in this profile")
    query = f"?{urllib.parse.urlencode(params)}" if params else ""
    return call(method, f"{LINKDING}/api/{path}{query}", {"Authorization": f"Token {key}"}, payload)


def plain(content, limit):
    content = re.sub(r"(?is)<(script|style|figure|svg)\b.*?</\1>", " ", content)
    text = html.unescape(re.sub(r"<[^>]+>", " ", content))
    text = re.sub(r"\s+", " ", text).strip()
    return text if len(text) <= limit else text[:limit].rsplit(" ", 1)[0] + "…"


def last_seen():
    try:
        return json.loads(STATE.read_text())["last_entry_id"]
    except (FileNotFoundError, KeyError, ValueError):
        return 0


def cmd_fetch(args):
    params = {"status": "unread", "order": "id", "direction": "desc", "limit": args.limit,
              "globally_visible": "true", "after": int(time.time() - args.hours * 3600)}
    if args.new and last_seen():
        del params["after"]
        params["after_entry_id"] = last_seen()
    if args.search:
        params["search"] = args.search
    if args.category:
        found = {c["title"].casefold(): c["id"] for c in miniflux("GET", "categories")}
        params["category_id"] = found.get(args.category.casefold()) or die(
            f"no category {args.category!r}; have: {', '.join(sorted(found))}")
    data = miniflux("GET", "entries", params)
    entries = data["entries"] or []
    for e in entries:
        feed = e.get("feed") or {}
        print(json.dumps({
            "id": e["id"], "title": e["title"], "feed": feed.get("title"),
            "category": (feed.get("category") or {}).get("title"), "published": e["published_at"][:16],
            "minutes": e["reading_time"], "starred": e["starred"], "url": e["url"],
            "excerpt": plain(e["content"], args.excerpt),
        }, ensure_ascii=False))
    print(json.dumps({"shown": len(entries), "matching": data["total"],
                      "highest_id": max((e["id"] for e in entries), default=last_seen())}))


def cmd_read(args):
    entry = miniflux("GET", f"entries/{args.id}")
    content = entry["content"]
    if args.full:
        content = miniflux("GET", f"entries/{args.id}/fetch-content")["content"]
    print(json.dumps({"id": entry["id"], "title": entry["title"], "url": entry["url"], "author": entry["author"],
                      "text": plain(content, args.chars)}, ensure_ascii=False, indent=2))


def cmd_save(args):
    entry = miniflux("GET", f"entries/{args.id}")
    # Creating an existing address would silently overwrite its title and tags.
    existing = linkding("GET", "bookmarks/check/", {"url": entry["url"]})["bookmark"]
    if existing:
        print(json.dumps({"saved": False, "reason": "already in linkding", "url": entry["url"],
                          "tags": existing.get("tag_names")}))
        return
    tags = [t for t in re.split(r"[,\s]+", args.tags) if t]
    bookmark = linkding("POST", "bookmarks/", payload={
        "url": entry["url"], "title": entry["title"], "notes": args.note,
        "unread": True, "shared": False, "tag_names": tags})
    print(json.dumps({"saved": True, "id": bookmark["id"], "url": bookmark["url"], "tags": bookmark["tag_names"]}))


def cmd_tags(args):
    names, offset = [], 0
    while True:
        page = linkding("GET", "tags/", {"limit": 500, "offset": offset})
        names += [t["name"] for t in page["results"]]
        offset += 500
        if not page["next"]:
            break
    print(" ".join(sorted(names)))


def cmd_mark_read(args):
    miniflux("PUT", "entries", payload={"entry_ids": args.ids, "status": "read"})
    print(f"marked {len(args.ids)} read")


def cmd_seen(args):
    STATE.parent.mkdir(parents=True, exist_ok=True)
    temporary = STATE.with_suffix(".tmp")
    temporary.write_text(json.dumps({"last_entry_id": max(args.id, last_seen())}))
    os.replace(temporary, STATE)
    print(f"next --new starts after {max(args.id, last_seen())}")


def cmd_feeds(args):
    counters = miniflux("GET", "feeds/counters")["unreads"] or {}
    for feed in sorted(miniflux("GET", "feeds"), key=lambda f: -counters.get(str(f["id"]), 0)):
        error = feed.get("parsing_error_message")
        if args.broken and not error:
            continue
        print(f"{counters.get(str(feed['id']), 0):>5} unread  [{feed['category']['title']}] {feed['title']}"
              + (f"  ERROR: {error}" if error else ""))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("fetch", help="unread entries, newest first; one JSON object per line")
    p.add_argument("--hours", type=int, default=24)
    p.add_argument("--new", action="store_true", help="only entries after the last one marked seen")
    p.add_argument("--category")
    p.add_argument("--search")
    p.add_argument("--limit", type=int, default=80)
    p.add_argument("--excerpt", type=int, default=280, help="characters")
    p.set_defaults(run=cmd_fetch)
    p = sub.add_parser("read", help="one entry's text")
    p.add_argument("id", type=int)
    p.add_argument("--full", action="store_true", help="fetch the page behind a short feed entry")
    p.add_argument("--chars", type=int, default=8000)
    p.set_defaults(run=cmd_read)
    p = sub.add_parser("save", help="save an entry to linkding as unread")
    p.add_argument("id", type=int)
    p.add_argument("--tags", default="")
    p.add_argument("--note", default="")
    p.set_defaults(run=cmd_save)
    sub.add_parser("tags", help="linkding tags in use").set_defaults(run=cmd_tags)
    p = sub.add_parser("mark-read", help="mark entries read in Miniflux")
    p.add_argument("ids", type=int, nargs="+")
    p.set_defaults(run=cmd_mark_read)
    p = sub.add_parser("seen", help="remember how far the digest got")
    p.add_argument("id", type=int)
    p.set_defaults(run=cmd_seen)
    p = sub.add_parser("feeds", help="feeds with unread counts and errors")
    p.add_argument("--broken", action="store_true")
    p.set_defaults(run=cmd_feeds)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
