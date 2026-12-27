# Backup coverage

From nixos-configs at commit 517fa97. When a module is added or a backup job appears, check the repository again: `search_files` for `borg`, `restic`, `rsync`, `pg_dump` and `backup`.

## Has an off-host copy

| Data | Copy | Measured |
|---|---|---|
| Immich library on wopr | Borg to Hetzner and to Unraid | Yes, as `borgmatic_*` |
| Authentik database on shikisha | Weekly dump, copied to the Nextcloud share on dauntless | Yes, as `authentik_backup_*` and the unit state |

wopr is not in this repository, so it may hold backups that cannot be seen here.

## Has only a copy on the same host

| Data | Copy |
|---|---|
| Hermes, `/var/lib/hermes-agent` on badgey | 14 daily snapshots in `/.snapshots/hermes-agent` |
| Paperless on shikisha | Nightly export to `/var/lib/paperless/export` |

## No backup defined in the repository

| Host | Data |
|---|---|
| shikisha | `/var/lib/opentodo`, `/var/lib/donetick`, `/var/lib/lubelogger`, `/var/lib/zipline`, Memos, Radicale collections, the Miniflux database, Grafana, Home Assistant |
| badgey | `/var/lib/garage`, Frigate recordings and database |
| ds9 | `/var/lib/linkding`, `/var/lib/netbird`, `/var/lib/ntfy-sh`, Uptime Kuma |

Forgejo repositories and Nextcloud data sit on dauntless over NFS. Whether dauntless is backed up is not visible here.

A copy on the same disk protects against a bad edit, not against losing the disk. Never describe it as a backup without saying that.
