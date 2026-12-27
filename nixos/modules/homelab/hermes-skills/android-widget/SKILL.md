---
name: android-widget
description: Build and update Android home screen widgets.
version: 1.0.0
author: Patrick Rawlinson (sprjr), Hermes Agent
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [android, widget, home-screen, apk, dashboard]
    category: mobile
    requires_toolsets: [terminal]
    config:
      - key: android_widget.data_dir
        description: Folder where widget data documents are published
        default: "/opt/data/nightshift-site/widget-data"
        prompt: Widget data folder
      - key: android_widget.base_url
        description: Address the phone uses to read that folder
        default: "https://nightshift.mesh.rawliyosh.com/widget-data"
        prompt: Widget data base URL
      - key: android_widget.ca_url
        description: Root certificate of the private CA behind base_url, empty if it is public
        default: "https://hermes.mesh.rawliyosh.com/root.crt"
        prompt: Private CA certificate URL
---

# Android Widget Skill

Builds a native Android widget as a signed APK and keeps its content fresh from a small JSON document that Hermes publishes. It does not install the APK: the user does that on the phone. It does not cover iOS, Wear OS or full apps.

The two halves are separate. **Content** changes by publishing new JSON, with no rebuild. **Looks, address, tap target or refresh interval** change by rebuilding and reinstalling.

## When to Use

- The user asks for a home screen widget, or to see something at a glance on their Android phone.
- The user asks to change, fix or refresh a widget built here.

First check for a simpler route. If the value is already a Home Assistant entity and plain text is enough, tell the user that the Home Assistant Android app has its own entity and template widgets, and let them choose.

For something urgent, use a notification. A widget refreshes every 15 minutes at best, and Android can delay it.

## Prerequisites

- x86_64 Linux and about 1.5 GB free. No root and no Gradle.
- `python3 ${HERMES_SKILL_DIR}/scripts/widget.py setup` installs the JDK and Android build tools once. It stops until the user accepts the Android SDK licence. Send them the link it prints, and pass `--accept-licenses` only after they say yes.
- A phone on Android 12 or later that can reach `android_widget.base_url`.

## How to Run

Run every command with the `terminal` tool:

    python3 ${HERMES_SKILL_DIR}/scripts/widget.py <command>

## Quick Reference

| Command | Purpose |
|---|---|
| `setup [--accept-licenses]` | Install the toolchain, or confirm it is ready |
| `new <id> --label L --url U [--tap T] [--refresh 30] [--cells 2x2] [--ca FILE]` | Create a project |
| `check <id>` | Check the config, layouts and Java |
| `check-data <file or url> [--ca FILE]` | Check a data document |
| `build <id>` | Build, sign and verify; prints the APK path |

| Path | Content |
|---|---|
| `/opt/data/android-widget/projects/<id>/widget.json` | Label, address, tap target, interval, size |
| `/opt/data/android-widget/projects/<id>/app/` | Layouts, colors, Java |
| `/opt/data/android-widget/signing.*` | Signing key for every widget |

Data document:

```json
{
  "title": "Targets",
  "big": "2 down",
  "tone": "bad",
  "caption": "31 monitored",
  "rows": [{"label": "wopr:9100", "value": "down", "tone": "bad"}],
  "updated": 1798300000,
  "stale_minutes": 90
}
```

`updated` is required, and so is `big` or `rows`. A `tone` is `ok`, `warn`, `bad` or `muted`. All text values are strings.

## Procedure

1. **Settle the content.** Work out the one thing the user wants to know at a glance; that is `big`. Put supporting detail in `rows`, most important first, because small sizes drop rows from the end. Ask only if the data source is unclear.
2. **Write the data script.** Copy `${HERMES_SKILL_DIR}/templates/data.py` to `$HERMES_HOME/scripts/widget_<id>.py`. Change `OUT` and `collect()`. Keep the atomic write. Let errors raise, so the job reports them and the widget shows its data as old.
3. **Run the script once, then check the result** with `check-data` on the file. Compare the numbers with the source.
4. **Fetch the CA certificate** if `android_widget.ca_url` is set and `/opt/data/android-widget/private-ca.pem` is missing: `mkdir -p /opt/data/android-widget && curl -fsSk -o /opt/data/android-widget/private-ca.pem <ca_url>`. `-k` is acceptable only because that server runs on this same host. If it does not, ask the user for the file.
5. **Check the address the phone will use:** `check-data <base_url>/<id>.json --ca /opt/data/android-widget/private-ca.pem`.
6. **Schedule the script** with `cronjob_manage`: `no_agent=True`, the script's file name, every 15 to 30 minutes. Success prints nothing, so it stays silent. The job reads only its own profile's `scripts/` folder. If this profile lacks the tool, put the script in the default profile's `/opt/data/scripts/` and ask the user to have that profile schedule it.
7. **Create the project** with `new`. Use the same address and `--ca`. Set `--tap` to the page with the full detail, if there is one; app links such as `homeassistant://navigate/lovelace` also work.
8. **Change the looks only if asked.** Read `${HERMES_SKILL_DIR}/references/customizing.md` first.
9. **Build**, then deliver the APK by putting `MEDIA:<apk path>` in the reply. Include these steps:
   - Open the file and allow installs from this app if asked.
   - Open the new app once and tap **Add to home screen**.
   - If it shows an error, copy the text back here.

To change a widget later, edit the existing project or script. Never make a second project for the same widget.

## Pitfalls

- **No secrets in the widget.** Anyone holding the APK can read its address and strings. The data script uses the credential on this host and publishes only the result.
- **The data document is public to the whole network it is served on.** Leave out anything the user would not show every device there.
- **An environment variable is empty in the script.** Cron and terminal children get a filtered environment. The variable must be listed under `terminal.env_passthrough` in this profile's config. Ask the user to add it; do not copy the value into the script.
- **Never delete or replace the signing key.** Android refuses an update signed with a different key, and the user would have to uninstall and add the widget again.
- **Android blocks the install as an unverified developer.** Google is rolling out developer verification by country. The user can turn on Android's advanced flow for unverified apps, or install with `adb install -r`, which is exempt.
- **Certificate error on the phone, but not here.** The project was built without `--ca`, or the CA was regenerated. Set `ca` in `widget.json` and rebuild.
- **"HTTP 403" or "Offline" on the phone.** Usually the VPN is off. "Not JSON" errors usually mean a login page is answering.
- **Do not raise `API` in `widget.py` to fix a build.** A newer target adds permission rules that need testing on the phone.

## Verification

Before saying it works:

- `build` printed JSON with an APK path. This proves the APK compiles and is signed, not that it looks right.
- `check-data` passes on the address, not only on the file.
- The scheduled job ran once, and `updated` in the document moved.

Then ask the user for a screenshot and look at it with `vision_analyze`. Until then, say that the widget is built but not seen on a phone.
