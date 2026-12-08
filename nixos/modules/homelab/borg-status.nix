{ config, pkgs, lib, ... }:

let
  port = 8095;
  stateDir = "/var/lib/borg-status";
  wwwDir = "${stateDir}/www";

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
            <details><summary>Last log lines</summary><pre>{html.escape(chr(10).join(log))}</pre></details>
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
    </style></head><body>
    <h1>wopr Immich backups</h1>
    <p class="muted">Collected {html.escape(when(collected, now))}. Progress counts only the current phase of the current attempt; retries restart it.</p>
    {banner}
    {"".join(cards)}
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
    after = [ "network-online.target" "tailscaled.service" ];
    wants = [ "network-online.target" ];
    path = [ pkgs.openssh pkgs.coreutils ];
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

  # Static page, bound to the NetBird overlay address only
  systemd.services.borg-status-web = {
    description = "wopr backup status page (NetBird only)";
    wantedBy = [ "multi-user.target" ];
    after = [ "netbird-default.service" "borg-status-collect.service" ];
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
      RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_NETLINK" "AF_UNIX" ];
    };
  };

  networking.firewall.interfaces.netbird0.allowedTCPPorts = [ port ];
}