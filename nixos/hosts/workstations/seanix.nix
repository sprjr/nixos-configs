{
  config,
  pkgs,
  lib,
  home-manager,
  nixpkgs-stable,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;
  pkgs-stable = nixpkgs-stable.legacyPackages.${system};
in
{
  imports = [
    home-manager.nixosModules.home-manager
    ../../modules/hardware/ca0132-ae5.nix
    ../../modules/system/esp-tooling.nix
    ../../modules/gaming/gaming-mode.nix
  ];

  # LUKS disk swap is the fallback after zram; zram-only tuning thrashes it.
  boot.kernel.sysctl = {
    "vm.swappiness"   = 60;
    "vm.page-cluster" = 3;
  };

  services.earlyoom.enable = true;

  services.android-adb = {
    enable = true;
    wifi = {
      address = "raven";
      waitSeconds = 120;
    };
    settings = {
      global.window_animation_scale = "0.5";
      global.transition_animation_scale = "0.5";
      global.animator_duration_scale = "0.5";
    };
  };

  # Zen Kernel (default is undeclared, or `pkgs.linuxPackages_latest;`
  #boot.kernelPackages = pkgs.linuxPackages_zen; # commented out to test nvidia zen kernel package in the nvidia config module

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Staged: lanzaboote Secure Boot (see GUIDE-seanix-secureboot.md); replaces the systemd-boot line above
  #boot.loader.systemd-boot.enable = lib.mkForce false;
  #boot.lanzaboote = {
  #  enable = true;
  #  pkiBundle = "/var/lib/sbctl";
  #  autoGenerateKeys.enable = true;
  #};
  boot.initrd.systemd.tpm2.enable = true;
  boot.initrd.availableKernelModules = [ "tpm_tis" "tpm_crb" ];

  boot.initrd.luks.devices."luks-f9b0a070-8711-4b4a-84ac-a70044729daf" = {
    device = "/dev/disk/by-uuid/f9b0a070-8711-4b4a-84ac-a70044729daf";
    crypttabExtraOpts = [ "tpm2-device=auto" ];
  };
  networking.hostName = "seanix"; # Define your hostname.

  # USB Realtek WiFi adapter dongle
  boot.kernelModules = [ "r8188eu" ];
  hardware.usb-modeswitch.enable = true;
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTRS{idVendor}=="0bda", ATTRS{idProduct}=="1a2b", RUN+="${pkgs.usb-modeswitch}/bin/usb_modeswitch -KW -v 0bda -p 1a2b"
  '';

  # Disable NetworkManager-wait-online.service
  systemd.services.NetworkManager-wait-online.enable = false;

  # Enable flakes
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  nix.channel.enable = false;

  hardware.enableAllFirmware = true;

  # Bluetooth
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  services.blueman.enable = true; # GUI management

  # Enable networking
  networking.networkmanager.enable = true; # Cannot be used with "networking.wireless.enable = true"
  #networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Wake-on-LAN: apply magic-packet wake to the wired NIC so a WoL boot
  # (paired with TPM2 LUKS auto-unlock) can bring seanix up fully headless.
  networking.networkmanager.ensureProfiles.profiles = {
    "seanix-wol" = {
      connection = {
        id = "seanix-wol";
        type = "ethernet";
        autoconnect = true;
      };
      "802-3-ethernet" = {
        wake-on-lan = 64; # NM_SETTING_WIRED_WAKE_ON_LAN_MAGIC
      };
      ipv4 = {
        method = "auto";
      };
      ipv6 = {
        method = "auto";
      };
    };
  };

  # Firewall Port allowances
  networking.firewall.allowedTCPPortRanges = [
    # KDE Connect
    {
      from = 1714;
      to = 1764;
    }
  ];
  networking.firewall.allowedUDPPortRanges = [
    # KDE Connect
    {
      from = 1714;
      to = 1764;
    }
  ];

  # Enable Docker and Podman
  virtualisation = {
    docker.enable = true;
    podman.enable = true;
  };

  # Set your time zone.
  time.timeZone = "America/Denver";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Configure keymap in X11
  services.xserver = {
    enable = true;
    xkb = {
      layout = "us";
      variant = "";
    };
  };

  # Enable CUPS to print documents.
  services.printing.enable = true;

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };

  # Enable touchpad support (enabled default in most desktopManager).
  services.libinput.enable = true;

  # Fonts
  fonts.packages = [
    pkgs.nerd-fonts.hack
    pkgs.nerd-fonts.droid-sans-mono
    pkgs.nerd-fonts.jetbrains-mono
  ];

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Enable OpenRGB udev rules
  services.hardware.openrgb.enable = true;

  # Enable Steam
  programs.steam.enable = true;

  # Flatpaks
  services.flatpak.enable = true;
  services.flatpak.packages = [
    "io.github.maniacx.BudsLink"
  ];

  # Tailscale
  services.tailscale.enable = true;
  homelab.netbird-client.setupKey = "netbird/setup-key-workstations";
  # to fix broken internet when using an exit node
  networking.firewall.checkReversePath = "loose";

  # Mullvad
  networking.iproute2.enable = true;

  # Wireguard
  networking.wireguard.enable = true;

  # 1Password
  programs._1password = {
    enable = true;
  };
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "patrick" ];
  };

  # Needed this to run bash scripts
  services.envfs.enable = true;

  # claude-config sync; see docs/GUIDE-claude-sync.md
  services.syncthing-client.claudeConfig.enable = true;

  nixpkgs.overlays = [
    (final: prev: {
      python3Packages = prev.python3Packages.overrideScope (
        pyFinal: pyPrev: {
          textual = pyPrev.textual.overridePythonAttrs (old: {
            doCheck = false; # skip failed tests
          });
        }
      );
    })
  ];

  # System packages (user-specific packages live in home-manager profiles)
  environment.systemPackages = with pkgs; [
    cryptsetup
    fanctl
    file
    git
    lshw
    nvtopPackages.nvidia
    pciutils
    pipewire
    #sbctl # Staged: Secure Boot
    sops
    tailscale
    tpm2-tools
    usb-modeswitch
    usbutils
    vim
    vulkan-tools
    wget
    zsh
  ];

  # Host-specific packages for patrick (not needed system-wide)
  users.users.patrick.packages = with pkgs; [
    # AV utilities
    alsa-plugins
    alsa-utils
    obs-studio
    pavucontrol
    pulseaudio
    qjackctl

    # Tools
    ansible
    blender
    distrobox
    distrobox-tui
    easyeffects
    freetube
    gamescope
    gimp
    iotop
    kubectl
    kind
    looking-glass-client
    lyrebird
    opencode
    opencv
    orthanc
    pinta
    python313
    python313Packages.pip
    terraform
    typst
    umu-launcher
    weasis

    # Gaming
    faugus-launcher
  ];

  # Garbage collect
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # nix-store optimise
  nix.optimise.automatic = true;

  system.stateVersion = "24.05"; # Did you read the comment?
}
