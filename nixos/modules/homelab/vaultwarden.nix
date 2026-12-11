{
  config,
  lib,
  ...
}:

let
  cfg = config.homelab.vaultwarden;
in
{
  options.homelab.vaultwarden = {
    enable = lib.mkEnableOption "Vaultwarden, reachable only over the Tailscale and Netbird overlays";

    domain = lib.mkOption {
      type = lib.types.str;
      description = "Public vault URL, terminated by the ds9 relay Caddy.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8222;
      description = "Plain HTTP port exposed to the overlays.";
    };

    signupsAllowed = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Allow account registration. Enable until the first account exists.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.vaultwarden = {
      enable = true;
      inherit (cfg) domain;
      backupDir = "/var/backup/vaultwarden";
      config = {
        ROCKET_ADDRESS = "0.0.0.0";
        ROCKET_PORT = cfg.port;
        SIGNUPS_ALLOWED = cfg.signupsAllowed;
        INVITATIONS_ALLOWED = false;
      };
    };

    networking.firewall.interfaces = {
      netbird0.allowedTCPPorts = [ cfg.port ];
      tailscale0.allowedTCPPorts = [ cfg.port ];
    };
  };
}
