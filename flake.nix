{
  description = "sprjr nix configs flake";

  inputs = {
    # Nix stuff
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-26.11";
    flake-utils.url = "github:numtide/flake-utils";
    # Other
    heywoodlh-configs.url = "github:heywoodlh/nixos-configs/699bb88";
    comin = {
      url = "github:nlewo/comin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    bootvine = {
      url = "git+https://codeberg.org/wvhulle/bootvine";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    kotoba = {
      url = "github:sprjr/kotoba";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-facter-modules.url = "github:nix-community/nixos-facter-modules";
    darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    ghostty = {
      url = "github:ghostty-org/ghostty";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    voxtype = {
      url = "github:peteonrails/voxtype/v1.3.2";
    };
    concord = {
      url = "github:chojs23/concord/v2.8.0";
    };
    hokum = {
      url = "github:anomalyco/hokum";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    zennotes = {
      url = "github:ZenNotes/zennotes";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hyprsession = {
      url = "github:tiecia/hyprsession";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    caelestia-shell = {
      url = "github:caelestia-dots/shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware/master";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };
    # nix-on-droid master carries the proot TCSETS2 fix (upstream #529) and now tracks latest nixpkgs.
    nix-on-droid = {
      url = "github:nix-community/nix-on-droid/df611d5358360092b1d2e7e756f94b23843bd9d6";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nvidia-patch = {
      url = "github:icewind1991/nvidia-patch-nixos";
      inputs.nixpkgs.follows = "flake-utils";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    spicetify-nix = {
      url = "gitlab:kylesferrazza/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    thyx = {
      url = "github:rccyx/thyx";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # No nixpkgs follows: overlays.pinned needs its own nixpkgs to hit cache.lantian.pub
    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";
    # Staged: seanix Secure Boot (see GUIDE-seanix-secureboot.md)
    #lanzaboote = {
    #  url = "github:nix-community/lanzaboote/v1.2.0";
    #  inputs.nixpkgs.follows = "nixpkgs";
    #};
    ags = {
      url = "github:aylur/ags";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";
    weathr = {
      url = "github:Veirt/weathr";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Custom stuff
    dark-wallpaper-laptop = {
      url = "https://raw.githubusercontent.com/dharmx/walls/refs/heads/main/nord/a_cartoon_of_a_spider_man.jpg";
      flake = false;
    };
    # Additional wallpapers for the Hyprland rotating set (patrick.home.hyprland).
    dark-wallpaper-2 = {
      url = "https://raw.githubusercontent.com/dharmx/walls/refs/heads/main/unsorted/a_grey_building_with_many_small_squares.png";
      flake = false;
    };
    dark-wallpaper-3 = {
      url = "https://raw.githubusercontent.com/dharmx/walls/refs/heads/main/nord/a_graveyard_with_a_castle_and_trees.png";
      flake = false;
    };
    dark-wallpaper-4 = {
      url = "https://raw.githubusercontent.com/dharmx/walls/refs/heads/main/nord/a_close_up_of_a_moon.png";
      flake = false;
    };
    dark-wallpaper-5 = {
      url = "https://raw.githubusercontent.com/dharmx/walls/refs/heads/main/nord/a_moon_over_mountains_and_clouds.png";
      flake = false;
    };
    dark-wallpaper-6 = {
      url = "https://raw.githubusercontent.com/dharmx/walls/refs/heads/main/jackb/a_screenshot_of_a_computer_01.jpg";
      flake = false;
    };
    dark-wallpaper-7 = {
      url = "https://raw.githubusercontent.com/dharmx/walls/refs/heads/main/jackb/a_screenshot_of_a_computer.jpg";
      flake = false;
    };
    dark-wallpaper-8 = {
      url = "https://raw.githubusercontent.com/dharmx/walls/refs/heads/main/jackb/a_screen_shot_of_a_computer_01.jpg";
      flake = false;
    };
    whale-wallpaper = {
      url = "https://raw.githubusercontent.com/dharmx/walls/refs/heads/main/unsorted/a_cartoon_of_a_whale_flying_over_a_road.jpg";
      flake = false;
    };
  };

  outputs =
    inputs@{
      self,
      bootvine,
      comin,
      darwin,
      disko,
      flake-utils,
      ghostty,
      heywoodlh-configs,
      voxtype,
      concord,
      home-manager,
      hokum,
      hyprsession,
      #lanzaboote,
      kotoba,
      nix-cachyos-kernel,
      nix-flatpak,
      nixos-facter-modules,
      nixos-hardware,
      sops-nix,
      thyx,
      nix-on-droid,
      nixpkgs,
      nixpkgs-stable,
      spicetify-nix,
      stylix,
      weathr,
      dark-wallpaper-laptop,
      ...
    }:
    (flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
      in
      {
        # nixos targets
        packages.nixosConfigurations = {
          nx-01 = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs;
            modules = [
              comin.nixosModules.comin
              home-manager.nixosModules.home-manager
              nix-flatpak.nixosModules.nix-flatpak
              sops-nix.nixosModules.sops
              ./nixos/hardware-configuration/nx-01.nix
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/modules/desktop/greetd.nix
              ./nixos/hosts/workstations/nx-01.nix
              ./nixos/modules/desktop/hyprland.nix
              ./nixos/modules/desktop/stylix.nix
              ./nixos/modules/i18n/japanese-input.nix
              #./nixos/modules/system/attic-cache.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/system/comin-notify.nix
              ./nixos/modules/network/wifi.nix
              ./nixos/modules/network/resolved-dns.nix
              ./nixos/modules/network/netbird-client.nix
              ./nixos/modules/user/patrick.nix
              ./nixos/modules/desktop/zennotes.nix
              ./nixos/modules/homelab/syncthing-client-preset.nix
              ./nixos/modules/monitoring/alloy.nix
              ./nixos/modules/monitoring/node-exporter.nix
              ./nixos/modules/monitoring/nix-state-exporter.nix
              ./nixos/modules/monitoring/syncthing-exporter.nix
            ];
          };
          seanix = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs;
            modules = [
              comin.nixosModules.comin
              nix-flatpak.nixosModules.nix-flatpak
              sops-nix.nixosModules.sops
              #lanzaboote.nixosModules.lanzaboote
              ./nixos/hardware-configuration/seanix.nix
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/hosts/workstations/seanix.nix
              ./nixos/modules/desktop/greetd.nix
              ./nixos/modules/desktop/hyprland.nix
              ./nixos/modules/desktop/stylix.nix
              ./nixos/modules/i18n/japanese-input.nix
              ./nixos/modules/system/sops.nix
              ./nixos/modules/network/wifi.nix
              ./nixos/modules/network/netbird-client.nix
              ./nixos/modules/network/resolved-dns.nix
              ./nixos/modules/homelab/syncthing-client-preset.nix
              ./nixos/modules/gaming/sunshine.nix
              ./nixos/modules/gaming/cachyos-gaming.nix
              ./nixos/modules/gaming/mcpelauncher.nix
              ./nixos/modules/disks/seanix-mount.nix
              ./nixos/modules/homelab/ollama-nvidia.nix
              #./nixos/modules/system/attic-cache.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/system/comin-notify.nix
              ./nixos/modules/system/nvidia-seanix.nix
              ./nixos/modules/audio/boot-sound-seanix.nix
              ./nixos/modules/system/udev-scrcpy.nix
              ./nixos/modules/system/android-adb.nix
              ./nixos/modules/monitoring/alloy.nix
              ./nixos/modules/monitoring/node-exporter.nix
              ./nixos/modules/monitoring/nix-state-exporter.nix
              ./nixos/modules/monitoring/syncthing-exporter.nix
              ./nixos/modules/user/patrick-desktop.nix
              ./nixos/modules/desktop/zennotes.nix
            ];
          };
          shikisha = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs;
            modules = [
              comin.nixosModules.comin
              sops-nix.nixosModules.sops
              ./nixos/hardware-configuration/shikisha.nix
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/hosts/servers/shikisha.nix
              ./nixos/modules/disks/nfs-shares.nix
              #./nixos/modules/gaming/palworld-server.nix
              ./nixos/modules/monitoring/satisfactory-exporter.nix
              ./nixos/modules/monitoring/ha-exporter.nix
              ./nixos/hosts/shikisha/cron/authentik-backup.nix
              ./nixos/hosts/shikisha/cron/podcast-downloader.nix
              #./nixos/modules/network/scripts/net_watchdog.nix
              #./nixos/modules/homelab/attic.nix
              #./nixos/modules/system/attic-cache.nix
              #./nixos/modules/homelab/nextcloud.nix
              #./nixos/modules/homelab/certbot-mumble.nix
              ./nixos/modules/homelab/mosquitto.nix
              ./nixos/modules/homelab/jellyfin.nix
              ./nixos/modules/homelab/radicale.nix
              ./nixos/modules/homelab/lubelogger.nix
              ./nixos/modules/homelab/paperless.nix
              ./nixos/modules/homelab/forgejo.nix
              ./nixos/modules/homelab/zipline.nix
              ./nixos/modules/homelab/miniflux.nix
              ./nixos/modules/homelab/borg-status.nix
              ./nixos/modules/monitoring/grafana.nix
              ./nixos/modules/monitoring/glap-auth.nix
              ./nixos/modules/monitoring/grafana-stream.nix
              ./nixos/modules/monitoring/alloy.nix
              ./nixos/modules/monitoring/alloy-syslog.nix
              ./nixos/modules/monitoring/nuclei-scan.nix
              ./nixos/modules/monitoring/kev-watch.nix
              ./nixos/modules/monitoring/node-exporter.nix
              ./nixos/modules/monitoring/nix-state-exporter.nix
              ./nixos/modules/monitoring/syncthing-exporter.nix
              ./nixos/modules/network/resolved-dns.nix
              ./nixos/modules/network/netbird-client.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/system/comin-notify.nix
              ./nixos/modules/system/sops.nix
              ./nixos/modules/system/unit-failure-notify.nix
              ./nixos/modules/virtualisation/multiarch.nix
              ./nixos/modules/virtualisation/vm/haos-vm.nix
              ./nixos/modules/virtualisation/k3s.nix
              ./nixos/modules/system/ansible-host.nix
              ./nixos/modules/user/patrick.nix
            ];
          };
          voyager = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs;
            modules = [
              comin.nixosModules.comin
              home-manager.nixosModules.home-manager
              nix-flatpak.nixosModules.nix-flatpak
              sops-nix.nixosModules.sops
              ./nixos/hardware-configuration/voyager.nix
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/hosts/workstations/voyager.nix
              ./nixos/modules/desktop/greetd.nix
              ./nixos/modules/desktop/hyprland.nix
              ./nixos/modules/desktop/stylix.nix
              ./nixos/modules/i18n/japanese-input.nix
              #./nixos/modules/system/attic-cache.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/system/comin-notify.nix
              ./nixos/modules/system/fprintd.nix
              ./nixos/modules/network/wifi.nix
              ./nixos/modules/network/resolved-dns.nix
              ./nixos/modules/network/netbird-client.nix
              ./nixos/modules/user/patrick.nix
              ./nixos/modules/desktop/zennotes.nix
              ./nixos/modules/user/whale.nix
              ./nixos/modules/user/seagull.nix
              ./nixos/modules/desktop/whale-desktop.nix
              ./nixos/modules/homelab/syncthing-client-preset.nix
              ./nixos/modules/monitoring/alloy.nix
              ./nixos/modules/monitoring/node-exporter.nix
              #./nixos/modules/monitoring/nix-state-exporter.nix
              ./nixos/modules/monitoring/syncthing-exporter.nix
              ./nixos/modules/hardware/touchpad-inhibit.nix
              ./nixos/modules/gaming/mcpelauncher.nix
            ];
          };
          whale = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs // {
              diskDevice = "/dev/nvme0n1";
            };
            modules = [
              disko.nixosModules.disko
              nixos-facter-modules.nixosModules.facter
              comin.nixosModules.comin
              home-manager.nixosModules.home-manager
              sops-nix.nixosModules.sops
              ./nixos/modules/disks/disko-btrfs-luks.nix
              ./nixos/modules/system/tpm2-luks-enroll.nix
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/hosts/kiosks/whale.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/system/comin-notify.nix
              ./nixos/modules/network/wifi.nix
              ./nixos/modules/network/netbird-client.nix
              ./nixos/modules/user/patrick.nix
              ./nixos/modules/user/whale.nix
              ./nixos/modules/user/seagull.nix
              (
                { lib, ... }:
                lib.mkIf (builtins.pathExists ./nixos/hosts/whale/facter.json) {
                  facter.reportPath = ./nixos/hosts/whale/facter.json;
                }
              )
            ];
          };
          badgey = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs // {
              diskDevice = "/dev/sda";
              cerritosConfig = self.packages.${system}.nixosConfigurations.cerritos;
            };
            modules = [
              disko.nixosModules.disko
              nixos-facter-modules.nixosModules.facter
              comin.nixosModules.comin
              home-manager.nixosModules.home-manager
              sops-nix.nixosModules.sops
              ./nixos/modules/disks/disko-btrfs-luks.nix
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/hosts/servers/badgey.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/system/comin-notify.nix
              ./nixos/modules/system/unit-failure-notify.nix
              ./nixos/modules/network/wifi.nix
              ./nixos/modules/network/resolved-dns.nix
              ./nixos/modules/network/netbird-client.nix
              ./nixos/modules/user/patrick-server.nix
              ./nixos/modules/homelab/syncthing-client-preset.nix
              ./nixos/modules/monitoring/alloy.nix
              ./nixos/modules/monitoring/node-exporter.nix
              ./nixos/modules/monitoring/nix-state-exporter.nix
              ./nixos/modules/monitoring/syncthing-exporter.nix
              ./nixos/modules/homelab/ollama-server.nix
              ./nixos/modules/homelab/t3code.nix
              ./nixos/modules/homelab/frigate.nix
              ./nixos/modules/homelab/security-mode.nix
              ./nixos/modules/virtualisation/podman.nix
              ./nixos/modules/homelab/hermes-agent.nix
              ./nixos/modules/homelab/hermes-router.nix
              ./nixos/modules/virtualisation/vm/cerritos-vm.nix
              ./nixos/modules/virtualisation/vm/win-test.nix
              ./nixos/modules/homelab/hermes-backup.nix
              ./nixos/modules/homelab/hermes-fileshare.nix
              ./nixos/modules/homelab/frigate-analyzer
              ./nixos/modules/homelab/blender-mcp.nix
              ./nixos/modules/homelab/kokoro-tts.nix
              ./nixos/modules/homelab/ha-events.nix
              ./nixos/modules/homelab/storage/garage.nix
              ./nixos/modules/virtualisation/k3s.nix
              ./nixos/modules/system/ansible-host.nix
              (
                { lib, ... }:
                lib.mkIf (builtins.pathExists ./nixos/hosts/badgey/facter.json) {
                  facter.reportPath = ./nixos/hosts/badgey/facter.json;
                }
              )
            ];
          };
          # badgey-next — temporary: new badgey hardware (NVIDIA) until cutover
          badgey-next = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs // {
              # TODO: set from `ls -l /dev/disk/by-id` in the installer
              diskDevice = "/dev/disk/by-id/REPLACE-ME";
            };
            modules = [
              disko.nixosModules.disko
              nixos-facter-modules.nixosModules.facter
              comin.nixosModules.comin
              home-manager.nixosModules.home-manager
              sops-nix.nixosModules.sops
              ./nixos/modules/disks/disko-btrfs-luks.nix
              ./nixos/modules/system/tpm2-luks-enroll.nix
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/hosts/servers/badgey-next.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/system/comin-notify.nix
              ./nixos/modules/system/unit-failure-notify.nix
              ./nixos/modules/network/wifi.nix
              ./nixos/modules/network/resolved-dns.nix
              ./nixos/modules/network/netbird-client.nix
              ./nixos/modules/user/patrick-server.nix
              ./nixos/modules/monitoring/alloy.nix
              ./nixos/modules/monitoring/node-exporter.nix
              ./nixos/modules/monitoring/nix-state-exporter.nix
              ./nixos/modules/hardware/nvidia-headless.nix
              ./nixos/modules/homelab/ollama-server.nix
              (
                { lib, ... }:
                lib.mkIf (builtins.pathExists ./nixos/hosts/badgey-next/facter.json) {
                  facter.reportPath = ./nixos/hosts/badgey-next/facter.json;
                }
              )
            ];
          };
          # cerritos — NixOS VM hosted on badgey (libvirt/QEMU/KVM), segmented
          # NAT network, comin-managed. Hermes uses it as a declarative proxy host.
          cerritos = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs;
            modules = [
              comin.nixosModules.comin
              sops-nix.nixosModules.sops
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/hosts/vms/cerritos.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/network/resolved-dns.nix
              ./nixos/modules/network/netbird-client.nix
            ];
          };
          # ds9 — Linode VPS: public Caddy reverse proxy, ntfy, linkding, uptime-kuma
          ds9 = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs;
            modules = [
              disko.nixosModules.disko
              comin.nixosModules.comin
              home-manager.nixosModules.home-manager
              sops-nix.nixosModules.sops
              ./nixos/modules/disks/disko-linode.nix
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/hosts/vms/ds9.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/system/comin-notify.nix
              ./nixos/modules/system/unit-failure-notify.nix
              ./nixos/modules/network/resolved-dns.nix
              ./nixos/modules/network/netbird-client.nix
              ./nixos/modules/user/patrick-server.nix
              ./nixos/modules/virtualisation/podman.nix
              ./nixos/modules/monitoring/alloy.nix
              ./nixos/modules/monitoring/node-exporter.nix
              ./nixos/modules/monitoring/nix-state-exporter.nix
              ./nixos/modules/homelab/relay-caddy.nix
              ./nixos/modules/homelab/ntfy.nix
              ./nixos/modules/homelab/linkding.nix
              ./nixos/modules/homelab/uptime-kuma.nix
              ./nixos/modules/homelab/netbird-server.nix
              ./nixos/modules/web/stuckinvim-blog.nix
            ];
          };
          # stargazer — ThinkPad P1 Gen 3 (NVIDIA T1000), disko+facter, TPM2 LUKS
          stargazer = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs // {
              diskDevice = "/dev/nvme0n1";
            };
            modules = [
              disko.nixosModules.disko
              nixos-facter-modules.nixosModules.facter
              bootvine.nixosModules.default
              comin.nixosModules.comin
              home-manager.nixosModules.home-manager
              nix-flatpak.nixosModules.nix-flatpak
              sops-nix.nixosModules.sops
              nixos-hardware.nixosModules.lenovo-thinkpad-p1-gen3
              ./nixos/modules/disks/disko-stargazer.nix
              ./nixos/modules/system/tpm2-luks-enroll.nix
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/hosts/workstations/stargazer.nix
              ./nixos/modules/desktop/greetd.nix
              ./nixos/modules/desktop/hyprland.nix
              ./nixos/modules/desktop/stylix.nix
              ./nixos/modules/i18n/japanese-input.nix
              ./nixos/modules/hardware/nvidia-t1000.nix
              ./nixos/modules/hardware/displaylink.nix
              ./nixos/modules/gaming/mcpelauncher.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/system/comin-notify.nix
              ./nixos/modules/network/wifi.nix
              ./nixos/modules/network/resolved-dns.nix
              ./nixos/modules/network/netbird-client.nix
              ./nixos/modules/user/patrick.nix
              ./nixos/modules/desktop/zennotes.nix
              ./nixos/modules/homelab/syncthing-client-preset.nix
              ./nixos/modules/monitoring/alloy.nix
              ./nixos/modules/monitoring/node-exporter.nix
              ./nixos/modules/monitoring/nix-state-exporter.nix
              ./nixos/modules/monitoring/syncthing-exporter.nix
              (
                { lib, ... }:
                lib.mkIf (builtins.pathExists ./nixos/hosts/stargazer/facter.json) {
                  facter.reportPath = ./nixos/hosts/stargazer/facter.json;
                }
              )
            ];
          };
          # phoenix — Dell Latitude 5500 (i5-8265U, Intel iGPU, 32GB), disko+facter, TPM2 LUKS
          phoenix = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = inputs // {
              diskDevice = "/dev/nvme0n1";
            };
            modules = [
              disko.nixosModules.disko
              nixos-facter-modules.nixosModules.facter
              comin.nixosModules.comin
              home-manager.nixosModules.home-manager
              nix-flatpak.nixosModules.nix-flatpak
              sops-nix.nixosModules.sops
              nixos-hardware.nixosModules.common-cpu-intel
              nixos-hardware.nixosModules.common-pc-laptop
              nixos-hardware.nixosModules.common-pc-laptop-ssd
              ./nixos/modules/disks/disko-phoenix.nix
              ./nixos/modules/system/tpm2-luks-enroll.nix
              ./nixos/modules/system/ssh.nix
              ./nixos/modules/system/ca-trust.nix
              ./nixos/hosts/workstations/phoenix.nix
              ./nixos/modules/desktop/greetd.nix
              ./nixos/modules/desktop/hyprland.nix
              ./nixos/modules/desktop/stylix.nix
              ./nixos/modules/i18n/japanese-input.nix
              ./nixos/modules/gaming/mcpelauncher.nix
              ./nixos/modules/system/comin.nix
              ./nixos/modules/system/comin-notify.nix
              ./nixos/modules/network/wifi.nix
              ./nixos/modules/network/resolved-dns.nix
              ./nixos/modules/network/netbird-client.nix
              ./nixos/modules/user/patrick.nix
              ./nixos/modules/desktop/zennotes.nix
              ./nixos/modules/homelab/syncthing-client-preset.nix
              ./nixos/modules/monitoring/alloy.nix
              ./nixos/modules/monitoring/node-exporter.nix
              ./nixos/modules/monitoring/nix-state-exporter.nix
              ./nixos/modules/monitoring/syncthing-exporter.nix
              (
                { lib, ... }:
                lib.mkIf (builtins.pathExists ./nixos/hosts/phoenix/facter.json) {
                  facter.reportPath = ./nixos/hosts/phoenix/facter.json;
                }
              )
            ];
          };
        };

        # Darwin
        packages.darwinConfigurations = {
          # m2-macbook-air
          "seair" = darwin.lib.darwinSystem {
            system = "aarch64-darwin";
            specialArgs = inputs;
            modules = [
              sops-nix.darwinModules.sops
              ./darwin/modules/sops.nix
              ./darwin/hosts/seair.nix
              ./darwin/modules/node-exporter.nix
              ./darwin/modules/stylix.nix
              {
                networking.hostName = "seair";
              }
            ];
          };
          # m4-macbook-air
          "defiant" = darwin.lib.darwinSystem {
            system = "aarch64-darwin";
            specialArgs = inputs;
            modules = [
              sops-nix.darwinModules.sops
              ./darwin/modules/sops.nix
              ./darwin/hosts/defiant.nix
              ./darwin/modules/node-exporter.nix
              ./darwin/modules/stylix.nix
              {
                networking.hostName = "defiant";
                ids.gids.nixbld = 350;
              }
            ];
          };
        };

        # home-manager targets (non NixOS/MacOS)
        packages.homeConfigurations = {
          patrick = home-manager.lib.homeManagerConfiguration {
            inherit pkgs;
            extraSpecialArgs = inputs;
            modules = [
              ./home/home.nix
              {
                home = {
                  username = "patrick";
                  homeDirectory = "/home/patrick";
                };
                fonts.fontconfig.enable = true;
                programs.home-manager.enable = true;
                targets.genericLinux.enable = true;
              }
            ];
          };
        };
      }
    ))
    // {
      nixOnDroidConfigurations.droid = nix-on-droid.lib.nixOnDroidConfiguration {
        pkgs = import nixpkgs {
          system = "aarch64-linux";
          config.allowUnfree = true;
        };
        modules = [ ./nixos/hosts/mobile/droid.nix ];
        extraSpecialArgs = inputs;
      };
    };
}
