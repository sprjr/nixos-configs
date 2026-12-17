{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.homelab.memos;
  clientSecret = config.sops.secrets."memos/oidc-client-secret".path;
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

    sops.secrets."memos/oidc-client-secret" = {
      owner = config.services.memos.user;
      mode = "0400";
    };

    environment.etc."memos/config/identity-providers.json".text = builtins.toJSON {
      identityProviders = [
        {
          name = "identity-providers/authentik";
          type = "OAUTH2";
          title = "Authentik";
          config.oauth2Config = {
            clientId = "memos";
            clientSecret = "\${file:${clientSecret}}";
            authUrl = "https://auth.rawliyosh.com/application/o/authorize/";
            tokenUrl = "https://auth.rawliyosh.com/application/o/token/";
            userInfoUrl = "https://auth.rawliyosh.com/application/o/userinfo/";
            scopes = [ "openid" "profile" "email" ];
            fieldMapping = {
              identifier = "sub";
              displayName = "name";
              email = "email";
              avatarUrl = "picture";
            };
          };
        }
      ];
    };

    environment.etc."memos/config/instance-settings.json".text = builtins.toJSON {
      instanceSettings = [
        {
          name = "instance/settings/ACCESS";
          accessSetting.accessMode = "INSTANCE_ACCESS_MODE_PRIVATE";
        }
      ];
    };

    networking.firewall.interfaces = lib.genAttrs [ "tailscale0" "netbird0" ] (iface: {
      allowedTCPPorts = [ cfg.port ];
    });
  };
}
