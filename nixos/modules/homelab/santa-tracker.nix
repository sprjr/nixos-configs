{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.homelab.santa-tracker;
  staticDir = ./santa-tracker;
in
{
  options.homelab.santa-tracker = {
    enable = lib.mkEnableOption "Santa Tracker static site";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8300;
      description = "TCP port Caddy listens on for the Santa Tracker.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.caddy = {
      enable = true;
      virtualHosts = {
        ":${toString cfg.port}" = {
          listenAddresses = [ "0.0.0.0" ];
          extraConfig = ''
            root * ${staticDir}
            file_server
            header /schedule.json Cache-Control "no-cache, no-store, must-revalidate"
            header /schedule.json Pragma "no-cache"
          '';
        };
      };
    };

    # The kids' tablets reach shikisha on the house LAN; open the port there.
    # Tailscale/NetBird access is also acceptable, but the primary audience is LAN.
    networking.firewall.allowedTCPPorts = [ cfg.port ];
  };
}
