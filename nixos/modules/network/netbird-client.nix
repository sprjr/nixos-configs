{ config, lib, pkgs, ... }:

let
  cfg = config.homelab.netbird-client;
in
{
  options.homelab.netbird-client.setupKey = lib.mkOption {
    type = lib.types.str;
    default = "netbird/setup-key-workstations";
    description = "SOPS key path holding the reusable NetBird setup key.";
  };

  config = {
    sops.secrets."${cfg.setupKey}" = {
      sopsFile = ../../../sops-nix/relay.yaml;
    };

    services.netbird.clients.default = {
      port = 51820;
      interface = "netbird0";
      # Binds the overlay resolver on :53, which hardening's capability set forbids
      hardened = false;
      login.enable = true;
      login.setupKeyFile = config.sops.secrets."${cfg.setupKey}".path;
      login.systemdDependencies = lib.optional (config.systemd.services ? sops-secrets-rendered) "sops-secrets-rendered.service";
      config.ManagementURL = {
        Scheme = "https";
        Host = "nb.rawliyosh.com:443";
      };
      # Keep port 22 on netbird0 for OpenSSH instead of NetBird's built-in server
      config.ServerSSHAllowed = false;
    };

    systemd.services.netbird-default.restartTriggers = [
      config.environment.etc."netbird-default/config.d/50-nixos.json".source
    ];

    systemd.services.netbird-default-login.wantedBy = [ "multi-user.target" ];

    # Tailscale MagicDNS re-registers its search domain and outranks NetBird for short names
    services.tailscale.extraUpFlags = [ "--accept-dns=false" ];

    # Tailscale's ts-input drops 100.64.0.0/10 sources arriving off tailscale0; NetBird lives in that range
    networking.firewall.extraCommands = ''
      iptables -w -C INPUT -i netbird0 -j ACCEPT 2>/dev/null ||
        iptables -w -I INPUT -i netbird0 -j ACCEPT
      iptables -w -C INPUT -i lo -s 100.92.0.0/16 -j ACCEPT 2>/dev/null ||
        iptables -w -I INPUT -i lo -s 100.92.0.0/16 -j ACCEPT
    '';

    # ts-input drops 100.64.0.0/10 ingress, so accept NetBird sources inside that chain where INPUT order cannot shadow them
    systemd.services.netbird-ts-input = {
      description = "Accept NetBird traffic in Tailscale's ts-input chain";
      after = [ "tailscaled.service" "netbird-default.service" ];
      partOf = [ "tailscaled.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        for _ in $(seq 30); do
          ${pkgs.iptables}/bin/iptables -w -C ts-input -s 100.64.0.0/10 ! -i tailscale0 -j DROP 2>/dev/null && break
          sleep 1
        done
        ${pkgs.iptables}/bin/iptables -w -C ts-input -i netbird0 -j ACCEPT 2>/dev/null ||
          ${pkgs.iptables}/bin/iptables -w -I ts-input 1 -i netbird0 -j ACCEPT 2>/dev/null || true
        ${pkgs.iptables}/bin/iptables -w -C ts-input -i lo -s 100.92.0.0/16 -j ACCEPT 2>/dev/null ||
          ${pkgs.iptables}/bin/iptables -w -I ts-input 1 -i lo -s 100.92.0.0/16 -j ACCEPT 2>/dev/null || true
      '';
    };
  };
}
