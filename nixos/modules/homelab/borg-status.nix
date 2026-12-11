{
  config,
  pkgs,
  lib,
  ...
}:

let
  port = 8095;
  stateDir = "/var/lib/borg-status";
  wwwDir = "${stateDir}/www";
  promDir = "/var/lib/prometheus-node-exporter/textfile";

  # Rough size of one full archive: Immich Server Stats, 2026-11-27 (2.79 TiB)
  expectedBytes = 3067589649612;

  woprKnownHosts = pkgs.writeText "wopr-known-hosts" ''
    wopr ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIO14NPurz8+cyrYPcSR3Lw2/ldeSogC64G3MT7T7Qifx
  '';

  render = pkgs.writeScript "borg-status-render.py" ''
    #!${pkgs.python3}/bin/python3
    import html, json, os, re, sys, time
    from datetime import datetime

    RAW, ERR, STATE, OUT = sys.argv[1:5]
    EXPECTED = int(sys.argv[5])
    TARGETS = ["hetzner", "unraid"]
    LOG_PHASES = [
        ("Running consistency checks", "verifying"),
        ("Compacting", "compacting"),
        ("Pruning", "pruning"),
        ("Creating archive", "uploading"),
    ]
    PHASE_EVENTS = [
        ("Creating archive", "uploading"),
        ("Pruning archives", "pruning"),
        ("Compacting segments", "compacting"),
        ("Running consistency checks", "checking"),
        ("Remote: Starting repository check", "checking repository (server-side)"),
        ("Finished full repository check", "checking"),
        ("Starting archive consistency check", "checking"),
        ("Starting cryptographic data integrity verification", "verifying data"),
    ]


    def read(path):
        try:
            with open(path) as f:
                return f.read()
        except OSError:
            return ""


    def sections(text):
        out, cur = {}, None
        for line in text.splitlines():
            m = re.fullmatch(r"\[(.+)\]", line)
            if m:
                cur = m.group(1)
                out[cur] = []
            elif cur:
                out[cur].append(line)
        return out


    def props(lines):
        return dict(l.split("=", 1) for l in lines if "=" in l)


    def num(v):
        try:
            n = int(v)
        except (TypeError, ValueError):
            return None
        return None if n >= 2**63 else n


    def stamp(v):
        v = (v or "").strip()
        return int(v[1:].split(".")[0]) if v.startswith("@") else None


    def size(n):
        if n is None:
            return "n/a"
        for unit in ["B", "KiB", "MiB", "GiB", "TiB"]:
            if abs(n) < 1024 or unit == "TiB":
                return f"{n:.1f} {unit}" if unit != "B" else f"{n} B"
            n /= 1024


    def when(t, now):
        if t is None:
            return "n/a"
        local = time.strftime("%a %Y-%m-%d %H:%M", time.localtime(t))
        delta = int(t - now)
        ago = abs(delta)
        span = f"{ago // 86400}d {ago % 86400 // 3600}h" if ago >= 86400 else f"{ago // 3600}h {ago % 3600 // 60}m"
        return f"{local} ({'in ' + span if delta > 0 else span + ' ago'})"


    def duration(s):
        s = int(s)
        return f"{s // 86400}d {s % 86400 // 3600}h {s % 3600 // 60}m"


    def scrub(line):
        return re.sub(r'("topic"\s*:\s*")[^"]*(")', r"\1<redacted>\2", line)


    def phase_from_log(log):
        for line in reversed(log):
            for needle, name in LOG_PHASES:
                if needle in line:
                    return name
        return "starting"


    def log_time(line):
        m = re.match(r"(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:[+-]\d{2}:\d{2})?)", line.strip())
        if not m:
            return None
        try:
            return int(datetime.fromisoformat(m.group(1)).timestamp())
        except ValueError:
            return None


    def journal_finish(log):
        for line in reversed(log):
            if re.search(r"Finished borgmatic@[\w-]+\.service", line):
                t = log_time(line)
                if t is not None:
                    return t
        for line in reversed(log):
            t = log_time(line)
            if t is not None:
                return t
        return None


    def journal_result(log):
        bad = ("Exiting due to TERM signal", "returned non-zero exit status", "Error running", "Backup failed")
        for line in reversed(log):
            for m in bad:
                if m in line:
                    return False
            if "Successfully ran configuration file" in line:
                return True
        return None


    def parse_events(lines):
        events = []
        for line in lines:
            line = line.strip()
            if not line:
                continue
            m = re.match(r"^(\d+)(?:\.\d+)?\s+(?:(?:\S+\s+)?borgmatic\[\d+\]:\s+)?(.*)$", line)
            if m:
                events.append((int(m.group(1)), m.group(2).strip()))
        return events


    def phase_from_events(events):
        if not events:
            return None
        _, msg = events[-1]
        for needle, name in PHASE_EVENTS:
            if needle in msg:
                return name
        if "Error running actions" in msg or "Retrying..." in msg or "Sleeping" in msg:
            return "retry wait"
        return None


    def latest_segment(events):
        for ts, msg in reversed(events):
            for needle, name in PHASE_EVENTS:
                if needle in msg:
                    return ts, name
        return None, None


    def find_attempt(events):
        attempt = 0
        max_attempts = None
        for ts, msg in events:
            m = re.search(r"Retrying\.\.\. attempt (\d+)/(\d+)", msg)
            if m:
                attempt = int(m.group(1))
                max_attempts = int(m.group(2))
        return attempt, max_attempts


    def find_retry_sleep(events):
        if not events:
            return None, None
        ts, msg = events[-1]
        m = re.search(r"Sleeping (\d+)s before next retry", msg)
        if m:
            return ts, int(m.group(1))
        return None, None


    def failed_attempt_duration(events):
        error_ts = None
        for ts, msg in events:
            if "Error running actions" in msg:
                error_ts = ts
                break
        if error_ts is None:
            return None
        start_ts = None
        for ts, msg in reversed(events):
            if ts >= error_ts:
                continue
            m = re.search(r"Retrying\.\.\. attempt (\d+)/(\d+)", msg)
            if m:
                start_ts = ts
                break
        if start_ts is None:
            for ts, _ in events:
                start_ts = ts
                break
        if start_ts is None:
            return None
        return error_ts - start_ts


    raw = read(RAW)
    err = read(ERR).strip()
    sec = sections(raw)
    now = int(time.time())
    collected = num((sec.get("time") or [None])[0])
    try:
        prev = json.loads(read(STATE) or "{}")
    except json.JSONDecodeError:
        prev = {}
    state = {}
    cards = []
    summary = []

    for t in TARGETS:
        u = props(sec.get(f"unit {t}", []))
        tm = props(sec.get(f"timer {t}", []))
        log = sec.get(f"log {t}", [])
        events = parse_events(sec.get(f"events {t}", []))
        active = u.get("ActiveState", "unknown")
        running = active in ("activating", "active", "deactivating")
        start = stamp(u.get("ExecMainStartTimestamp"))
        egress = num(u.get("IPEgressBytes"))
        ingress = num(u.get("IPIngressBytes"))
        p = prev.get(t, {})
        seeded = bool(p.get("seeded", False))
        attempt = 0
        max_attempts = None
        retry_at = None
        segment_since = None
        baseline = None
        pct = None
        eta = None
        rate = None
        moved = None
        ph = "idle"
        cleared = ""
        source = None
        finish = stamp(u.get("ExecMainExitTimestamp"))
        rows = []

        if not running:
            result = u.get("Result", "unknown")
            ok = (result == "success" and u.get("ExecMainStatus", "0") == "0") if result and result != "unknown" else None
            if not start or not finish:
                jf = journal_finish(log)
                jok = journal_result(log)
                mem = p.get("last") or {}
                if mem.get("start") is not None and (jf is None or (mem.get("finish") or 0) >= jf - 300):
                    start = start or mem.get("start")
                    finish = finish or mem.get("finish") or jf
                    ok = mem.get("ok") if mem.get("ok") is not None else jok
                    source = "sampled"
                    cleared = "Last run details come from an earlier sample; systemd has cleared this unit's start/finish timestamps."
                elif jf is not None:
                    finish = finish or jf
                    ok = jok
                    source = "journal"
                    cleared = "Last run details come from the journal; systemd has cleared this unit's start/finish timestamps."
            if start is None and finish is None:
                ok = None
            if ok is None and start is None and finish is None:
                badge, cls = "never run", "idle"
            elif ok:
                badge, cls = "last run ok", "ok"
                seeded = True
            elif ok is False:
                badge, cls = (f"last run: {result}" if result and result != "unknown" else "last run failed"), "bad"
            else:
                badge, cls = "last run: unknown", "idle"
            bar = ""
            rows += [
                ("Last start", when(start, now)),
                ("Last finish", when(finish, now)),
            ]
        else:
            attempt, max_attempts = find_attempt(events)
            sleep_ts, sleep_sec = find_retry_sleep(events)
            event_ph = phase_from_events(events)
            if event_ph is None:
                ph = phase_from_log(log)
                segment_key = start
            else:
                ph = event_ph
                segment_key, _ = latest_segment(events)
            segment_since = segment_key

            if sleep_ts is not None:
                retry_at = sleep_ts + sleep_sec
                ph = "retry wait"
                badge, cls = "retrying", "retry"
                bar = ""
                failed_for = failed_attempt_duration(events)
                if attempt:
                    rows.append(("Retry", f"{attempt} of {max_attempts}"))
                rows += [
                    ("Next attempt", when(retry_at, now)),
                    ("Failed after", duration(failed_for) if failed_for is not None else "n/a"),
                ]
            elif ph in ("checking repository (server-side)", "checking", "pruning", "compacting"):
                badge, cls = "running", "run"
                bar = ""
                if attempt:
                    rows.append(("Retry", f"{attempt} of {max_attempts}"))
                rows += [
                    ("Phase", ph),
                    ("Running for", duration(collected - start) if start and collected else "n/a"),
                    ("Phase started", when(segment_since, now) if segment_since else "n/a"),
                    ("Uploaded", size(egress)),
                    ("Downloaded", size(ingress)),
                ]
            else:
                counter = ingress if ph == "verifying data" else egress
                if p.get("start") == start and p.get("segment") == segment_key and p.get("phase") == ph:
                    baseline = p.get("baseline", counter)
                else:
                    baseline = counter
                moved = 0 if counter is None or baseline is None else counter - baseline
                if moved is not None and p.get("moved") is not None and collected and p.get("start") == start and p.get("segment") == segment_key and collected > p.get("t", collected):
                    inst = (moved - p["moved"]) / (collected - p["t"])
                    rate = inst if p.get("rate") is None else 0.3 * inst + 0.7 * p["rate"]
                badge, cls = "running", "run"
                if attempt:
                    rows.append(("Retry", f"{attempt} of {max_attempts}"))
                label = "Downloaded this attempt" if ph == "verifying data" else "Uploaded this attempt"
                note = ""
                baseline_time = p.get("t") if (p.get("start") == start and p.get("segment") == segment_key and p.get("phase") == ph) else collected
                if segment_since and baseline_time and baseline_time > segment_since:
                    note = f" (counting since {time.strftime('%H:%M', time.localtime(baseline_time))})"
                rows += [
                    ("Phase", ph),
                    ("Running for", duration(collected - start) if start and collected else "n/a"),
                    (label, f"{size(moved)}{note}" if moved is not None else "n/a"),
                    ("Rate", f"{size(rate)}/s" if rate else "measuring"),
                ]
                if ph == "verifying data":
                    pct = min(100.0, 100.0 * moved / EXPECTED) if moved is not None else None
                    eta = (EXPECTED - moved) / rate if rate and moved is not None and moved < EXPECTED else None
                    rows.append(("ETA for this phase", duration(eta) if eta else "n/a"))
                    bar = f'<progress max="100" value="{pct:.1f}"></progress> {pct:.1f}%' if pct is not None else "counters unavailable"
                elif ph == "uploading":
                    if not seeded:
                        pct = min(100.0, 100.0 * moved / EXPECTED) if moved is not None else None
                        eta = (EXPECTED - moved) / rate if rate and moved is not None and moved < EXPECTED else None
                        rows.append(("ETA for this phase", duration(eta) if eta else "n/a"))
                        bar = f'<progress max="100" value="{pct:.1f}"></progress> {pct:.1f}%' if pct is not None else "counters unavailable"
                    else:
                        bar = "bytes only (incremental run)"
                else:
                    bar = ""

        last = p.get("last") or {}
        if running and start and last.get("start") != start:
            last = {"start": start, "finish": None, "ok": None, "recorded": collected}
        elif not running and source is not None:
            if source == "journal":
                last = {"start": start, "finish": finish, "ok": ok, "recorded": collected}
        elif not running and start and finish:
            last = {"start": start, "finish": finish, "ok": ok, "recorded": collected}

        state[t] = {
            "t": collected,
            "start": start,
            "segment": segment_since,
            "phase": ph,
            "baseline": baseline,
            "moved": moved,
            "rate": rate,
            "seeded": seeded,
            "last": last,
        }

        rows.append(("Next scheduled", when(stamp(tm.get("NextElapseUSecRealtime")), now) if tm.get("UnitFileState") == "enabled" else "timer not enabled"))
        table = "".join(f"<tr><th>{html.escape(k)}</th><td>{html.escape(str(v))}</td></tr>" for k, v in rows)
        note_html = f'<p class="muted">{html.escape(cleared)}</p>' if cleared else ""
        cards.append(f"""
          <section>
            <h2>{t} <span class="badge {cls}">{html.escape(badge)}</span></h2>
            {note_html}
            <div class="bar">{bar}</div>
            <table>{table}</table>
            <details><summary>Last log lines</summary><pre>{html.escape(chr(10).join(scrub(l) for l in log))}</pre></details>
          </section>""")
        summary.append({
            "name": t,
            "state": ("never" if badge == "never run" else
                      {"run": "running", "ok": "ok", "bad": "failed", "idle": "idle", "retry": "retrying"}.get(cls, "unknown")),
            "badge": badge,
            "phase": ph,
            "result": u.get("Result", ""),
            "last_start": start,
            "last_finish": finish,
            "last_source": source or "",
            "next": stamp(tm.get("NextElapseUSecRealtime")) if tm.get("UnitFileState") == "enabled" else None,
            "percent": round(pct, 4) if pct is not None else None,
            "eta": int(eta) if eta else None,
            "rate": int(rate) if rate else None,
            "egress": egress,
            "ingress": ingress,
            "attempt": attempt,
            "max_attempts": max_attempts,
            "retry_at": retry_at,
            "segment_since": segment_since,
            "seeded": seeded,
        })

    disk = "\n".join(sec.get("disk", []))
    stale = not collected or now - collected > 900
    banner = ""
    if err:
        banner += f'<p class="warn">Collector error: {html.escape(err)}</p>'
    if stale:
        banner += '<p class="warn">Data is older than 15 minutes.</p>'

    page = f"""<!doctype html>
    <html lang="en"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta http-equiv="refresh" content="60">
    <title>wopr backups</title>
    <style>
      :root {{ --bg:#f6f6f4; --fg:#1d1d1b; --card:#fff; --muted:#6b6b66; --ok:#1f7a3a; --bad:#b3261e; --run:#1f5fa8; --warn:#8a5a00; }}
      @media (prefers-color-scheme: dark) {{ :root {{ --bg:#161615; --fg:#e8e8e4; --card:#21211f; --muted:#9a9a94; --ok:#5cc27a; --bad:#f2827a; --run:#7fb0ef; --warn:#e0b050; }} }}
      body {{ background:var(--bg); color:var(--fg); font:15px/1.45 system-ui,sans-serif; margin:0 auto; max-width:760px; padding:16px; }}
      section {{ background:var(--card); border-radius:8px; padding:12px 16px; margin:12px 0; }}
      h1 {{ font-size:20px; margin:4px 0; }} h2 {{ font-size:17px; margin:4px 0 8px; }}
      .badge {{ font-size:12px; padding:2px 8px; border-radius:10px; color:var(--card); vertical-align:middle; }}
      .ok {{ background:var(--ok); }} .bad {{ background:var(--bad); }} .run {{ background:var(--run); }} .idle {{ background:var(--muted); }} .retry {{ background:var(--warn); }}
      progress {{ width:70%; height:14px; vertical-align:middle; }}
      table {{ border-collapse:collapse; width:100%; }} th {{ text-align:left; color:var(--muted); font-weight:500; width:40%; padding:2px 0; }} td {{ padding:2px 0; }}
      pre {{ overflow-x:auto; font-size:12px; white-space:pre-wrap; word-break:break-all; }}
      .warn {{ color:var(--warn); }} .muted {{ color:var(--muted); font-size:13px; }}
      .fig {{ overflow-x:auto; }}
      .fig svg {{ display:block; width:100%; height:auto; border-radius:6px; }}
      @media (max-width:640px) {{ .fig svg {{ width:600px; max-width:none; }} }}
    </style></head><body>
    <h1>wopr Immich backups</h1>
    <p class="muted">Collected {html.escape(when(collected, now))}. Progress counts only the current phase of the current attempt; retries restart it.</p>
    {banner}
    {"".join(cards)}
    <section><h2>How the copies are made</h2>
    <p class="muted">Photos come in from phones and laptops, over the internet, to Immich on the home server. Borg (backup software) then packs the library into archives and writes two backups: an encrypted, private cloud backup, and an offsite home backup kept at home.</p>
    <div class="fig"><svg class="bp-svg" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 752 500" role="img" aria-label="From phone and laptop to two backups. Step 1: A phone (1) or a laptop uploads over the internet to the home server. Step 2: Immich on the home server keeps the whole library. Step 3: Borg (3) packs the library into archives and skips duplicates. Step 4: Encryption (4) runs on the home server, before anything is sent. Step 5: One copy goes to an encrypted, private cloud backup (5). Step 6: One copy sits in the encrypted cloud backup (5); the other goes to an offsite home backup (6)."><style>.bp-svg{{--bp-ink:#1c2433;--bp-muted:#6d6656;--bp-accent:#c4531b;--bp-paper:#f3efe4;--bp-fail:#b42a1f;--bp-ok:#2c7a4b;--bp-grid:#e3dccb;--bp-font:'IBM Plex Mono',ui-monospace,Menlo,Consolas,monospace;--bp-hatch:url(#bp1-h)}}
    @media (prefers-color-scheme: dark){{.bp-svg{{--bp-ink:#eef2f6;--bp-muted:#8d99a7;--bp-accent:#ff5d3d;--bp-paper:#0f1216;--bp-fail:#ff3b30;--bp-ok:#30d158;--bp-grid:#1d242c;--bp-hatch:url(#bp1-h)}}}}
    .bp-svg {{ display: block; width: 100%; height: auto; border-radius: 6px; cursor: pointer; -webkit-tap-highlight-color: transparent; }}
    .bp-svg .bp-ln {{ fill: none; stroke: var(--bp-ink); stroke-width: 1.4; stroke-linecap: round; stroke-linejoin: round; stroke-dasharray: 1, 1; }}
    .bp-svg .bp-sh {{ stroke-width: 2.6; }}
    .bp-svg .bp-thin {{ stroke-width: 0.85; }}
    .bp-svg .bp-pf {{ fill: var(--bp-paper); stroke: none; }}
    .bp-svg .bp-ht {{ fill: var(--bp-hatch); stroke: none; }}
    .bp-svg .bp-sl {{ fill: none; stroke: var(--bp-ink); stroke-width: 1.2; stroke-linecap: round; }}
    .bp-svg .bp-ac {{ fill: var(--bp-accent); }}
    .bp-svg .bp-acl {{ fill: none; stroke: var(--bp-accent); stroke-width: 1.4; }}
    .bp-svg .bp-ray {{ fill: none; stroke: var(--bp-accent); stroke-width: 1.6; stroke-linecap: round; }}
    .bp-svg .bp-ink {{ fill: var(--bp-ink); }}
    .bp-svg .bp-zone {{ fill: none; stroke: var(--bp-muted); stroke-width: 1; stroke-dasharray: 6, 4; }}
    .bp-svg .bp-wire {{ fill: none; stroke: var(--bp-muted); stroke-width: 1.1; stroke-dasharray: 4, 3; stroke-linecap: round; }}
    .bp-svg .bp-po {{ stroke-width: 8; }}
    .bp-svg .bp-pi {{ stroke: var(--bp-paper); stroke-width: 5; }}
    .bp-svg .bp-bo {{ stroke-width: 7; }}
    .bp-svg .bp-bi {{ stroke: var(--bp-paper); stroke-width: 4.4; }}
    .bp-svg .bp-bt {{ fill: none; stroke: var(--bp-ink); stroke-width: 4.4; stroke-dasharray: 1.5, 7; opacity: 0.55; }}
    .bp-svg text {{ font-family: var(--bp-font); fill: var(--bp-ink); }}
    .bp-svg .bp-tx {{ font-size: 9.5px; letter-spacing: 0.08em; }}
    .bp-svg .bp-num {{ font-size: 12px; font-weight: 500; }}
    .bp-svg .bp-mu {{ fill: var(--bp-muted); }}
    .bp-svg .bp-cap {{ font-size: 11px; letter-spacing: 0.06em; }}
    .bp-svg .bp-hd {{ font-size: 10px; letter-spacing: 0.16em; }}
    .bp-svg .bp-note {{ font-size: 9.5px; letter-spacing: 0.04em; fill: var(--bp-accent); }}
    .bp-svg.bp-fx-glow .bp-ac, .bp-svg.bp-fx-glow .bp-acl, .bp-svg.bp-fx-glow .bp-ray, .bp-svg.bp-fx-glow .bp-note {{ filter: drop-shadow(0 0 2.2px var(--bp-accent)); }}
    .bp-svg .bp-glow {{ fill: none; stroke: var(--bp-accent); stroke-width: 1.6; stroke-dasharray: 4, 3; }}
    .bp-svg:focus-visible {{ outline: 2px solid var(--bp-accent); outline-offset: -5px; }}</style><defs><pattern id="bp1-g" width="16" height="16" patternUnits="userSpaceOnUse"><path d="M16 0 H0 V16" fill="none" stroke="var(--bp-grid)" stroke-width=".7"></path></pattern><pattern id="bp1-h" width="5" height="5" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><path d="M0 0 V5" stroke="var(--bp-ink)" stroke-width=".8" opacity=".55"></path></pattern></defs><rect width="752" height="500" fill="var(--bp-paper)"></rect><rect width="752" height="500" fill="url(#bp1-g)"></rect><rect x="6.5" y="6.5" width="739" height="487" fill="none" stroke="var(--bp-ink)" stroke-width="1.6"></rect><rect x="10.5" y="10.5" width="731" height="479" fill="none" stroke="var(--bp-ink)" stroke-width=".6"></rect><text class="bp-hd" x="22" y="30">FIG. 1</text><text class="bp-hd" x="376" y="30" text-anchor="middle">FROM PHONE AND LAPTOP TO TWO BACKUPS</text><text class="bp-hd bp-mu" x="730" y="30" text-anchor="end">SHEET 1 OF 1</text><line x1="10.5" y1="40.5" x2="741.5" y2="40.5" stroke="var(--bp-ink)" stroke-width=".6"></line><svg data-k="cam" x="16" y="44" width="720" height="404" viewBox="0 0 720 404" overflow="hidden"><g data-k="all" opacity="1"><g data-part="away" transform="translate(30 70)" opacity="1" style=""><g data-k="body"><rect class="bp-zone" x="0" y="0" width="180" height="300" rx="10" style="opacity: 1;"></rect></g><text class="bp-tx" data-k="label" x="9" y="15" text-anchor="start" style="opacity: 1;"><tspan x="9" dy="0">OVER THE INTERNET</tspan></text></g><g data-part="home" transform="translate(230 90)" opacity="1" style=""><g data-k="body"><rect class="bp-zone" x="0" y="0" width="300" height="230" rx="10" style="opacity: 1;"></rect></g><text class="bp-tx" data-k="label" x="9" y="15" text-anchor="start" style="opacity: 1;"><tspan x="9" dy="0">HOME SERVER</tspan></text></g><g data-line="up1" opacity="1" style=""><path class="bp-ln" d="M160 150 L179.5 150 Q189.5 150 189.5 160 L189.5 195 Q189.5 205 199.5 205 L219 205" pathLength="1" style="stroke-dashoffset: 0;"></path><path data-k="path" d="M160 150 L179.5 150 Q189.5 150 189.5 160 L189.5 195 Q189.5 205 199.5 205 L219 205" fill="none" stroke="none"></path><path class="bp-ln" d="M211 209.5 L219 205 L211 200.5" pathLength="1" style="stroke-dashoffset: 0;"></path></g><g data-line="up2" opacity="1" style=""><path class="bp-ln" d="M160 285 L179.5 285 Q189.5 285 189.5 275 L189.5 215 Q189.5 205 199.5 205 L219 205" pathLength="1" style="stroke-dashoffset: 0;"></path><path data-k="path" d="M160 285 L179.5 285 Q189.5 285 189.5 275 L189.5 215 Q189.5 205 199.5 205 L219 205" fill="none" stroke="none"></path><path class="bp-ln" d="M211 209.5 L219 205 L211 200.5" pathLength="1" style="stroke-dashoffset: 0;"></path></g><g data-line="in" opacity="1" style=""><path class="bp-ln" d="M219 205 L230.5 205 Q240.5 205 240.5 195 L240.5 155 Q240.5 145 250.5 145 L262 145" pathLength="1" style="stroke-dashoffset: 0;"></path><path data-k="path" d="M219 205 L230.5 205 Q240.5 205 240.5 195 L240.5 155 Q240.5 145 250.5 145 L262 145" fill="none" stroke="none"></path><path class="bp-ln" d="M254 149.5 L262 145 L254 140.5" pathLength="1" style="stroke-dashoffset: 0;"></path></g><g data-line="read" opacity="1" style=""><path class="bp-ln bp-sh" d="M310 173 L310 214" pathLength="1" style="stroke-dashoffset: 0;"></path><path data-k="path" d="M310 173 L310 214" fill="none" stroke="none"></path><path class="bp-ln" d="M305.5 206 L310 214 L314.5 206" pathLength="1" style="stroke-dashoffset: 0;"></path></g><g data-line="seal" opacity="1" style=""><path class="bp-ln" d="M339 255 L414 255" pathLength="1" style="stroke-dashoffset: 0;"></path><path data-k="path" d="M339 255 L414 255" fill="none" stroke="none"></path><path class="bp-ln" d="M406 259.5 L414 255 L406 250.5" pathLength="1" style="stroke-dashoffset: 0;"></path></g><g data-line="trunk" opacity="1" style=""><path class="bp-ln" d="M446 255 L565 255" pathLength="1" style="stroke-dashoffset: 0;"></path><path data-k="path" d="M446 255 L565 255" fill="none" stroke="none"></path></g><g data-line="cloud1" opacity="1" style=""><path class="bp-ln" d="M565 251 L565 105 Q565 100 570 100 L575 100" pathLength="1" style="stroke-dashoffset: 0;"></path><path data-k="path" d="M565 251 L565 105 Q565 100 570 100 L575 100" fill="none" stroke="none"></path><path class="bp-ln" d="M567 104.5 L575 100 L567 95.5" pathLength="1" style="stroke-dashoffset: 0;"></path></g><g data-line="second" opacity="1" style=""><path class="bp-wire" d="M569 255 L570.5 255 Q572 255 572 256.5 L572 270.5 Q572 272 573.5 272 L575 272" style="opacity: 1;"></path><path data-k="path" d="M569 255 L570.5 255 Q572 255 572 256.5 L572 270.5 Q572 272 573.5 272 L575 272" fill="none" stroke="none"></path><path class="bp-ln" d="M567 276.5 L575 272 L567 267.5" pathLength="1" style="stroke-dashoffset: 0;"></path></g><g data-part="phone" transform="translate(60 113)" opacity="1" style=""><g data-k="body"><path class="bp-pf" d="M0 0 H100 V59.2 H0 Z" style="opacity: 1;"></path><path class="bp-ln" d="M0 0 H100 V59.2 H0 Z" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M100 0 V59.2 H0" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-thin" d="M5 5 H95 V54.2 H5 Z" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln" d="M45 59.2 V72 M55 59.2 V72" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M32 74 H68" pathLength="1" style="stroke-dashoffset: 0;"></path></g><text class="bp-tx" data-k="label" x="50" y="32.9" text-anchor="middle" style="opacity: 1;"><tspan x="50" dy="0">PHONE</tspan></text><g data-k="lead"><path class="bp-ln bp-thin" d="M145 124.1 Q163.71 114.4 175.84 97.16" pathLength="1" transform="translate(-60 -113)" style="stroke-dashoffset: 0;"></path><text class="bp-num" x="119.84" y="-18.84" text-anchor="start" style="opacity: 1;">1</text></g></g><g data-part="laptop" transform="translate(60 248)" opacity="1" style=""><g data-k="body"><path class="bp-pf" d="M0 0 H100 V59.2 H0 Z" style="opacity: 1;"></path><path class="bp-ln" d="M0 0 H100 V59.2 H0 Z" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M100 0 V59.2 H0" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-thin" d="M5 5 H95 V54.2 H5 Z" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln" d="M45 59.2 V72 M55 59.2 V72" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M32 74 H68" pathLength="1" style="stroke-dashoffset: 0;"></path></g><text class="bp-tx" data-k="label" x="50" y="32.9" text-anchor="middle" style="opacity: 1;"><tspan x="50" dy="0">LAPTOP</tspan></text></g><g data-part="wan" transform="translate(215 201)" opacity="1" style=""><g data-k="body"><circle class="bp-ink" cx="4" cy="4" r="4" style="opacity: 1;"></circle></g></g><g data-part="immich" transform="translate(262 117)" opacity="1" style=""><g data-k="body"><path class="bp-pf" d="M0 0 H96 V56 H0 Z" style="opacity: 1;"></path><path class="bp-ln" d="M0 0 H96 V56 H0 Z" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M96 0 V56 H0" pathLength="1" style="stroke-dashoffset: 0;"></path></g><text class="bp-tx" data-k="label" x="48" y="31.3" text-anchor="middle" style="opacity: 1;"><tspan x="48" dy="0">IMMICH</tspan></text><g data-k="lead"><path class="bp-ln bp-thin" d="M343.6 145 Q361.8 150 380 145" pathLength="1" transform="translate(-262 -117)" style="stroke-dashoffset: 0;"></path><text class="bp-num" x="122" y="32" text-anchor="start" style="opacity: 1;">2</text></g></g><g data-part="borg" transform="translate(281 214)" opacity="1" style=""><g data-k="body"><path class="bp-pf" d="M0 0 H58 V9.84 H0 Z" style="opacity: 1;"></path><path class="bp-ln" d="M0 0 H58 V9.84 H0 Z" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M58 0 V9.84 H0" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln" d="M4.64 9.84 V82 M53.36 9.84 V82" pathLength="1" style="stroke-dashoffset: 0;"></path><g data-k="ram" transform="translate(0 0)"><path class="bp-ln" d="M29 9.84 V24.6" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-pf" d="M13.92 24.6 H44.08 V36.9 H13.92 Z" style="opacity: 1;"></path><path class="bp-ln" d="M13.92 24.6 H44.08 V36.9 H13.92 Z" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M44.08 24.6 V36.9 H13.92" pathLength="1" style="stroke-dashoffset: 0;"></path></g><path class="bp-pf" d="M10.44 70.52 H47.56 V82 H10.44 Z" style="opacity: 1;"></path><path class="bp-ht" d="M10.44 70.52 H47.56 V82 H10.44 Z" style="opacity: 1;"></path><path class="bp-ln" d="M10.44 70.52 H47.56 V82 H10.44 Z" pathLength="1" style="stroke-dashoffset: 0;"></path></g><text class="bp-tx" data-k="label" x="29" y="97" text-anchor="middle" style="opacity: 1;"><tspan x="29" dy="0">BORG</tspan></text><g data-k="lead"><path class="bp-ln bp-thin" d="M289.7 255 Q274.35 250 259 255" pathLength="1" transform="translate(-281 -214)" style="stroke-dashoffset: 0;"></path><text class="bp-num" x="-26" y="45" text-anchor="end" style="opacity: 1;">3</text></g></g><g data-part="lock" transform="translate(414 235)" opacity="1" style=""><g data-k="body"><g data-k="sk" transform="translate(0 0)"><path class="bp-ln bp-sh" d="M7.04 18.4 V10.4 A8.96 8.96 0 0 1 24.96 10.4 V18.4" pathLength="1" style="stroke-dashoffset: 0;"></path></g><path class="bp-pf" d="M0 16.8 H32 V40 H0 Z" style="opacity: 1;"></path><path class="bp-ln" d="M0 16.8 H32 V40 H0 Z" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M32 16.8 V40 H0" pathLength="1" style="stroke-dashoffset: 0;"></path><circle class="bp-ln" cx="16" cy="25.6" r="2.6" pathLength="1" style="stroke-dashoffset: 0;"></circle><path class="bp-ln" d="M16 27.2 V32.8" pathLength="1" style="stroke-dashoffset: 0;"></path></g><g data-k="lead"><path class="bp-ln bp-thin" d="M418.8 269 Q404.85 276.49 398.16 290.84" pathLength="1" transform="translate(-414 -235)" style="stroke-dashoffset: 0;"></path><text class="bp-num" x="-19.84" y="66.84" text-anchor="end" style="opacity: 1;">4</text></g></g><g data-part="junc" transform="translate(561 251)" opacity="1" style=""><g data-k="body"><circle class="bp-ink" cx="4" cy="4" r="4" style="opacity: 1;"></circle></g></g><g data-part="cloud" transform="translate(575 52)" opacity="1" style=""><g data-k="body"><path class="bp-pf" d="M0 0 H80 V96 H0 Z" style="opacity: 1;"></path><path class="bp-ln" d="M0 0 H80 V96 H0 Z" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M80 0 V96 H0" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln" d="M3 32 H77" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln" d="M3 64 H77" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M33 16 H47" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M33 48 H47" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M33 80 H47" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln" d="M5 96 V101 M75 96 V101" pathLength="1" style="stroke-dashoffset: 0;"></path></g><text class="bp-tx" data-k="label" x="40" y="-9" text-anchor="middle" style="opacity: 1;"><tspan x="40" dy="0">CLOUD</tspan></text><g data-k="lead"><path class="bp-ln bp-thin" d="M643 100 Q660 105 677 100" pathLength="1" transform="translate(-575 -52)" style="stroke-dashoffset: 0;"></path><text class="bp-num" x="106" y="52" text-anchor="start" style="opacity: 1;">5</text></g></g><g data-part="offsite" transform="translate(575 242)" opacity="1" style=""><g data-k="body"><path class="bp-pf" d="M0 0 H80 V60 H0 Z" style="opacity: 1;"></path><path class="bp-ln" d="M0 0 H80 V60 H0 Z" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M80 0 V60 H0" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln" d="M3 20 H77" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln" d="M3 40 H77" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M33 10 H47" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M33 30 H47" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln bp-sh" d="M33 50 H47" pathLength="1" style="stroke-dashoffset: 0;"></path><path class="bp-ln" d="M5 60 V65 M75 60 V65" pathLength="1" style="stroke-dashoffset: 0;"></path></g><text class="bp-tx" data-k="label" x="40" y="80" text-anchor="middle" style="opacity: 1;"><tspan x="40" dy="0">OFFSITE</tspan></text><g data-k="lead"><path class="bp-ln bp-thin" d="M643 272 Q660 277 677 272" pathLength="1" transform="translate(-575 -242)" style="stroke-dashoffset: 0;"></path><text class="bp-num" x="106" y="34" text-anchor="start" style="opacity: 1;">6</text></g></g><rect class="bp-glow" data-k="glow0" x="255" y="110" width="110" height="70" rx="7" opacity="0"></rect><rect class="bp-glow" data-k="glow1" x="562" y="248" width="20" height="31" rx="7" opacity="0"></rect><g data-k="mark0" opacity="0" transform="translate(657 50)"><circle r="8" style="fill:var(--bp-paper);stroke:var(--bp-ok);stroke-width:1.8"></circle><path d="M-3.8 0.2 L-1 3 L4 -3" style="fill:none;stroke:var(--bp-ok);stroke-width:2;stroke-linecap:round;stroke-linejoin:round"></path></g><text class="bp-note" data-k="note0" opacity="1" x="436" y="229" text-anchor="middle"><tspan x="436" dy="0">ENCRYPTED HERE</tspan></text><g data-k="tok0" opacity="0"><rect x="-20.25" y="-7.5" width="40.5" height="15" rx="3" style="fill:var(--bp-accent)"></rect><text x="0" y="3.2" text-anchor="middle" style="fill:var(--bp-paper);font-size:9px;font-weight:600;letter-spacing:.04em">PHOTO</text></g><g data-k="tok1" opacity="0"><rect x="-20.25" y="-7.5" width="40.5" height="15" rx="3" style="fill:var(--bp-accent)"></rect><text x="0" y="3.2" text-anchor="middle" style="fill:var(--bp-paper);font-size:9px;font-weight:600;letter-spacing:.04em">PHOTO</text></g><g data-k="tok2" opacity="0"><rect x="-26.35" y="-7.5" width="52.7" height="15" rx="3" style="fill:var(--bp-accent)"></rect><text x="0" y="3.2" text-anchor="middle" style="fill:var(--bp-paper);font-size:9px;font-weight:600;letter-spacing:.04em">LIBRARY</text></g><g data-k="tok3" opacity="0"><rect x="-6.5" y="-4.5" width="13" height="9" rx="1.5" style="fill:var(--bp-accent)"></rect></g><g data-k="tok4" opacity="0"><rect x="-6.5" y="-4.5" width="13" height="9" rx="1.5" style="fill:var(--bp-accent)"></rect></g><g data-k="tok5" opacity="0"><rect x="-6.5" y="-4.5" width="13" height="9" rx="1.5" style="fill:var(--bp-accent)"></rect></g></g></svg><text x="22" y="462" style="fill:#6d6656;font:600 8px var(--bp-font);letter-spacing:.16em">HOME SERVER · LIBRARY ·   TWO BACKUPS ·   CHECKED 2026-12-08</text><line x1="10.5" y1="453.5" x2="741.5" y2="453.5" stroke="var(--bp-ink)" stroke-width=".6"></line><text class="bp-cap" data-k="cap" x="22" y="469" opacity="1"><tspan x="22" dy="0">ONE COPY SITS IN THE ENCRYPTED CLOUD BACKUP (5); THE</tspan><tspan x="22" dy="13">OTHER GOES TO AN OFFSITE HOME BACKUP (6).</tspan></text><text class="bp-hd bp-mu" data-k="pos" x="730" y="475" text-anchor="end">6 / 6</text></svg></div>
    <ol class="key">
    <li><b>Phone and laptop</b> &mdash; upload over the internet, from wherever you are.</li>
    <li><b>Home server</b> &mdash; runs Immich; the full library lives here.</li>
    <li><b>Borg (backup software)</b> &mdash; packs the library into archives and skips duplicates.</li>
    <li><b>Encryption</b> &mdash; runs on the home server, before anything is sent.</li>
    <li><b>Encrypted, private cloud backup</b> &mdash; only encrypted data is stored there.</li>
    <li><b>Offsite home backup</b> &mdash; a second copy, kept at home.</li>
    </ol></section>
    <section><h2>Disk</h2><pre>{html.escape(disk)}</pre></section>
    </body></html>
    """

    tmp = OUT + ".tmp"
    with open(tmp, "w") as f:
        f.write(page)
    os.chmod(tmp, 0o644)
    os.replace(tmp, OUT)
    feed = os.path.join(os.path.dirname(OUT), "status.json")
    with open(feed + ".tmp", "w") as f:
        json.dump({"generated": collected, "stale": stale, "error": err, "targets": summary}, f)
    os.chmod(feed + ".tmp", 0o644)
    os.replace(feed + ".tmp", feed)
    with open(STATE + ".tmp", "w") as f:
        json.dump(state, f)
    os.replace(STATE + ".tmp", STATE)
  '';

  serve = pkgs.writeShellScript "borg-status-serve" ''
    ip4=$(${pkgs.iproute2}/bin/ip -4 -j addr show dev netbird0 | ${pkgs.jq}/bin/jq -r '.[0].addr_info[0].local // empty')
    if [ -z "$ip4" ]; then
      echo "netbird0 has no IPv4 address yet" >&2
      exit 1
    fi
    exec ${pkgs.python3}/bin/python3 -m http.server --bind "$ip4" --directory ${wwwDir} ${toString port}
  '';

  metrics = pkgs.writeScript "borg-status-metrics.py" ''
    #!${pkgs.python3}/bin/python3
    """Render wopr borgmatic status.json into Prometheus textfile metrics."""
    import json
    import os
    import sys
    import time

    SRC, OUT = sys.argv[1:3]
    STATE_CODE = {
        "never": 0,
        "ok": 1,
        "failed": 2,
        "running": 3,
        "retrying": 4,
        "idle": 5,
        "unknown": 6,
    }


    def esc(v):
        return str(v).replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ")


    def main():
        try:
            with open(SRC) as f:
                data = json.load(f)
        except (OSError, ValueError) as e:
            data = {"generated": 0, "stale": True, "error": str(e), "targets": []}

        now = int(time.time())
        generated = int(data.get("generated") or 0)
        targets = data.get("targets") or []

        lines = []
        seen_types = set()

        def emit(name, help_text, samples, kind="gauge"):
            if name not in seen_types:
                lines.append("# HELP %s %s" % (name, help_text))
                lines.append("# TYPE %s %s" % (name, kind))
                seen_types.add(name)
            for labels, value in samples:
                lset = "{%s}" % labels if labels else ""
                lines.append("%s%s %s" % (name, lset, value))

        emit("borgmatic_collected_timestamp_seconds", "Unix time wopr's status was collected",
             [("", generated)])
        if generated:
            emit("borgmatic_status_age_seconds", "Seconds since wopr's status was collected",
                 [("", max(0, now - generated))])
        emit("borgmatic_stale", "1 if the status feed is older than 15 minutes",
             [("", 1 if data.get("stale") else 0)])
        emit("borgmatic_collector_error", "1 if the last collection attempt failed",
             [("", 1 if data.get("error") else 0)])

        code = []
        onehot = []
        success = []
        start = []
        finish = []
        duration = []
        nxt = []
        running = []
        retrying = []
        attempt = []
        progress = []
        egress = []
        ingress = []

        for t in targets:
            name = esc(t.get("name", "?"))
            tgt = 'target="%s"' % name
            state = t.get("state", "unknown")
            code.append((tgt, STATE_CODE.get(state, 6)))
            onehot.append(('%s,state="%s"' % (tgt, esc(state)), 1))
            if state == "ok":
                success.append((tgt, 1))
            elif state == "failed":
                success.append((tgt, 0))
            if t.get("last_start"):
                start.append((tgt, int(t["last_start"])))
            if t.get("last_finish"):
                finish.append((tgt, int(t["last_finish"])))
            if t.get("last_start") and t.get("last_finish"):
                duration.append((tgt, max(0, int(t["last_finish"]) - int(t["last_start"]))))
            if t.get("next"):
                nxt.append((tgt, int(t["next"])))
            running.append((tgt, 1 if state == "running" else 0))
            retrying.append((tgt, 1 if state == "retrying" else 0))
            attempt.append((tgt, int(t.get("attempt") or 0)))
            if t.get("percent") is not None:
                progress.append((tgt, t["percent"]))
            if t.get("egress") is not None:
                egress.append((tgt, int(t["egress"])))
            if t.get("ingress") is not None:
                ingress.append((tgt, int(t["ingress"])))

        emit("borgmatic_state_code", "Target state (0 never, 1 ok, 2 failed, 3 running, 4 retrying, 5 idle, 6 unknown)", code)
        emit("borgmatic_state", "One-hot target state", onehot)
        emit("borgmatic_last_run_success", "1 if the last completed run succeeded, 0 if it failed", success)
        emit("borgmatic_last_run_start_timestamp_seconds", "Last run start time", start)
        emit("borgmatic_last_run_finish_timestamp_seconds", "Last run finish time", finish)
        emit("borgmatic_last_run_duration_seconds", "Duration of the last run", duration)
        emit("borgmatic_next_run_timestamp_seconds", "Next scheduled run", nxt)
        emit("borgmatic_running", "1 while the target's unit is running", running)
        emit("borgmatic_retrying", "1 while the target is waiting to retry", retrying)
        emit("borgmatic_attempt", "Current retry attempt number", attempt)
        emit("borgmatic_progress_ratio", "Progress through the current phase (0-1)", progress)
        emit("borgmatic_egress_bytes", "Bytes sent by the last run", egress)
        emit("borgmatic_ingress_bytes", "Bytes received by the last run", ingress)

        tmp = OUT + ".tmp"
        with open(tmp, "w") as f:
            f.write("\n".join(lines) + "\n")
        os.chmod(tmp, 0o644)
        os.replace(tmp, OUT)


    if __name__ == "__main__":
        main()
  '';
in
{
  users.users.borg-status = {
    isSystemUser = true;
    group = "borg-status";
    home = stateDir;
  };
  users.groups.borg-status = { };

  # Pull read-only status from wopr's borgstatus forced command, render a static page
  systemd.services.borg-status-collect = {
    description = "Collect wopr borgmatic status (read-only)";
    after = [
      "network-online.target"
      "tailscaled.service"
    ];
    wants = [ "network-online.target" ];
    path = [
      pkgs.openssh
      pkgs.coreutils
    ];
    script = ''
      key=${stateDir}/ssh/id_ed25519
      mkdir -p ${stateDir}/ssh ${wwwDir}
      chmod 700 ${stateDir}/ssh
      chmod 755 ${wwwDir}
      [ -f "$key" ] || ssh-keygen -q -t ed25519 -N "" -C "borg-status@shikisha" -f "$key"

      if ssh -i "$key" -o BatchMode=yes -o ConnectTimeout=20 \
          -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${woprKnownHosts} \
          borgstatus@wopr > ${stateDir}/raw.tmp 2> ${stateDir}/err; then
        mv ${stateDir}/raw.tmp ${stateDir}/raw
        : > ${stateDir}/err
      fi

      ${render} ${stateDir}/raw ${stateDir}/err ${stateDir}/state.json ${wwwDir}/index.html ${toString expectedBytes}
    '';
    serviceConfig = {
      Type = "oneshot";
      User = "borg-status";
      Group = "borg-status";
      StateDirectory = "borg-status";
      StateDirectoryMode = "0711";
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
  };

  systemd.timers.borg-status-collect = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
    };
  };

  # Same status.json, republished as textfile metrics for Grafana
  systemd.services.borg-status-metrics = {
    description = "Export wopr borgmatic status as Prometheus metrics";
    after = [ "borg-status-collect.service" ];
    wants = [ "borg-status-collect.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${metrics} ${wwwDir}/status.json ${promDir}/borgmatic.prom";
    };
  };

  systemd.timers.borg-status-metrics = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "3min";
      OnUnitActiveSec = "5min";
    };
  };

  # Static page, bound to the NetBird overlay address only
  systemd.services.borg-status-web = {
    description = "wopr backup status page (NetBird only)";
    wantedBy = [ "multi-user.target" ];
    after = [
      "netbird-default.service"
      "borg-status-collect.service"
    ];
    wants = [ "netbird-default.service" ];
    unitConfig.StartLimitIntervalSec = 0;
    serviceConfig = {
      ExecStart = serve;
      Restart = "always";
      RestartSec = 30;
      DynamicUser = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_INET6"
        "AF_NETLINK"
        "AF_UNIX"
      ];
    };
  };

  networking.firewall.interfaces.netbird0.allowedTCPPorts = [ port ];
}
