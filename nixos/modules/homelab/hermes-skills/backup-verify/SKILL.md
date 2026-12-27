---
name: backup-verify
description: Check backup freshness, coverage and restore drills.
version: 1.0.0
author: Patrick Rawlinson (sprjr), Hermes Agent
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [backup, borg, restore, homelab, disaster-recovery]
    category: homelab
    requires_toolsets: [terminal]
required_environment_variables:
  - name: GLAP_TOKEN
    prompt: Metrics proxy token
    help: Already in the hermes-agent container environment
    required_for: reading backup metrics
  - name: PROMETHEUS_URL
    prompt: Prometheus base URL
    help: Already in the hermes-agent container environment
    required_for: reading backup metrics
---

# Backup Verify Skill

Answers three separate questions: did the backups run, what is not backed up, and has a restore ever worked. It does not run backups or restores.

## When to Use

- "Are my backups OK?", or a question about whether some data is safe.
- A scheduled backup check reported a problem.
- Before a migration, disk change or host replacement.
- The user wants to test a restore.

## Quick Reference

| Command | Purpose |
|---|---|
| `python3 ${HERMES_SKILL_DIR}/scripts/backup_status.py status` | Every set, with its last restore test |
| `python3 ${HERMES_SKILL_DIR}/scripts/backup_status.py` | Problems only; silent when all is well |
| `... record-drill <set> pass --note "..."` | Log a restore drill |

Sets: `immich-hetzner`, `immich-unraid`, `authentik`, `hermes-local`.

## Procedure

**Checking backups**

1. Run `status`.
2. Read `${HERMES_SKILL_DIR}/references/coverage.md`. If the user asked about one service, answer for that service first.
3. Report in this order: anything failing, data with no off-host copy, restores never tested.
4. For a failure, use `homelab-incident` to read the unit's logs.

**Restore drill**

1. Pick the set never tested, or tested longest ago. Send its steps from `${HERMES_SKILL_DIR}/references/restore-drills.md`.
2. Judge the output the user sends back against the pass condition. Do not soften a failure.
3. Record it with `record-drill`. Record a pass only from output you have seen.

**Adding a backup** is a configuration change: use `nixos-change`. The destination and its credentials are the owner's decision.

## Scheduling

A no-agent cron job runs the script daily and stays silent when nothing is wrong. Cron runs only files in `scripts/`, so copy it there first, and copy it again when the skill changes. The job needs `GLAP_TOKEN` and `PROMETHEUS_URL` in `terminal.env_passthrough`.

## Pitfalls

- **`unknown` is not `ok`.** It means the check could not see the answer.
- **A recent run is not a usable backup.** Only a drill shows that.
- **`hermes-local` shares a disk with the original.** Always say so.
- **The age limits are assumptions:** 8 days for Immich and Authentik, 2 for Hermes. If the real schedule differs, change `MAX_AGE` through `nixos-change`.

## Verification

- Every set has a line in `status`, and each claim about coverage matches the current repository.
