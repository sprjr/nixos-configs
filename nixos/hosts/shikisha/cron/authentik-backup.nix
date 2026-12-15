{ config, pkgs, lib, ... }:

{
  systemd = {
    timers."authentik-backup" = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "Sun *-*-* 22:00:00 UTC";
        Persistent = "true";
        Unit = "authentik-backup.service";
      };
    };
    services."authentik-backup" = {
      path = [ pkgs.docker pkgs.util-linux pkgs.coreutils ];
      after = [ "tailscaled.service" "netbird-default.service" ];
      wants = [ "tailscaled.service" "netbird-default.service" ];
      unitConfig.RequiresMountsFor = [ "/var/lib/nextcloud/data" ];
      # Probe the server's TCP port: a readdir/statfs on a dead hard mount
      # never returns, and timeout cannot interrupt it.
      serviceConfig.ExecStartPre = [
        (pkgs.writeShellScript "require-nextcloud-data" ''
          for _ in $(seq 1 24); do
            if findmnt -t nfs,nfs4 -M /var/lib/nextcloud/data >/dev/null &&
               timeout -k 2 3 ${pkgs.bash}/bin/bash -c 'exec 3<>/dev/tcp/dauntless/2049' 2>/dev/null; then
              exit 0
            fi
            sleep 5
          done
          echo "dauntless NFS is not answering after 120s" >&2
          exit 1
        '')
      ];
      script = ''
        set -eu
        BACKUP_DIR="/home/patrick/.docker/authentik/db_backups"
        DEST_DIR="/var/lib/nextcloud/data/patrick/files/Tech/Backups/Authentik (monthly)"
        FILENAME="$(date +%Y-%m-%d)-authentik-postgres-backup.sql"
        PROM_FILE="/var/lib/prometheus-node-exporter/textfile/authentik_backup.prom"

        trap 'rm -f "$BACKUP_DIR/$FILENAME.tmp" "$DEST_DIR/$FILENAME.tmp"' EXIT

        mkdir -p "$BACKUP_DIR" "$DEST_DIR"

        docker exec -i authentik-postgresql-1 /usr/local/bin/pg_dump \
          --username authentik authentik > "$BACKUP_DIR/$FILENAME.tmp"
        grep -q 'PostgreSQL database dump complete' "$BACKUP_DIR/$FILENAME.tmp"
        mv "$BACKUP_DIR/$FILENAME.tmp" "$BACKUP_DIR/$FILENAME"

        printf 'authentik_backup_last_dump_timestamp_seconds %s\n' "$(date +%s)" > "$PROM_FILE.tmp"
        mv "$PROM_FILE.tmp" "$PROM_FILE"

        cp "$BACKUP_DIR/$FILENAME" "$DEST_DIR/$FILENAME.tmp"
        mv "$DEST_DIR/$FILENAME.tmp" "$DEST_DIR/$FILENAME"
      '';
      serviceConfig = {
        Type = "oneshot";
        TimeoutStartSec = "20min";
        User = "root";
      };
    };
  };
}
