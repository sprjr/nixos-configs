{
  config,
  pkgs,
  lib,
  osConfig ? { },
  ...
}:

with lib;

# status-center: one read-only health snapshot for the control center, the waybar
# indicator, and anything else that wants a single answer to "is anything wrong".
let
  cfg = config.patrick.home.hyprland;

  promUrl = "http://100.92.80.240:8443/prometheus";
  promTokenFile = config.sops.secrets."glap/env-file".path;
  borgUrl = "http://100.92.80.240:8095";

  statusCenter = pkgs.writers.writePython3Bin "status-center" {
    flakeIgnore = [ "E501" ];
  } ''
    # Aggregate homelab health into one JSON object.
    # Sources: Prometheus (fleet comin state, disk pressure, failed units, probes)
    # and the borg-status JSON feed on shikisha.
    # Prints {"generated", "severity", "counts", "checks": [...], "detail"}.
    # severity: ok | warn | bad -- the worst individual check wins.
    import argparse
    import html
    import json
    import os
    import time
    import urllib.error
    import urllib.parse
    import urllib.request

    URL = "${promUrl}"
    TOKEN_FILE = "${promTokenFile}"
    BORG_URL = "${borgUrl}"
    TIMEOUT = 4
    CACHE = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "status-center.json")

    RANK = {"ok": 0, "warn": 1, "bad": 2}


    def severity(*values):
        return max(values, key=lambda v: RANK[v], default="ok")


    def read_token(path):
        try:
            with open(path) as f:
                text = f.read()
        except OSError:
            return ""
        if "GLAP_TOKEN=" in text:
            for line in text.splitlines():
                key, sep, value = line.partition("=")
                if sep and key.strip() == "GLAP_TOKEN":
                    return value.strip()
        return text.strip()


    def query(expr, token):
        qs = urllib.parse.urlencode({"query": expr})
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        req = urllib.request.Request(f"{URL}/api/v1/query?{qs}", headers=headers)
        with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
            body = json.load(r)
        if body.get("status") != "success":
            raise ValueError(body.get("error") or "query failed")
        return body["data"]["result"]


    def host(sample):
        return sample["metric"].get("instance", "").rsplit(":", 1)[0]


    def value(sample):
        return float(sample["value"][1])


    def fleet_section(token):
        checks = []
        try:
            samples = query("comin_sync_state", token)
        except (OSError, ValueError, urllib.error.URLError) as e:
            return None, [{"kind": "fleet", "severity": "warn", "name": "fleet", "text": f"state unavailable: {e}"}]
        label = {2: "in sync", 1: "pending", 0: "failed"}
        for s in samples:
            st = int(value(s))
            sev = "ok" if st == 2 else ("bad" if st == 0 else "warn")
            name = s["metric"].get("host") or host(s)
            checks.append({"kind": "fleet", "severity": sev, "name": name, "text": label.get(st, "unknown")})
        return {"ok": True, "total": len(checks)}, checks


    def storage_section(token):
        expr = '(node_filesystem_avail_bytes{fstype!~"tmpfs|overlay|squashfs|ramfs|devtmpfs"} / node_filesystem_size_bytes{fstype!~"tmpfs|overlay|squashfs|ramfs|devtmpfs"}) < 0.2'
        checks = []
        for s in query(expr, token):
            free = value(s)
            sev = "bad" if free < 0.05 else ("warn" if free < 0.15 else "ok")
            mount = s["metric"].get("mountpoint", "?")
            checks.append({"kind": "storage", "severity": sev, "name": f"{host(s)}:{mount}", "text": f"{free * 100:.0f}% free"})
        return checks


    def unit_section(token):
        checks = []
        for s in query('node_systemd_units{state="failed"} > 0', token):
            n = int(value(s))
            noun = "unit" if n == 1 else "units"
            checks.append({"kind": "units", "severity": "bad" if n >= 3 else "warn", "name": host(s), "text": f"{n} failed {noun}"})
        return checks


    def probe_section(token):
        checks = []
        for s in query("probe_success == 0", token):
            name = s["metric"].get("instance") or s["metric"].get("job", "probe")
            checks.append({"kind": "probe", "severity": "bad", "name": name, "text": "probe failing"})
        return checks


    def backup_section():
        try:
            with urllib.request.urlopen(f"{BORG_URL}/status.json", timeout=TIMEOUT) as r:
                feed = json.load(r)
        except (OSError, ValueError, urllib.error.URLError) as e:
            return [{"kind": "backup", "severity": "warn", "name": "borg", "text": f"feed unavailable: {e}"}]
        checks = []
        stale = feed.get("stale") or bool(feed.get("error"))
        for t in feed.get("targets", []):
            state = t.get("state", "unknown")
            if state == "failed":
                sev, text = "bad", t.get("result") or "failed"
            elif state == "retrying":
                sev = "warn"
                text = f"retry {t.get('attempt') or 0}/{t.get('max_attempts') or '?'}"
                if t.get("retry_at"):
                    text += f" next {time.strftime('%H:%M', time.localtime(t['retry_at']))}"
            elif state == "running":
                sev = "ok"
                text = t.get("phase", "running")
                if t.get("percent") is not None:
                    text += f" {t['percent']:.0f}%"
                if t.get("eta"):
                    text += f" {t['eta'] // 60}m left"
            elif state == "never":
                sev, text = "warn", "never run"
            else:
                sev, text = "ok", t.get("badge", "ok")
            if stale:
                sev = severity(sev, "warn")
            checks.append({"kind": "backup", "severity": sev, "name": t.get("name", "?"), "text": text})
        if not checks:
            checks.append({"kind": "backup", "severity": "warn", "name": "borg", "text": "no targets reported"})
        return checks


    def collect():
        token = read_token(TOKEN_FILE)
        checks = []
        detail = ""
        fleet, fleet_checks = fleet_section(token)
        checks.extend(fleet_checks)
        for fn in (storage_section, unit_section, probe_section):
            try:
                checks.extend(fn(token))
            except (OSError, ValueError, KeyError, IndexError, urllib.error.URLError) as e:
                detail = f"{fn.__name__}: {e}"
                checks.append({"kind": "source", "severity": "warn", "name": fn.__name__.split("_")[0], "text": f"query failed: {e}"})
        checks.extend(backup_section())
        counts = {k: sum(1 for c in checks if c["severity"] == k) for k in ("bad", "warn", "ok")}
        return {
            "generated": int(time.time()),
            "severity": severity(*[c["severity"] for c in checks]),
            "counts": counts,
            "checks": checks,
            "fleet": fleet,
            "detail": detail,
        }


    def waybar(data):
        bad, warn = data["counts"]["bad"], data["counts"]["warn"]
        sev = data["severity"]
        icon = {"ok": "\U000f012c", "warn": "\U000f0026", "bad": "\U000f0159"}[sev]
        text = icon if sev == "ok" else f"{icon} {bad + warn}"
        lines = []
        for kind, title in (("fleet", "Fleet"), ("backup", "Backups"), ("storage", "Disk"), ("units", "Units"), ("probe", "Probes"), ("source", "Sources")):
            rows = [c for c in data["checks"] if c["kind"] == kind and c["severity"] != "ok"]
            if rows:
                lines.append(f"<b>{title}</b>")
                lines.extend(f"  {html.escape(c['name'])}: {html.escape(c['text'])}" for c in rows)
        if not lines:
            lines = ["All checks passed"]
        return {"text": text, "class": sev, "tooltip": "\n".join(lines)}


    def main():
        parser = argparse.ArgumentParser(description="Aggregate homelab health as JSON")
        parser.add_argument("--waybar", action="store_true", help="print a waybar custom-module object")
        parser.add_argument("--cache", type=int, default=30, help="reuse a snapshot younger than this many seconds (0 disables)")
        parser.add_argument("--refresh", action="store_true", help="ignore the cached snapshot")
        args = parser.parse_args()
        data = None
        if args.cache and not args.refresh:
            try:
                if time.time() - os.path.getmtime(CACHE) < args.cache:
                    with open(CACHE) as f:
                        data = json.load(f)
            except (OSError, ValueError):
                data = None
        if data is None:
            try:
                data = collect()
            except Exception as e:  # never break the bar on an unexpected backend response
                data = {"generated": int(time.time()), "severity": "bad", "counts": {"bad": 1, "warn": 0, "ok": 0}, "checks": [{"kind": "source", "severity": "bad", "name": "status-center", "text": str(e)}], "fleet": None, "detail": str(e)}
            try:
                with open(CACHE + ".tmp", "w") as f:
                    json.dump(data, f)
                os.replace(CACHE + ".tmp", CACHE)
            except OSError:
                pass
        print(json.dumps(waybar(data) if args.waybar else data, ensure_ascii=False))


    if __name__ == "__main__":
        main()
  '';
in
{
  config = mkIf (cfg.enable && cfg.shell == "native") {
    home.packages = [ statusCenter ];
  };
}
