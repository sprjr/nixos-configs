{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.homelab.memos;
in
{
  options.homelab.memos = {
    enable = lib.mkEnableOption "Memos note server";

    port = lib.mkOption {
      type = lib.types.port;
      default = 5230;
      description = "TCP port Memos listens on.";
    };

    instanceUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://localhost:${toString cfg.port}";
      description = "URL Memos advertises in share links and its instance profile.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.memos = {
      enable = true;
      package = pkgs.callPackage ../../../pkgs/memos { };
      settings = {
        MEMOS_MODE = "prod";
        MEMOS_ADDR = "0.0.0.0";
        MEMOS_PORT = toString cfg.port;
        MEMOS_DATA = toString config.services.memos.dataDir;
        MEMOS_DRIVER = "sqlite";
        MEMOS_INSTANCE_URL = cfg.instanceUrl;
      };
    };

    systemd.services.memos.serviceConfig = {
      Restart = "always";
      RestartSec = lib.mkForce 5;
    };

    networking.firewall.interfaces = lib.genAttrs [ "tailscale0" "netbird0" ] (iface: {
      allowedTCPPorts = [ cfg.port ];
    });
  };
}
