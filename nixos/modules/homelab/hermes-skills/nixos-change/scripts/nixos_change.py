#!/usr/bin/env python3
"""Prepare, evaluate, publish and track a change to nixos-configs. Stdlib only."""

import argparse
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

SLUG = os.environ.get("NIXOS_CHANGE_REPO", "sprjr/nixos-configs")
ROOT = Path(os.environ.get("NIXOS_CHANGE_HOME", "/opt/data/workspace/nixos-change"))
REPO = ROOT / "repo"
CACHE = ROOT / "drv-cache"
PROMETHEUS = os.environ.get("PROMETHEUS_URL", "http://shikisha:8443/prometheus").rstrip("/")
GITHUB_API = os.environ.get("NIXOS_CHANGE_GITHUB_API", "https://api.github.com")

FORBIDDEN = re.compile(r"^(sops-nix/|\.sops\.yaml$)|(^|/)(TASKLIST\.md|\.env)$")
SECRETS = re.compile(
    r"AGE-SECRET-KEY-1[0-9A-Z]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_\w{20,}"
    r"|glpat-[\w-]{15,}|xox[abp]-[\w-]{10,}|AKIA[0-9A-Z]{16}|\b\d{8,10}:AA[\w-]{30,}"
    r"|\bot[r]?_[A-Za-z0-9]{20,}|\$(?:6|y|2[aby])\$[^\s\"]{20,}"
)


def die(message, code=1):
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(code)


def git(*args, cwd=None, check=True, env=None):
    result = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True, env=env)
    if check and result.returncode:
        die(f"git {args[0]}: {result.stderr.strip()}")
    return result.stdout.strip() if check else result


def nix_command():
    override = os.environ.get("NIXOS_CHANGE_NIX")
    if override:
        return shlex.split(override)
    nix = shutil.which("nix")
    if nix:
        return [nix]
    homes = [Path.home(), Path("/opt/data"), Path("/opt/data/home")]
    found = shutil.which("nix-portable")
    places = [Path(found)] if found else []
    places += [h / sub / "nix-portable" for h in homes for sub in ("", "bin", ".local/bin")]
    for path in places:
        if os.access(path, os.X_OK) and path.is_file():
            return [str(path), "nix"]
    die("no nix or nix-portable found; set NIXOS_CHANGE_NIX to the command")


def nix_eval(revision, attribute, *extra, timeout=1800):
    reference = f"git+file://{REPO}?rev={revision}&allRefs=1#{attribute}"
    command = [*nix_command(), "--extra-experimental-features", "nix-command flakes",
               "eval", "--no-write-lock-file", *extra, reference]
    try:
        # From / so that nothing in the current folder is picked up.
        result = subprocess.run(command, capture_output=True, text=True, timeout=timeout, cwd="/")
    except subprocess.TimeoutExpired:
        return None, f"timed out after {timeout} s"
    if result.returncode:
        lines = [l for l in result.stderr.splitlines() if l.strip() and not l.lstrip().startswith("warning:")]
        start = max((i for i, l in enumerate(lines) if l.lstrip().startswith("error:")), default=0)
        return None, "\n".join(lines[start:])[:1500]
    return result.stdout.strip(), None


def worktree(args):
    path = Path(args.dir or os.getcwd()).resolve()
    top = Path(git("rev-parse", "--show-toplevel", cwd=path))
    branch = git("rev-parse", "--abbrev-ref", "HEAD", cwd=top)
    if branch in ("main", "master", "HEAD"):
        die(f"{top} is on {branch}; run start and work in the folder it prints")
    if ROOT.resolve() not in top.parents:
        die(f"{top} was not created by start")
    return top, branch


def cmd_doctor(args):
    nix = nix_command()
    result = subprocess.run([*nix, "--version"], capture_output=True, text=True, timeout=600)
    print("nix:", (result.stdout or result.stderr).strip()[-200:])
    for name, why in (("GITHUB_PAT", "push and pull requests"), ("GLAP_TOKEN", "deployed")):
        print(f"{name}: {'set' if os.environ.get(name) else 'MISSING, needed for ' + why}")
    sys.exit(result.returncode)


def fetch():
    if not (REPO / ".git").exists():
        ROOT.mkdir(parents=True, exist_ok=True)
        git("clone", f"https://github.com/{SLUG}.git", str(REPO))
    git("fetch", "--prune", "origin", cwd=REPO)


def cmd_start(args):
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{2,50}", args.slug):
        die("slug must be 3-51 characters: a-z, 0-9 and -")
    fetch()
    path = ROOT / "worktrees" / args.slug
    if path.exists():
        die(f"{path} already exists; continue there, or remove it with finish {args.slug}")
    git("worktree", "add", "-b", f"hermes/{args.slug}", str(path), "origin/main", cwd=REPO)
    print(path)


def cmd_finish(args):
    path = ROOT / "worktrees" / args.slug
    if not path.exists():
        die(f"{path} does not exist")
    # git refuses to remove a worktree with uncommitted work.
    git("worktree", "remove", str(path), cwd=REPO)
    print(f"removed {path}; the branch hermes/{args.slug} is kept")


def guard(top):
    problems, warnings = [], []
    if git("status", "--porcelain", cwd=top):
        problems.append("uncommitted changes; commit them, because only commits are evaluated")
    base = git("merge-base", "origin/main", "HEAD", cwd=top)
    files = [f for f in git("diff", "--name-only", "-z", base, "HEAD", cwd=top).split("\0") if f]
    if not files:
        problems.append("the branch has no changes")
    problems += [f"{f}: only the owner changes this file" for f in files if FORBIDDEN.search(f)]
    current = None
    for line in git("diff", "--unified=0", base, "HEAD", cwd=top).splitlines():
        if line.startswith("+++ "):
            current = line[6:]
        elif line.startswith("+") and SECRETS.search(line):
            problems.append(f"{current}: an added line looks like a secret, and the repository is public")
    ignored = [f for f in git("ls-files", "-o", "-i", "--exclude-standard", "-z", cwd=top).split("\0")
               if f and "__pycache__" not in f]
    warnings += [f"{f}: ignored by .gitignore, so Nix and the PR will not see it" for f in ignored[:20]]
    behind = git("rev-list", "--count", "HEAD..origin/main", cwd=top)
    if behind != "0":
        warnings.append(f"origin/main is {behind} commits ahead of this branch; rebase before pushing")
    lint = top / "checks/lint-buildenv-paths.py"
    if lint.exists():
        result = subprocess.run([sys.executable, str(lint), str(top)], capture_output=True, text=True)
        if result.returncode:
            problems.append(result.stderr.strip())
    if any(f.startswith("darwin/") for f in files):
        warnings.append("darwin/ changed; Macs do not deploy through comin and are not evaluated here")
    return base, files, problems, warnings


def report(problems, warnings):
    for w in warnings:
        print(f"WARNING: {w}")
    if problems:
        die("\n".join(problems))


def cmd_check(args):
    top, _ = worktree(args)
    git("fetch", "origin", cwd=REPO)
    _, files, problems, warnings = guard(top)
    report(problems, warnings)
    print(f"ok: {len(files)} files changed")


def drv_paths(revision, hosts):
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / f"{revision}.json"
    known = json.loads(path.read_text()) if path.exists() else {}
    for host in hosts:
        if known.get(host, {}).get("drv"):
            continue
        started = time.time()
        drv, error = nix_eval(revision, f"nixosConfigurations.{host}.config.system.build.toplevel.drvPath", "--raw")
        known[host] = {"drv": drv, "error": error}
        path.write_text(json.dumps(known, indent=1))
        print(f"  {revision[:8]} {host}: {'ok' if drv else 'FAILED'} ({time.time() - started:.0f} s)", flush=True)
    return known


def cmd_affected(args):
    top, _ = worktree(args)
    base, _, problems, warnings = guard(top)
    report(problems, warnings)
    head = git("rev-parse", "HEAD", cwd=top)
    raw, error = nix_eval(head, "nixosConfigurations", "--json", "--apply", "builtins.attrNames")
    if error:
        die(f"the flake does not evaluate\n{error}")
    every = json.loads(raw)
    hosts = args.hosts.split(",") if args.hosts else every
    unknown = sorted(set(hosts) - set(every))
    if unknown:
        die(f"no such host: {', '.join(unknown)}; hosts are {', '.join(every)}")
    new = drv_paths(head, hosts)
    old = drv_paths(base, hosts)
    result = {"changed": [], "unchanged": [], "broken": {}, "already_broken": {}, "fixed": []}
    for host in hosts:
        before, after = old[host], new[host]
        if after["error"]:
            result["already_broken" if before["error"] else "broken"][host] = after["error"]
        elif before["error"]:
            result["fixed"].append(host)
        else:
            result["unchanged" if before["drv"] == after["drv"] else "changed"].append(host)
    if len(hosts) < len(every):
        result["not_evaluated"] = sorted(set(every) - set(hosts))
    kiwix = top / "nixos/modules/homelab/kiwix-server.nix"
    if "shikisha" in result["changed"] and kiwix.exists() and "toString zimFile" in kiwix.read_text():
        result["note"] = ("shikisha changes on every commit, because kiwix-server.nix embeds the source path; "
                          "judge by the diff whether this change touches it")
    print(json.dumps(result, indent=2))
    sys.exit(1 if result["broken"] else 0)


def github(method, path, payload=None):
    request = urllib.request.Request(
        GITHUB_API + path, method=method,
        data=None if payload is None else json.dumps(payload).encode(),
        headers={"Authorization": f"Bearer {os.environ['GITHUB_PAT']}",
                 "Accept": "application/vnd.github+json", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as e:
        die(f"GitHub {method} {path}: HTTP {e.code} {e.read().decode(errors='replace')[:400]}")


def cmd_pr(args):
    top, branch = worktree(args)
    if not os.environ.get("GITHUB_PAT"):
        die(f"GITHUB_PAT is not set in this profile; hand branch {branch} in {top} to the default profile")
    git("fetch", "origin", cwd=REPO)
    _, _, problems, warnings = guard(top)
    body = Path(args.body_file).read_text()
    if SECRETS.search(body) or SECRETS.search(args.title):
        problems.append("the title or body looks like it holds a secret")
    report(problems, warnings)
    helper = "!f() { echo username=x-access-token; echo \"password=$GITHUB_PAT\"; }; f"
    git("-c", "credential.helper=", "-c", f"credential.helper={helper}",
        "push", "origin", f"HEAD:refs/heads/{branch}", cwd=top,
        env={k: os.environ[k] for k in ("PATH", "HOME", "GITHUB_PAT") if k in os.environ}
        | {"GIT_TERMINAL_PROMPT": "0"})
    owner = SLUG.split("/")[0]
    head = urllib.parse.quote(f"{owner}:{branch}", safe=":")
    existing = github("GET", f"/repos/{SLUG}/pulls?state=open&head={head}")
    pull = existing[0] if existing else github("POST", f"/repos/{SLUG}/pulls", {
        "title": args.title, "body": body, "head": branch, "base": "main"})
    print(pull["html_url"])


def prometheus(expression):
    token = os.environ.get("GLAP_TOKEN") or die("GLAP_TOKEN is not set in this profile")
    url = f"{PROMETHEUS}/api/v1/query?" + urllib.parse.urlencode({"query": expression})
    request = urllib.request.Request(url, headers={"Authorization": f"Bearer {token}"})
    with urllib.request.urlopen(request, timeout=20) as response:
        return json.load(response)["data"]["result"]


def deploy_state(target, wanted):
    """Classify each host against the target commit."""
    hosts = {}

    def record(expression, key, pick):
        for series in prometheus(expression):
            host = series["metric"].get("instance", "?").split(":")[0]
            hosts.setdefault(host, {})[key] = pick(series)

    record("comin_commit_info", "tracked", lambda s: s["metric"].get("commit", ""))
    record("comin_deployed_commit_info", "deployed", lambda s: s["metric"].get("commit", ""))
    record("comin_sync_state", "sync", lambda s: s["value"][1])
    for step in ("eval", "build", "deploy"):
        record(f"comin_{step}_success == 0", f"{step}_failed", lambda s: True)

    def includes(commit):
        if not commit:
            return False
        return git("merge-base", "--is-ancestor", target, commit, cwd=REPO, check=False).returncode == 0

    states = {}
    for host in wanted or sorted(hosts):
        h = hosts.get(host)
        if h is None:
            states[host] = "no data (off, unreachable, or not monitored)"
        elif not includes(h.get("tracked")):
            states[host] = f"has not fetched it yet (at {h.get('tracked') or '?'})"
        elif any(h.get(f"{s}_failed") for s in ("eval", "build", "deploy")):
            step = next(s for s in ("eval", "build", "deploy") if h.get(f"{s}_failed"))
            states[host] = f"FAILED: {step}"
        elif includes(h.get("deployed")) or h.get("sync") == "2":
            states[host] = "deployed"
        else:
            states[host] = "building"
    return states


def cmd_deployed(args):
    fetch()
    target = git("rev-parse", "--verify", f"{args.commit}^{{commit}}", cwd=REPO)
    if git("merge-base", "--is-ancestor", target, "origin/main", cwd=REPO, check=False).returncode:
        die(f"{args.commit} is not on main; use the merge commit")
    wanted = args.hosts.split(",") if args.hosts else None
    deadline = time.time() + args.wait * 60
    while True:
        states = deploy_state(target, wanted)
        waiting = [h for h, s in states.items() if s == "building" or s.startswith("has not")]
        if not waiting or time.time() >= deadline:
            break
        time.sleep(30)
    print(json.dumps(states, indent=2))
    failed = any(s.startswith("FAILED") for s in states.values())
    sys.exit(1 if failed else 2 if waiting or not states else 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    def add(name, run, summary):
        p = sub.add_parser(name, help=summary)
        p.set_defaults(run=run)
        return p

    add("doctor", cmd_doctor, "check nix and credentials")
    add("start", cmd_start, "make a branch and worktree from origin/main").add_argument("slug")
    add("finish", cmd_finish, "remove a clean worktree").add_argument("slug")
    p = add("check", cmd_check, "check the committed diff")
    p.add_argument("--dir")
    p = add("affected", cmd_affected, "evaluate hosts before and after")
    p.add_argument("--dir")
    p.add_argument("--hosts", help="comma-separated; default is every host")
    p = add("pr", cmd_pr, "push the branch and open a pull request")
    p.add_argument("--dir")
    p.add_argument("--title", required=True)
    p.add_argument("--body-file", required=True)
    p = add("deployed", cmd_deployed, "track a merged commit across hosts")
    p.add_argument("commit")
    p.add_argument("--hosts")
    p.add_argument("--wait", type=int, default=0, help="minutes")
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
