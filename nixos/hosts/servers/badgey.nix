{
  config,
  pkgs,
  lib,
  ...
}:

{
  imports = [
    ../../modules/system/sops.nix
    ../../modules/homelab/santa-tracker.nix
  ];

  homelab.santa-tracker.enable = true;

  services.hermes-fileshare.enable = true;
  homelab.frigate.enable = true;

  services.blender-mcp.enable = true;
  services.kokoro-tts.enable = true;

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

  sops.templates."t3code-ollama-env" = {
    mode = "0400";
    restartUnits = [ "t3code.service" ];
    content = ''
      OLLAMA_API_KEY=${config.sops.placeholder."hermes-agent/cloud-api-key"}
    '';
  };

  services.t3code = {
    enable = true;
    settings = {
      textGenerators.ollama = {
        kind = "openaiCompatible";
        label = "Ollama (local)";
        baseUrl = "http://127.0.0.1:11434/v1";
        # T3 requires a non-empty key; local Ollama ignores it.
        apiKey = "ollama";
        enabled = true;
      };
      providerInstances.opencode = {
        driver = "opencode";
        enabled = true;
      };
    };
  };

  systemd.services.t3code = {
    after = [ "sops-secrets-rendered.service" ];
    requires = [ "sops-secrets-rendered.service" ];
    serviceConfig.EnvironmentFile = [ config.sops.templates."t3code-ollama-env".path ];
  };

  services.caddy = {
    enable = true;
    globalConfig = ''
      default_bind 100.92.2.143
      auto_https disable_redirects
    '';
    virtualHosts."hermes.mesh.rawliyosh.com" = {
      listenAddresses = [ "100.92.2.143" ];
      logFormat = ''
        output file /var/log/caddy/hermes.log
        format json
      '';
      extraConfig = ''
        tls internal
        @mesh remote_ip 100.64.0.0/10
        handle @mesh {
          handle /root.crt {
            root * /var/lib/caddy/.local/share/caddy/pki/authorities/local
            file_server
          }
          reverse_proxy 127.0.0.1:9119
        }
        respond 403
      '';
    };
    virtualHosts."nightshift.mesh.rawliyosh.com" = {
      listenAddresses = [ "100.92.2.143" ];
      extraConfig = ''
        tls internal
        encode gzip zstd
        @mesh remote_ip 100.64.0.0/10
        handle @mesh {
          root * /var/lib/nightshift-site
          file_server
        }
        respond 403
      '';
    };
  };

  systemd.services.caddy = {
    after = [ "netbird-default.service" ];
    wants = [ "netbird-default.service" ];
    preStart = ''
      i=0
      until ${pkgs.iproute2}/bin/ip -4 addr show dev netbird0 | grep -Fq '100.92.2.143'; do
          i=$((i + 1))
          [ "$i" -ge 30 ] && { echo "netbird0 has no 100.92.2.143 after 30s" >&2; exit 1; }
          sleep 1
      done
    '';
  };

  services.fail2ban = {
    enable = true;
    jails.caddy-hermes-401 = {
      filter = {
        Definition = {
          failregex = ''^\{\s*.*?"(?:client_ip|remote_ip)"\s*:\s*"<HOST>".*?"status"\s*:\s*401[,}].*$'';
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
