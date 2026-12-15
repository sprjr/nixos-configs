{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.t3code;

  settingsFile = (pkgs.formats.json { }).generate "t3code-settings.json" cfg.settings;

  home = "/home/${cfg.user}";
in
{
  options.services.t3code = {
    enable = lib.mkEnableOption "T3 Code server";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.t3code.override {
        enableClaude = true;
        enableOpencode = true;
      };
      description = "T3 Code package, with agent CLIs bundled on the server PATH.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "patrick";
      description = "User whose home holds the T3 state and repositories.";
    };

    address = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3773;
    };

    settings = lib.mkOption {
      type = (pkgs.formats.json { }).type;
      default = { };
      description = ''
        Merged over `~/.t3/userdata/settings.json` at every start, static keys winning.
        Runtime edits to other keys survive restarts.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    systemd.services.t3code = {
      description = "T3 Code server";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];

      environment = {
        HOME = home;
        T3CODE_TELEMETRY_ENABLED = "false";
      };

      preStart = ''
        settings=${home}/.t3/userdata/settings.json
        mkdir -p "$(dirname "$settings")"
        if [ ! -s "$settings" ]; then echo '{}' > "$settings"; fi
        ${pkgs.jq}/bin/jq -n \
          --argjson dynamic "$(cat "$settings")" \
          --slurpfile static ${settingsFile} \
          '$dynamic * $static[0]' > "$settings.new"
        mv "$settings.new" "$settings"
      '';

      serviceConfig = {
        User = cfg.user;
        WorkingDirectory = home;
        ExecStart = "${cfg.package}/bin/t3 serve --host ${cfg.address} --port ${toString cfg.port} --no-browser";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
