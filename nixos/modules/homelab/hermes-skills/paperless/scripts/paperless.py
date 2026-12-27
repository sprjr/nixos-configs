#!/usr/bin/env python3
"""Search, read, file and upload Paperless-ngx documents. It cannot delete. Stdlib only."""

import argparse
import json
import mimetypes
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

BASE = os.environ.get("PAPERLESS_URL", "http://shikisha:28981").rstrip("/")
# Paperless refuses requests whose Host is not its public name.
HOST = os.environ.get("PAPERLESS_HOST", "paperless.rawliyosh.com")
PUBLIC = f"https://{HOST}"
DOWNLOADS = Path(os.environ.get("HERMES_HOME", "/opt/data")) / "cache/documents"
KINDS = {"tag": "tags", "correspondent": "correspondents", "type": "document_types"}


def die(message, code=1):
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(code)


def request(method, path, params=None, body=None, content_type="application/json"):
    token = os.environ.get("PAPERLESS_TOKEN") or die("PAPERLESS_TOKEN is not set in this profile")
    url = f"{BASE}/api/{path}" + (f"?{urllib.parse.urlencode(params)}" if params else "")
    call = urllib.request.Request(url, data=body, method=method, headers={
        "Authorization": f"Token {token}", "Host": HOST, "Accept": "application/json; version=10"})
    if body is not None:
        call.add_header("Content-Type", content_type)
    try:
        return urllib.request.urlopen(call, timeout=60)
    except urllib.error.HTTPError as e:
        die(f"{method} {path}: HTTP {e.code} {e.read().decode(errors='replace')[:400]}")
    except OSError as e:
        die(f"{BASE}: {e}")


def api(method, path, params=None, payload=None):
    body = None if payload is None else json.dumps(payload).encode()
    with request(method, path, params, body) as response:
        return json.load(response)


def everything(path):
    items, page = [], 1
    while True:
        data = api("GET", path, {"page": page, "page_size": 100})
        items += data["results"]
        if not data.get("next"):
            return items
        page += 1


def names(kind):
    return {item["id"]: item["name"] for item in everything(f"{KINDS[kind]}/")}


def resolve(kind, name, create=False):
    matches = {i: n for i, n in names(kind).items() if n.casefold() == name.casefold()}
    if matches:
        return next(iter(matches))
    if create:
        return api("POST", f"{KINDS[kind]}/", payload={"name": name})["id"]
    die(f"no {kind} named {name!r}; see: list {kind}, or pass --create-missing if the user wants a new one")


def describe(document, lookup):
    return {
        "id": document["id"],
        "title": document["title"],
        "created": document["created"][:10],
        "correspondent": lookup["correspondent"].get(document["correspondent"]),
        "type": lookup["type"].get(document["document_type"]),
        "tags": [lookup["tag"].get(t, t) for t in document["tags"]],
        "asn": document.get("archive_serial_number"),
        "url": f"{PUBLIC}/documents/{document['id']}/details",
    }


def cmd_search(args):
    params = {"page_size": args.limit, "ordering": "-created"}
    if args.query:
        params["query"] = args.query
        del params["ordering"]
    if args.inbox:
        params["is_in_inbox"] = "true"
    if args.tag:
        params["tags__id__all"] = ",".join(str(resolve("tag", t)) for t in args.tag)
    if args.correspondent:
        params["correspondent__id"] = resolve("correspondent", args.correspondent)
    if args.type:
        params["document_type__id"] = resolve("type", args.type)
    if args.after:
        params["created__gte"] = args.after
    if args.before:
        params["created__lte"] = args.before
    data = api("GET", "documents/", params)
    lookup = {kind: names(kind) for kind in KINDS}
    for document in data["results"]:
        item = describe(document, lookup)
        hit = document.get("__search_hit__") or {}
        if args.excerpt and hit.get("highlights"):
            item["excerpt"] = re.sub(r"<[^>]+>", "", hit["highlights"])[:300]
        print(json.dumps(item, ensure_ascii=False))
    print(f"({len(data['results'])} of {data['count']})", file=sys.stderr)


def cmd_show(args):
    document = api("GET", f"documents/{args.id}/")
    item = describe(document, {kind: names(kind) for kind in KINDS})
    if args.content:
        content = document.get("content") or ""
        item["content"] = content[args.offset:args.offset + args.chars]
        item["content_length"] = len(content)
    print(json.dumps(item, ensure_ascii=False, indent=2))


def cmd_download(args):
    with request("GET", f"documents/{args.id}/download/", {"original": "true"} if args.original else None) as response:
        name = response.headers.get_filename() or f"document-{args.id}.pdf"
        name = re.sub(r"[^\w.() -]", "_", Path(name).name)
        DOWNLOADS.mkdir(parents=True, exist_ok=True)
        path = DOWNLOADS / f"{args.id}-{name}"
        path.write_bytes(response.read())
    print(path)


def cmd_list(args):
    for item in sorted(everything(f"{KINDS[args.kind]}/"), key=lambda i: i["name"].casefold()):
        print(f"{item.get('document_count', 0):>5}  {item['name']}")


def cmd_update(args):
    before = api("GET", f"documents/{args.id}/")
    change = {}
    if args.title:
        change["title"] = args.title
    if args.created:
        change["created"] = args.created
    if args.correspondent:
        change["correspondent"] = resolve("correspondent", args.correspondent, args.create_missing)
    if args.type:
        change["document_type"] = resolve("type", args.type, args.create_missing)
    if args.add_tag or args.remove_tag:
        tags = set(before["tags"])
        tags |= {resolve("tag", t, args.create_missing) for t in args.add_tag}
        tags -= {resolve("tag", t) for t in args.remove_tag}
        change["tags"] = sorted(tags)
    if not change:
        die("nothing to change")
    after = api("PATCH", f"documents/{args.id}/", payload=change)
    lookup = {kind: names(kind) for kind in KINDS}
    print(json.dumps({"before": describe(before, lookup), "after": describe(after, lookup)},
                     ensure_ascii=False, indent=2))


def cmd_upload(args):
    path = Path(args.file)
    if not path.is_file():
        die(f"no such file: {path}")
    fields = [("title", args.title)] if args.title else []
    if args.created:
        fields.append(("created", args.created))
    if args.correspondent:
        fields.append(("correspondent", resolve("correspondent", args.correspondent)))
    if args.type:
        fields.append(("document_type", resolve("type", args.type)))
    fields += [("tags", resolve("tag", t)) for t in args.tag]

    boundary = uuid.uuid4().hex
    body = b"".join(
        f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode() for k, v in fields)
    filename = path.name.replace('"', "_").replace("\r", "_").replace("\n", "_")
    kind = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
    body += (f'--{boundary}\r\nContent-Disposition: form-data; name="document"; filename="{filename}"\r\n'
             f"Content-Type: {kind}\r\n\r\n").encode() + path.read_bytes() + f"\r\n--{boundary}--\r\n".encode()
    with request("POST", "documents/post_document/", body=body,
                 content_type=f"multipart/form-data; boundary={boundary}") as response:
        task_id = json.load(response)

    deadline = time.time() + args.wait
    while time.time() < deadline:
        tasks = api("GET", "tasks/", {"task_id": task_id})["results"]
        status = tasks[0]["status"] if tasks else "pending"
        if status == "success":
            ids = tasks[0].get("related_document_ids") or []
            print(json.dumps({"status": status, "document_ids": ids,
                              "url": f"{PUBLIC}/documents/{ids[0]}/details" if ids else None}))
            return
        if status in ("failure", "revoked"):
            die(f"Paperless did not accept the file: {json.dumps(tasks[0].get('result_data'))}")
        time.sleep(3)
    print(json.dumps({"status": "still processing", "task_id": task_id}))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("search", help="find documents; prints one JSON object per line")
    p.add_argument("query", nargs="?", default="", help="full-text query")
    p.add_argument("--inbox", action="store_true")
    p.add_argument("--tag", action="append", default=[])
    p.add_argument("--correspondent")
    p.add_argument("--type")
    p.add_argument("--after", metavar="YYYY-MM-DD")
    p.add_argument("--before", metavar="YYYY-MM-DD")
    p.add_argument("--excerpt", action="store_true", help="include the matching text")
    p.add_argument("--limit", type=int, default=15)
    p.set_defaults(run=cmd_search)
    p = sub.add_parser("show", help="one document's details")
    p.add_argument("id", type=int)
    p.add_argument("--content", action="store_true", help="include the document text")
    p.add_argument("--chars", type=int, default=6000)
    p.add_argument("--offset", type=int, default=0)
    p.set_defaults(run=cmd_show)
    p = sub.add_parser("download", help="save a document and print its path")
    p.add_argument("id", type=int)
    p.add_argument("--original", action="store_true")
    p.set_defaults(run=cmd_download)
    p = sub.add_parser("list", help="names in use, with document counts")
    p.add_argument("kind", choices=sorted(KINDS))
    p.set_defaults(run=cmd_list)
    p = sub.add_parser("update", help="change one document's details; prints before and after")
    p.add_argument("id", type=int)
    p.add_argument("--title")
    p.add_argument("--created", metavar="YYYY-MM-DD")
    p.add_argument("--correspondent")
    p.add_argument("--type")
    p.add_argument("--add-tag", action="append", default=[])
    p.add_argument("--remove-tag", action="append", default=[])
    p.add_argument("--create-missing", action="store_true")
    p.set_defaults(run=cmd_update)
    p = sub.add_parser("upload", help="add a file and wait for it to be processed")
    p.add_argument("file")
    p.add_argument("--title")
    p.add_argument("--created", metavar="YYYY-MM-DD")
    p.add_argument("--correspondent")
    p.add_argument("--type")
    p.add_argument("--tag", action="append", default=[])
    p.add_argument("--wait", type=int, default=180, help="seconds")
    p.set_defaults(run=cmd_upload)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
