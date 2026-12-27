---
name: nixos-change
description: Change nixos-configs safely, from edit to deploy check.
version: 1.0.0
author: Patrick Rawlinson (sprjr), Hermes Agent
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [nixos, nix, flake, comin, pull-request, homelab, deploy]
    category: homelab
    requires_toolsets: [terminal]
    related_skills: [github, requesting-code-review]
required_environment_variables:
  - name: GITHUB_PAT
    prompt: GitHub token
    help: Already in the hermes-agent container environment
    required_for: pushing a branch and opening a pull request
  - name: GLAP_TOKEN
    prompt: Metrics proxy token
    help: Already in the hermes-agent container environment
    required_for: checking which hosts deployed a commit
  - name: PROMETHEUS_URL
    prompt: Prometheus base URL
    help: Already in the hermes-agent container environment
    required_for: checking which hosts deployed a commit
---

# NixOS Change Skill

Takes a change to `sprjr/nixos-configs` from a fresh branch to a pull request, then confirms the hosts deployed it. It does not merge, edit secrets, or run anything on a host.

**Merging to `main` is a production deploy.** comin on every NixOS host polls `main` about once a minute, builds, and switches as root. There is no staging. No CI evaluates pull requests, so `affected` is the only check before the owner merges.

## When to Use

- Any request to add, change, fix or remove something in the homelab or workstation NixOS configuration.
- "Did it deploy?" after a merge.

Not for changing Hermes' own runtime state, or for investigating a live problem; use `homelab-incident` for that.

## Prerequisites

- `nix` or `nix-portable`. Run `doctor` first. If it finds neither, set `NIXOS_CHANGE_NIX`, for example to `/path/to/nix-portable nix`.
- Credentials are in the default profile only. In a specialist profile, stop after `affected` and hand the branch name and folder back.

## How to Run

    python3 ${HERMES_SKILL_DIR}/scripts/nixos_change.py <command>

## Quick Reference

| Command | Purpose |
|---|---|
| `doctor` | Check nix and credentials |
| `start <slug>` | New branch `hermes/<slug>` in its own worktree; prints the folder |
| `check --dir D` | Forbidden files, secrets, ignored files, repository lint |
| `affected --dir D [--hosts a,b]` | Evaluate hosts before and after; lists changed and broken |
| `pr --dir D --title T --body-file F` | Push and open a pull request |
| `deployed <commit> [--hosts a,b] [--wait 30]` | Track a merged commit |
| `finish <slug>` | Remove the worktree |

## Procedure

1. **Start** a worktree. Read the modules involved and one similar module before editing. Match their style.
2. **Edit only what was asked.** Mention unrelated problems in the reply instead of fixing them.
3. **Commit** in the worktree, with a message like the recent ones on `main`, such as `feat(homelab): add X on shikisha`.
4. **Run `check`.** Fix every error. Read every warning.
5. **Run `affected`.** It takes about a minute per host and evaluates each twice, so run it in the background. Use `--hosts` while iterating, and all hosts before the pull request.
   - `broken` must be empty.
   - `changed` must match what the change should touch. If an unexpected host appears, find out why before going on.
   - `already_broken` hosts were failing before. Report them; do not fix them here.
6. **Open the pull request.** The body says what changes, which hosts change, what was evaluated, and any manual step with its order.
7. **Stop. The owner merges.** Give them the link, the changed hosts and the main risk.
8. **After the merge,** run `deployed <merge commit> --hosts <changed hosts> --wait 30` in the background. Then check the service itself, not only the deploy.
9. **Run `finish`** once it is deployed.

## Pitfalls

- **Evaluation is not a build.** A wrong hash, a failed compile or two packages providing the same file still pass. Say "evaluates", never "works".
- **New secrets come first.** A `sops.secrets` entry whose key is missing from `sops-nix/sops.yaml` breaks that host. Never edit `sops-nix/`. Give the owner the key name and wait until it is on `main`.
- **The repository is public.** No tokens, private addresses beyond those already there, or descriptions of unfixed vulnerabilities in commits or pull requests.
- **`.gitignore` hides new files.** It excludes `scripts/`, `tests/`, `*bak*` and similar names, and Nix cannot see an ignored file. `check` lists them.
- **A config change may not restart its service.** Containers here often read a file rendered by sops or a init unit. Check for `restartUnits` or `restartTriggers`, or name the restart as a manual step.
- **Networking, SSH, boot and disk changes can lock a host out.** Ask the owner to try them with `nixos-rebuild test` at the machine before merging.
- **`deployed` shows "no data"** for hosts that are off or not scraped: `whale`, `cerritos` and `badgey-next` among them.

## Verification

- `affected` ran on the exact commit in the pull request, for every host.
- After the merge, each changed host reads `deployed`, and the service answers.
