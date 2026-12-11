{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib)
    escapeShellArg
    mkEnableOption
    mkIf
    mkOption
    types
    ;

  cfg = config.services.android-adb;

  commands =
    lib.flatten (
      lib.mapAttrsToList (
        ns: keys:
        lib.mapAttrsToList (k: v: "shell settings put ${ns} ${k} ${escapeShellArg (toString v)}") keys
      ) cfg.settings
    )
    ++ map (p: "shell pm disable-user --user 0 ${escapeShellArg p}") cfg.disabledPackages
    ++ map (p: "shell pm enable ${escapeShellArg p}") cfg.enabledPackages;

  applyScript = pkgs.writeShellScriptBin "android-adb-apply" ''
    set -uo pipefail

    ADB=${escapeShellArg "${pkgs.android-tools}/bin/adb"}
    DEVICE=${escapeShellArg (if cfg.device == null then "" else cfg.device)}

    adb_cmd() {
      if [ -n "$DEVICE" ]; then
        "$ADB" -s "$DEVICE" "$@"
      else
        "$ADB" "$@"
      fi
    }

    for _ in $(seq "${toString cfg.waitSeconds}"); do
      state=$(adb_cmd get-state 2>/dev/null || true)
      [ "$state" = "device" ] && break
      sleep 1
    done

    if [ "$state" != "device" ]; then
      echo "android-adb: no authorized device after ${toString cfg.waitSeconds}s (state: ''${state:-none})"
      exit 0
    fi

    failed=0

    ${lib.concatMapStrings (c: ''
      if ! adb_cmd ${c} >/dev/null 2>&1; then
        echo "android-adb: failed: ${c}" >&2
        failed=$((failed + 1))
      fi
    '') commands}

    ${cfg.extraCommands}

    if [ "$failed" -gt 0 ]; then
      echo "android-adb: $failed operation(s) failed" >&2
      exit 1
    fi

    echo "android-adb: applied"
  '';

  connectScript = pkgs.writeShellScriptBin "android-adb-connect" ''
    set -uo pipefail

    ADB=${escapeShellArg "${pkgs.android-tools}/bin/adb"}
    STATIC=${escapeShellArg (
      if cfg.wifi == null then
        ""
      else if cfg.wifi.address == null then
        ""
      else
        "${cfg.wifi.address}:${toString cfg.wifi.port}"
    )}

    "$ADB" start-server >/dev/null 2>&1 || true

    connected() {
      [ -n "$1" ] && [ "$("$ADB" -s "$1" get-state 2>/dev/null)" = "device" ]
    }

    for _ in $(seq "${toString (if cfg.wifi == null then 0 else cfg.wifi.waitSeconds)}"); do
      if [ -n "$STATIC" ]; then
        "$ADB" connect "$STATIC" >/dev/null 2>&1 || true
        if connected "$STATIC"; then
          echo "android-adb: connected $STATIC"
          exit 0
        fi
      fi

      target=$("$ADB" mdns services 2>/dev/null | ${pkgs.gawk}/bin/awk '/_adb-tls-connect\._tcp/ {print $NF; exit}')
      if [ -n "$target" ]; then
        "$ADB" connect "$target" >/dev/null 2>&1 || true
        if connected "$target"; then
          echo "android-adb: connected $target via mDNS"
          exit 0
        fi
      fi

      sleep 1
    done

    echo "android-adb: no wireless device after ${toString (if cfg.wifi == null then 0 else cfg.wifi.waitSeconds)}s (enable wireless debugging on the device)" >&2
    exit 0
  '';

  serviceName = "android-adb-apply";
in
{
  options.services.android-adb = {
    enable = mkEnableOption "declarative Android device management over ADB";

    user = mkOption {
      type = types.str;
      default = "patrick";
      description = "User that runs the ADB server and the apply service.";
    };

    device = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "adb serial or host:port. Null targets the single attached device.";
    };

    wifi = mkOption {
      type = types.nullOr (
        types.submodule {
          options = {
            address = mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "Device IP for adb tcpip mode. Null discovers the port over mDNS.";
            };
            port = mkOption {
              type = types.port;
              default = 5555;
              description = "Port used with address; ignored for mDNS discovery.";
            };
            waitSeconds = mkOption {
              type = types.int;
              default = 60;
              description = "Seconds to keep retrying the wireless connection.";
            };
          };
        }
      );
      default = null;
      description = "Connect to the device over Wi-Fi before applying settings.";
    };

    waitSeconds = mkOption {
      type = types.int;
      default = 30;
      description = "Seconds to wait for the device to authorize before giving up.";
    };

    settings = mkOption {
      type = types.attrsOf (types.attrsOf (types.either types.str types.int));
      default = { };
      example = {
        global.window_animation_scale = "0.5";
        secure.install_non_market_apps = 1;
      };
      description = "Android settings to apply, nested namespace -> key -> value.";
    };

    disabledPackages = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "com.example.bloat" ];
      description = "Packages to disable for user 0.";
    };

    enabledPackages = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Packages to re-enable for user 0.";
    };

    extraCommands = mkOption {
      type = types.lines;
      default = "";
      description = "Shell appended to the apply script; use adb_cmd to reach the device.";
    };
  };

  config = mkIf cfg.enable {
    systemd.services.android-adb-connect = mkIf (cfg.wifi != null) {
      description = "Connect to Android device over Wi-Fi";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        User = cfg.user;
        RemainAfterExit = true;
        ExecStart = "${connectScript}/bin/android-adb-connect";
      };
    };

    systemd.services.${serviceName} = {
      description = "Apply declarative Android settings over ADB";
      wants = [ "network.target" ] ++ lib.optional (cfg.wifi != null) "android-adb-connect.service";
      after = [ "network.target" ] ++ lib.optional (cfg.wifi != null) "android-adb-connect.service";
      path = [ pkgs.android-tools ];
      serviceConfig = {
        Type = "oneshot";
        User = cfg.user;
        RemainAfterExit = false;
        ExecStart = "${applyScript}/bin/android-adb-apply";
      };
    };

    environment.systemPackages = [
      pkgs.android-tools
      applyScript
    ] ++ lib.optional (cfg.wifi != null) connectScript;

    services.udev.extraRules = ''
      SUBSYSTEM=="usb", ATTR{idVendor}=="18d1", ATTR{idProduct}=="4ee7", ACTION=="add", TAG+="systemd", ENV{SYSTEMD_WANTS}="${serviceName}.service"
    '';
  };
}
