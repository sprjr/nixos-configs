{
  config,
  pkgs,
  lib,
  ...
}:

{
  imports = [ ../../modules/system/sops.nix ];

  sops.secrets.cloudflare-api-token = {
    owner = "root";
    mode = "0400";
  };

  services.hermes-fileshare.enable = true;
  homelab.frigate.enable = true;

  services.blender-mcp.enable = true;

  services.frigate-analyzer = {
    enable = true;
    # Needs frigate/control-token in sops-nix/sops.yaml
    remoteControl.enable = true;
    notify.raven.enable = true;
  };

  services.security-mode.enable = true;

  networking.hostName = "badgey";

  homelab.netbird-client.setupKey = "netbird/setup-key-servers";

  homelab.k3s = {
    enable = true;
    role = "agent";
    serverAddr = "https://100.92.80.240:6443";
  };

  homelab.garage = {
    enable = true;
    nodeName = "badgey";
    netbirdIP = "100.92.2.143";
    rpcPublicAddr = "http://100.92.2.143:3901";
    replicationFactor = 1;
    dataDir = "/var/lib/garage/data";
  };

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    auto-optimise-store = true;
  };
  nixpkgs.config.allowUnfree = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  time.timeZone = "America/Denver";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "us";

  networking.networkmanager.enable = true;
  networking.firewall.enable = true;
  networking.firewall.interfaces.netbird0.allowedTCPPorts = [ 443 ];

  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      rocmPackages.clr
      rocmPackages.clr.icd
    ];
  };

  services.ollama = {
    package = pkgs.ollama-rocm;
    # Navi 10 (gfx1010) — verified with rocminfo
    environmentVariables.HSA_OVERRIDE_GFX_VERSION = "10.1.0";
  };

  services.t3code = {
    enable = true;
    settings.textGenerators.ollama = {
      kind = "openaiCompatible";
      label = "Ollama (local)";
      baseUrl = "http://127.0.0.1:11434/v1";
      # T3 requires a non-empty key; local Ollama ignores it.
      apiKey = "ollama";
      enabled = true;
    };
  };

  services.caddy = {
    enable = true;
    globalConfig = "default_bind 100.92.2.143";
    virtualHosts."hermes.rawliyosh.com" = {
      listenAddresses = [ "100.92.2.143" ];
      useACMEHost = "hermes.rawliyosh.com";
      logFormat = ''
        output file /var/log/caddy/hermes.log
        format json
      '';
      extraConfig = ''
        @mesh remote_ip 100.64.0.0/10
        handle @mesh {
          reverse_proxy 127.0.0.1:9119
        }
        respond 403
      '';
    };
  };

  systemd.services.caddy = {
    after = [ "netbird-default.service" ];
    wants = [ "netbird-default.service" ];
  };

  services.fail2ban = {
    enable = true;
    jails.caddy-hermes-401 = {
      filter = {
        Definition = {
          failregex = ''^\{.*? "(client_ip|remote_ip)"\s*:\s*"<HOST>" .*? "status"\s*:\s*401[,}].*$'';
          datepattern = ''"ts"\s*:\s*{EPOCH}'';
        };
      };
      settings = {
        logpath = "/var/log/caddy/hermes.log";
        backend = "auto";
        port = "443";
        maxretry = 5;
        findtime = "10m";
        bantime = "1h";
      };
    };
  };

  security.acme = {
    acceptTerms = true;
    defaults.email = "acme@rawliyosh.com";
    certs."hermes.rawliyosh.com" = {
      group = "caddy";
      dnsProvider = "cloudflare";
      credentialFiles = {
        "CLOUDFLARE_DNS_API_TOKEN_FILE" = config.sops.secrets.cloudflare-api-token.path;
      };
      postRun = "systemctl reload caddy.service";
    };
  };

  nix = {
    optimise.automatic = true;
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 21d";
    };
  };

  zramSwap = {
    enable = false;
    algorithm = "zstd";
    memoryPercent = 50;
    priority = 100;
  };

  environment.systemPackages = with pkgs; [
    git
    vim
    curl
    duf
    wget
    amdtop
    htop
    cryptsetup
    tpm2-tools
    btrfs-progs
    compsize
    rocmPackages.rocminfo
    rocmPackages.rocm-smi
    sops
  ];

  services.tailscale.enable = true;

  services.unit-failure-notify = {
    enable = true;
    ntfyUrlFile = config.sops.secrets."monitoring/ntfy/comin-url".path;
  };

  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = [ "/" ];
  };

  homelab.winTest = {
    enable = true;
    isoPath = "/var/lib/libvirt/isos/win11.iso";
    firmwareFeatures = [ ];
    tpm = false;
  };

  system.stateVersion = "25.11";
}
