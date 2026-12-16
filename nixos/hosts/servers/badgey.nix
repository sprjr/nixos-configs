{
  config,
  pkgs,
  lib,
  ...
}:

{
  imports = [ ../../modules/system/sops.nix ];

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
