---
name: homelab-apis
description: Use the CalDAV, LubeLogger and Dawarich APIs.
version: 1.0.0
author: Patrick Rawlinson (sprjr), Hermes Agent
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [caldav, calendar, radicale, lubelogger, vehicle, dawarich, location, api]
    category: homelab
    requires_toolsets: [terminal]
    related_skills: [homelab-incident, tasks, paperless, reading-digest]
required_environment_variables:
  - name: CALDAV_PASSWORD
    prompt: Radicale password
    help: Already in the hermes-agent container environment
    required_for: calendars
  - name: LUBELOGGER_API_KEY
    prompt: LubeLogger API key
    help: Already in the hermes-agent container environment
    required_for: vehicle records
  - name: DAWARICH_API_KEY
    prompt: Dawarich API key
    help: Already in the hermes-agent container environment
    required_for: location history
---

# Homelab APIs Skill

Routes to the owner's own API notes for services that have no skill of their own. The notes stay outside this skill because they are encrypted in the repository.

## When to Use

- Calendar events or CalDAV tasks in Radicale.
- Vehicles: fuel, service, mileage or reminders in LubeLogger.
- Places, trips or location history in Dawarich.

For other services, use their skills: metrics and logs `homelab-incident`, documents `paperless`, feeds and bookmarks `reading-digest`, to-dos `tasks`.

## Procedure

1. Read the one file for the service with `read_file`. All are in the folder `/opt/data/references`:

   | Service | File | Address and credential variables |
   |---|---|---|
   | Radicale | `caldav-api.md` | `CALDAV_URL`, `CALDAV_USER`, `CALDAV_PASSWORD` |
   | LubeLogger | `lubelogger-api.md` | `LUBELOGGER_URL`, `LUBELOGGER_API_KEY` |
   | Dawarich | `dawarich-api.md` | `DAWARICH_URL`, `DAWARICH_API_KEY` |
   | Prometheus and Loki | `monitoring-api.md` | Only when `homelab-incident` is not enough |

2. Follow that file. Where it and this skill disagree, the file is right.
3. Read the record before changing it. Get a yes before deleting anything or changing several records.

## Pitfalls

- **Name credentials by variable.** Never print one, or write one into a script or a reply.
- **Location history is sensitive.** Answer the question asked; do not list coordinates or a day's movements unless the user wants that.
- **Do not copy these notes** into the repository, a skill or a pull request.

## Verification

- Read the record back after each change and compare it.
