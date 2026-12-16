{
  config,
  pkgs,
  lib,
  ...
}:

let
  cfg = config.services.security-mode;
  stateDir = "/var/lib/security-mode";

  daemon = import ./security-mode-py.nix { inherit pkgs; };

  configFile = pkgs.writeText "security-mode.json" (
    builtins.toJSON {
      mqtt_host = cfg.mqttHost;
      mqtt_port = 1883;
      mqtt_user = "hermes";
      ha_url = cfg.haUrl;
      presence_entity = cfg.presenceEntity;
      state_dir = stateDir;
      poll_seconds = cfg.pollSeconds;
      presence_max_age = cfg.presenceMaxAge;
      modes = cfg.modes;
      auto = {
        away = cfg.awayMode;
        home_dark = cfg.darkMode;
        home = cfg.homeMode;
      };
    }
  );

  hardening = {
    User = "security-mode";
    Group = "security-mode";
    WorkingDirectory = stateDir;
    StateDirectory = "security-mode";
    NoNewPrivileges = true;
    PrivateTmp = true;
    ProtectHome = true;
    ProtectSystem = "strict";
    ProtectKernelTunables = true;
    ProtectControlGroups = true;
    RestrictAddressFamilies = [
      "AF_UNIX"
      "AF_INET"
      "AF_INET6"
    ];
    RestrictNamespaces = true;
    LockPersonality = true;
    SystemCallFilter = [
      "@system-service"
      "~@privileged"
    ];
  };
in
{
  options.services.security-mode = {
    enable = lib.mkEnableOption "home security alert mode selector";

    mqttHost = lib.mkOption {
      type = lib.types.str;
      default = "shikisha";
      description = "MQTT broker host.";
    };

    haUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://shikisha:8123";
      description = "Home Assistant base URL.";
    };

    presenceEntity = lib.mkOption {
      type = lib.types.str;
      default = "device_tracker.pixel_8_2";
      description = "Tracker whose departure raises the away mode.";
    };

    pollSeconds = lib.mkOption {
      type = lib.types.int;
      default = 30;
      description = "Presence poll interval.";
    };

    presenceMaxAge = lib.mkOption {
      type = lib.types.int;
      default = 7200;
      description = "Seconds a tracker reading stays trusted; older readings never change the mode.";
    };

    modes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "Green Alert"
        "Yellow Alert"
        "Red Alert"
        "Stand Down"
      ];
      description = "Selectable modes, published to Home Assistant.";
    };

    awayMode = lib.mkOption {
      type = lib.types.str;
      default = "Red Alert";
      description = "Mode applied while the tracked phone is away.";
    };

    darkMode = lib.mkOption {
      type = lib.types.str;
      default = "Yellow Alert";
      description = "Mode applied at home after sunset.";
    };

    homeMode = lib.mkOption {
      type = lib.types.str;
      default = "Green Alert";
      description = "Mode applied at home during daylight.";
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets = {
      "mosquitto/hermes-password".restartUnits = [ "security-mode.service" ];
      ha_token.restartUnits = [ "security-mode.service" ];
    };

    users.users.security-mode = {
      isSystemUser = true;
      group = "security-mode";
      home = stateDir;
    };
    users.groups.security-mode = { };

    systemd.services.security-mode = {
      description = "Home security mode selector";
      after = [
        "network-online.target"
        "mosquitto.service"
        "sops-secrets-rendered.service"
      ];
      wants = [ "network-online.target" ];
      requires = [ "sops-secrets-rendered.service" ];
      wantedBy = [ "multi-user.target" ];
      restartTriggers = [ configFile ];
      serviceConfig = hardening // {
        ExecStart = "${daemon}/bin/security-mode --config ${configFile}";
        LoadCredential = [
          "mqtt-password:${config.sops.secrets."mosquitto/hermes-password".path}"
          "ha-token:${config.sops.secrets.ha_token.path}"
        ];
        Restart = "always";
        RestartSec = 15;
      };
    };
  };
}
