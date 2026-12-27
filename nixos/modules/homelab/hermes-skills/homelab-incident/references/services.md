# Where services run

Taken from nixos-configs at commit 517fa97. Confirm in the repository when it matters; `units --host H` lists the units that are logging now.

| Host | Role | Services |
|---|---|---|
| shikisha | Main server | Prometheus, Loki, Grafana, Caddy (metrics proxy on 8443), PostgreSQL, k3s server, Home Assistant, Mosquitto, Paperless, Miniflux, Memos, Radicale, Forgejo, Jellyfin, Syncthing hub. Docker: donetick, opentodo, lubelogger, zipline |
| badgey | AI and cameras | Hermes, Ollama, Frigate and its analyzer, Kokoro TTS, Garage, T3 Code, Caddy (mesh only), k3s agent |
| ds9 | Public VPS | Caddy (public sites), NetBird server, ntfy, Uptime Kuma, linkding |
| wopr | Not in this repository | Immich, Plex and related apps, the borgmatic backups, a second Home Assistant |
| dauntless | NFS server | Shares mounted on shikisha under `/mnt/unraid` and `/var/lib/nextcloud/data` |

## Unit names

- Docker containers: `docker-<name>.service`. Podman containers: `podman-<name>.service`.
- Deploys: `comin.service`. The switch itself also logs under `nixos-rebuild-switch-to-configuration.service` or comin.
- Secrets: `sops-secrets-rendered.service`. Many services wait for it, so when it fails, look there first.
- Mesh: `netbird-default.service`, `tailscaled.service`.

## Shared causes

| Symptom | Check first |
|---|---|
| Several public sites down | ds9: `caddy.service`, then the mesh between ds9 and shikisha |
| One public site down | The upstream service on its own host |
| Every login fails | Authentik on shikisha, port 9000 |
| Forgejo, Nextcloud data or the Authentik backup failing | NFS from dauntless |
| Several services on one host failed together | `sops-secrets-rendered.service`, disk space, memory kills, then a deploy |
| All metrics and logs missing | shikisha or its Caddy is down; this skill is blind, so check Uptime Kuma on ds9 |
| Camera alerts stopped | badgey: `frigate.service`, `frigate-analyzer.service`; shikisha: `mosquitto.service` |
