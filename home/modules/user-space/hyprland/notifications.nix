{ config, lib, pkgs, hokum, ... }:

with lib;

# swaync notification center. The waybar custom/notification button (waybar.nix) toggles
# the panel via swaync-client. Catppuccin Mocha styling.
let
  cfg = config.patrick.home.hyprland;
  hokumPkg = hokum.packages.${pkgs.stdenv.hostPlatform.system}.default;

  hokumTheme = ''
    name "Catppuccin Mocha"

    tokens {
        width 380
        radius 14
        padding 14
        gap 6
        spacing 10
        icon-size 22
        badge-radius 7
        font "sans"
        font-size 13
        title-weight 600
        fill "#181825" "#1e1e2e"
        text "#cdd6f4"
        muted "#a6adc8"
        faint "#6c7086"
        border 1 "#313244"
        accent "#89b4fa"
        shadow "soft"
        mark "icon"
        enter "slide"
        motion 0.34 0.12
    }

    tokens "light" {
        fill "#e6e9ef" "#eff1f5"
        text "#4c4f69"
        muted "#5c5f77"
        faint "#9ca0b0"
        border 1 "#ccd0da"
        accent "#1e66f5"
    }

    rule urgency="critical" {
        tokens {
            accent "#f38ba8"
            border 1 "#f38ba8"
        }
    }
  '';

  hokumConfigFile = pkgs.writeText "hokum-config.kdl" ''
    theme "catppuccin-mocha"

    behaviour {
        position "top-right"
        stay 8
        show-at-most 5
        pause-on-hover #true
        appearance "dark"
        check-for-updates #false
    }
  '';
in
{
  config = mkIf (cfg.enable && cfg.shell == "native") (mkMerge [
    (mkIf (cfg.notifications.daemon == "swaync") {
      services.swaync = {
        enable = true;
        settings = {
          positionX = "right";
          positionY = "top";
          control-center-width = 380;
          notification-window-width = 380;
          timeout = 8;
          timeout-low = 4;
          timeout-critical = 0;
          fit-to-screen = true;
          keyboard-shortcuts = true;
          image-visibility = "when-available";
          widgets = [
            "title"
            "dnd"
            "notifications"
          ];
        };
      };

      # Scoped to hyprland-session.target.
      systemd.user.services.swaync.Install.WantedBy = mkForce [ "hyprland-session.target" ];
    })

    (mkIf (cfg.notifications.daemon == "hokum") {
      xdg.configFile."hokum/themes/catppuccin-mocha.kdl".text = hokumTheme;

      # Hokum rewrites config.kdl when DND or a per-app setting changes, so it stays a real file.
      home.activation.hokumConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        install -Dm644 ${hokumConfigFile} ${config.xdg.configHome}/hokum/config.kdl
      '';

      systemd.user.services.hokum = {
        Unit = {
          Description = "Hokum control center and notification daemon";
          PartOf = [ "hyprland-session.target" ];
          After = [ "graphical-session.target" ];
        };
        Service = {
          Type = "dbus";
          BusName = "org.freedesktop.Notifications";
          ExecStart = "${hokumPkg}/bin/hokum service";
          Restart = "on-failure";
          RestartSec = 2;
        };
        Install.WantedBy = [ "hyprland-session.target" ];
      };
    })
  ]);
}
