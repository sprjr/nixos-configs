{ config, lib, pkgs, ... }:

let
  cfg = config.gaming-mode;
  marker = "/run/user/${toString config.users.users.${cfg.user}.uid}/gaming-mode.active";
  gamingMode = pkgs.writeShellScriptBin "gaming-mode" ''
    marker="${marker}"
    lock="${marker}.lock"
    usage() {
      echo "Usage: gaming-mode {on <reason>|off <reason>|status}" >&2
    }
    case "$1" in
      on)
        reason=''$2
        if [ -z "$reason" ]; then usage; exit 2; fi
        install -d -m 0700 "$(dirname "$marker")"
        (
          flock 9
          if ! grep -qxF "$reason" "$marker" 2>/dev/null; then
            printf '%s\n' "$reason" >> "$marker"
          fi
        ) 9>"$lock"
        ;;
      off)
        reason=''$2
        if [ -z "$reason" ]; then usage; exit 2; fi
        (
          flock 9
          if [ -f "$marker" ]; then
            tmp=$(mktemp)
            grep -vxF "$reason" "$marker" > "$tmp" || true
            if [ -s "$tmp" ]; then
              mv "$tmp" "$marker"
            else
              rm -f "$marker" "$tmp"
            fi
          fi
        ) 9>"$lock"
        ;;
      status)
        if [ -s "$marker" ]; then echo on; else echo off; fi
        ;;
      *)
        usage
        exit 2
        ;;
    esac
  '';
in

# Marker-based gaming/streaming mode; gamemode and sunshine toggle /run/user/<uid>/gaming-mode.active.
{
  options.gaming-mode = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to enable marker-based gaming/streaming mode.";
    };
    user = lib.mkOption {
      type = lib.types.str;
      default = "patrick";
      description = "User whose /run/user directory holds the marker file.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = gamingMode;
      description = "The gaming-mode script package.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.${cfg.user}.uid = lib.mkDefault 1000;

    programs.gamemode.settings.custom.start = "${cfg.package}/bin/gaming-mode on game";
    programs.gamemode.settings.custom.stop = "${cfg.package}/bin/gaming-mode off game";

    environment.systemPackages = [ cfg.package ];

    systemd.services.sunshine.unitConfig.ConditionPathExists = lib.mkIf config.services.sunshine.enable "!${marker}";
  };
}
