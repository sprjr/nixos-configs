{
  config,
  pkgs,
  home-manager,
  heywoodlh-configs,
  ...
}:

let
  heywoodlh-darwin-modules = (heywoodlh-configs + "/darwin/modules/default.nix");
in
{
  imports = [
    home-manager.darwinModules.home-manager
    heywoodlh-darwin-modules
    ../modules/sketchybar.nix
  ];

  system = {
    primaryUser = "patrick";
    defaults = {
      dock = {
        persistent-apps = [
          "/System/Applications/Messages.app"
          "/Applications/Firefox.app"
          "/System/Applications/System Settings.app"
          "/Applications/Line.app"
          "/Applications/Steam.app"
          "/Applications/Battle.net.app"
          "/Applications/Discord.app"
          "/Applications/Thunderbird.app"
          "/Applications/Ghostty.app"
          "/Applications/1Password.app"
          "/Applications/Signal.app"
        ];
      };
      NSGlobalDomain = {
        _HIHideMenuBar = true;
      };
      controlcenter = {
        BatteryShowPercentage = true;
        Bluetooth = true;
        NowPlaying = true;
      };
    };
  };

  # Define user settings
  users.users.patrick = {
    description = "Patrick Rawlinson";
    name = "patrick";
    home = "/Users/patrick";
    shell = pkgs.zsh;
    # These packages will only be installed for your user
    # The binaries will be available in the following path: /etc/profiles/per-user/$USER/bin
    packages = [
      pkgs.bash
      pkgs.gcc
      pkgs.git
      pkgs.gnupg
      pkgs.netbird
      pkgs.pinta
      pkgs.sops
    ];
  };

  launchd.daemons.netbird = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/sh"
        "-c"
        "mkdir -p /var/run/netbird && exec ${pkgs.netbird}/bin/netbird service run"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "/var/log/netbird.log";
      StandardErrorPath = "/var/log/netbird.err.log";
    };
  };

  # Homebrew configuration
  homebrew = {
    enable = true;
    # Enable auto-clean
    onActivation.cleanup = "zap";
    # Packages / Formulae
    brews = [
      "bash"
      "bat"
      "btop"
      "docker-compose"
      "duf"
      #"firefox" # re-add later
      "fish"
      "glow" # markdown reader
      "htop"
      "hyfetch"
      "kind"
      "lsd"
      "lsusb"
      "mtr"
      "nmap"
      "opentofu"
      "tldr"
      "watch"
      "zsh"
    ];
    extraConfig = ''
      cask_args appdir: "~/Applications"
    '';
    # Casks
    casks = [
      "1password"
      "battle-net"
      "bitwarden"
      "discord"
      "docker-desktop"
      "font-jetbrains-mono-nerd-font"
      "ghostty"
      "hermes-desktop"
      "hermes-conduit"
      "iterm2"
      "localsend"
      "microsoft-remote-desktop"
      "minecraft"
      "moonlight"
      "obsidian"
      "shortcat"
      "signal"
      "steam"
      "tailscale-app"
      "telegram"
      "thunderbird"
      "vlc"
      "zennotes/tap/zennotes"
    ];
    taps = [
      #"homebrew/cask-drivers"
    ];
  };

  # Home-Manager configuration
  home-manager.extraSpecialArgs = {
    spicetify-nix = null;
    configRoot = null;
  };
  home-manager.users.patrick.imports = [ ../../home/darwin-home.nix ];

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  nix.gc = {
    automatic = true;
    interval = {
      Weekday = 0;
      Hour = 2;
      Minute = 0;
    };
    options = "--delete-older-than 14d";
  };

  nix.optimise.automatic = true;

  # Sketchybar and Yabai
  #heywoodlh.darwin.sketchybar.enable = true;
  patrick.darwin.sketchybar.enable = true;
  heywoodlh.darwin.yabai.enable = true;

  system.stateVersion = 4;
}
