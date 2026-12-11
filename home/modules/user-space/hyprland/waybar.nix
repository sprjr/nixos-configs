{
  config,
  pkgs,
  lib,
  osConfig ? { },
  ...
}:

with lib;

let
  cfg = config.patrick.home.hyprland;
  c = config.lib.stylix.colors.withHashtag;

  # Same condition that installs comin-state (widgets/comin-state.nix).
  cominBar = cfg.shell == "native" && (osConfig.services.comin.enable or false);

  # User-space Bluetooth power toggle (no rfkill/root needed); blueman-manager handles pairing.
  btToggle = pkgs.writeShellApplication {
    name = "bt-toggle";
    runtimeInputs = with pkgs; [
      bluez
      gnugrep
    ];
    text = ''
      if bluetoothctl show | grep -q "Powered: yes"; then
        bluetoothctl power off
      else
        bluetoothctl power on
      fi
    '';
  };

  clipboardBrowse = pkgs.writeShellApplication {
    name = "waybar-clipboard";
    runtimeInputs = with pkgs; [
      cliphist
      fuzzel
      wl-clipboard
    ];
    text = ''
      cliphist list | fuzzel --dmenu --prompt "Clipboard  " | cliphist decode | wl-copy
    '';
  };

  ha = cfg.homeAssistant;

  # Home Assistant control cluster + timer, placed left to mirror the Darwin sketchybar layout.
  haModules = optionals ha.enable [
    "custom/ha-fan"
    "custom/ha-lamp"
    "custom/hermes-voice"
  ];

  modulesLeft =
    haModules
    ++ [
      "custom/timer"
      "custom/weather"
    ]
    ++ optional cfg.ollamaUsage.enable "custom/ollama"
    ++ [
      "custom/public-ip"
    ];

  # Modules that appear/disappear or change item count sit at the outer (left) edge so
  # toggling them never shifts the fixed-width modules to their right.
  modulesRight = [
    "privacy"
    "systemd-failed-units"
    "custom/kdeconnect"
    "custom/budslink"
    "network"
    "custom/vpn"
    "pulseaudio"
    "bluetooth"
    #"cpu"
    #"memory"
    #"disk"
    #"temperature"
  ]
  ++ [
    "custom/hwmon"
    "power-profiles-daemon"
  ]
  ++ optional cfg.battery "battery"
  ++ [
    "hyprland/language"
    "custom/caffeine"
    "custom/keybinds"
    "custom/app-launcher"
    "custom/dict"
    "custom/jp-dict"
    "custom/clipboard"
    "custom/color-picker"
    "custom/screenshot"
  ]
  ++ optional (cfg.notifications.daemon == "swaync") "custom/notification"
  ++ [
    "custom/status"
    "custom/control-center"
  ]
  ++ cfg.waybarExtra;
in
{
  config = mkIf (cfg.enable && cfg.shell == "native") {
    home.packages = [
      pkgs.blueman
      pkgs.cliphist
      pkgs.hyprpicker
      btToggle
      clipboardBrowse
    ];

    programs.waybar = {
      enable = true;
      systemd = {
        enable = true;
        targets = [ "hyprland-session.target" ];
      };
      style = ''
        * {
          min-height: 0;
          /* Tabular digits so changing numbers don't change label width. */
          font-feature-settings: "tnum";
        }
        /* Reserve each variable-content module's widest state (tune to font size). */
        #custom-weather { min-width: 56px; }
        #custom-hwmon { min-width: 88px; }
        .modules-left { margin-left: 8px; }
        .modules-left > widget > * { margin: 0; }
        #cpu,
        #memory,
        #temperature,
        #network,
        #pulseaudio,
        #bluetooth,
        #battery,
        #clock,
        #mpris,
        #disk,
        #privacy,
        #custom-caffeine,
        #power-profiles-daemon,
        #systemd-failed-units,
        #language,
        #custom-weather,
        #custom-public-ip,
        #custom-hwmon,
        #custom-ollama,
        #custom-budslink,
        #custom-kdeconnect,
        #custom-vpn,
        #custom-ha-fan,
        #custom-ha-lamp,
        #custom-timer,
        #custom-notification,
        #custom-app-launcher,
        #custom-dict,
        #custom-jp-dict,
        #custom-color-picker,
        #custom-clipboard,
        #custom-screenshot,
        #custom-control-center,
        #custom-keybinds {
          padding: 0 8px;
        }
        #cpu { color: ${c.base08}; }
        #memory { color: ${c.base0A}; }
        #temperature { color: ${c.base09}; }
        #network { color: ${c.base0D}; }
        #network.disconnected { color: ${c.base04}; }
        #pulseaudio { color: ${c.base0C}; }
        #bluetooth { color: ${c.base0D}; }
        #bluetooth.disabled,
        #bluetooth.off { color: ${c.base04}; }
        #battery { color: ${c.base0B}; }
        #custom-hwmon { color: ${c.base0E}; }
        #custom-hwmon.warning { color: ${c.base0A}; }
        #custom-hwmon.critical { color: ${c.base08}; }
        #custom-ollama { color: ${c.base0C}; }
        #custom-ollama.tight { color: ${c.base0A}; }
        #custom-ollama.over,
        #custom-ollama.exhausted { color: ${c.base08}; }
        #custom-ollama.stale,
        #custom-ollama.unavailable { color: ${c.base04}; }
        #custom-weather { color: ${c.base0D}; }
        #custom-budslink { color: ${c.base0E}; }
        #custom-kdeconnect { color: ${c.base0C}; }
        #custom-kdeconnect.charging { color: ${c.base0B}; }
        #custom-kdeconnect.warning { color: ${c.base0A}; }
        #custom-kdeconnect.critical { color: ${c.base08}; }
        #custom-kdeconnect.offline,
        #custom-kdeconnect.unknown { color: ${c.base04}; }
        #custom-vpn.active { color: ${c.base0B}; }
        #custom-vpn.off { color: ${c.base04}; }
        #mpris { color: ${c.base0E}; }
        #disk { color: ${c.base0F}; }
        #privacy { color: ${c.base08}; }
        #custom-caffeine.activated { color: ${c.base0A}; }
        #custom-caffeine.deactivated { color: ${c.base04}; }
        #power-profiles-daemon { color: ${c.base0B}; }
        #systemd-failed-units { color: ${c.base08}; }
        #language { color: ${c.base07}; }
        #custom-app-launcher { color: ${c.base07}; }
        #custom-dict { color: ${c.base05}; }
        #custom-jp-dict { color: ${c.base06}; }
        #custom-clipboard { color: ${c.base05}; }
        #custom-color-picker { color: ${c.base0F}; }
        #custom-screenshot { color: ${c.base05}; }
        #custom-notification { color: ${c.base05}; }
        #custom-control-center { color: ${c.base0D}; }
        @keyframes comin-pulse {
          from { opacity: 1; }
          to { opacity: 0.4; }
        }
        #custom-control-center.pending,
        #custom-control-center.in-progress.eval { color: ${c.base0A}; }
        #custom-control-center.failed { color: ${c.base08}; }
        #custom-control-center.in-progress {
          animation: comin-pulse 1s ease-in-out infinite alternate;
        }
        #custom-keybinds { color: ${c.base0D}; }
        #custom-status { color: ${c.base04}; min-width: 20px; }
        #custom-status.warn { color: ${c.base0A}; }
        #custom-status.bad { color: ${c.base08}; }
        #clock { color: ${c.base05}; font-weight: bold; }
        #clock.tokyo { color: ${c.base04}; font-size: 11px; }
        #custom-ha-fan.on,
        #custom-ha-lamp.on { color: ${c.base0B}; }
        #custom-ha-fan.off,
        #custom-ha-lamp.off { color: ${c.base04}; }
        #custom-ha-fan.unavailable,
        #custom-ha-lamp.unavailable { color: ${c.base03}; }
        #custom-timer.running { color: ${c.base0A}; }
        #custom-timer.idle { color: ${c.base05}; }
        #temperature.critical,
        #battery.critical { color: ${c.base08}; }
        #battery.warning { color: ${c.base0A}; }
      '';
      settings.mainBar = {
        layer = "top";
        position = "top";
        height = 32;
        spacing = 6;

        modules-left = modulesLeft;
        modules-center = [
          "mpris"
          "clock"
          "clock#tokyo"
        ];
        modules-right = modulesRight;

        clock = {
          format = "{:%a %d %b  %H:%M}";
          tooltip-format = "<tt><small>{calendar}</small></tt>";
        };

        "clock#tokyo" = {
          format = "TYO {:%H:%M}";
          timezone = "Asia/Tokyo";
          tooltip-format = "Tokyo: {:%A %d %B %H:%M}";
        };

        cpu = {
          format = "󰻠 {usage}%";
          interval = 2;
        };

        memory = {
          format = "󰍛 {used:0.1f}G/{total:0.1f}G";
          interval = 5;
        };

        temperature = {
          critical-threshold = 80;
          format = "{temperatureC}°C ";
          format-icons = [
            ""
            ""
            ""
            ""
            ""
          ];
        };

        network = {
          format-wifi = "󰤨 {signalStrength}%";
          format-ethernet = "󰈀";
          format-disconnected = "󰤭";
          tooltip-format-wifi = "{essid} ({signalStrength}%)";
          tooltip-format-ethernet = "{ifname}: {ipaddr}/{cidr}";
          tooltip-format-disconnected = "Disconnected";
          on-click = "control-center-toggle";
        };

        pulseaudio = {
          format = "{icon} {volume}%";
          # Keep the volume digits when muted so the module width doesn't collapse.
          format-muted = "󰝟 {volume}%";
          format-icons.default = [
            "󰕿"
            "󰖀"
            "󰕾"
          ];
          on-click = "control-center-toggle";
          on-click-right = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
        };

        bluetooth = {
          format = "󰂯";
          format-connected = "󰂱 {num_connections}";
          format-disabled = "󰂲";
          format-off = "󰂲";
          tooltip-format = "{controller_alias}\n{status}";
          tooltip-format-connected = "{controller_alias}\n{device_enumerate}";
          on-click = "control-center-toggle";
          on-click-right = "bt-toggle";
          on-click-middle = "blueman-manager";
        };

        "custom/budslink" = {
          exec = "waybar-budslink";
          return-type = "json";
          interval = 30;
        };

        "custom/kdeconnect" = {
          exec = "kdeconnect-status --waybar";
          return-type = "json";
          interval = 30;
          on-click = "phone-panel-toggle";
        };

        "custom/vpn" = {
          exec = "waybar-vpn";
          return-type = "json";
          interval = 5;
        };

        battery = {
          states = {
            warning = 30;
            critical = 15;
          };
          format = "{icon} {capacity}%";
          format-charging = "󰂄 {capacity}%";
          format-icons = [
            "󰁺"
            "󰁻"
            "󰁼"
            "󰁽"
            "󰁾"
            "󰁿"
            "󰂀"
            "󰂁"
            "󰂂"
            "󰁹"
          ];
          on-click = "control-center-toggle";
        };

        mpris = {
          format = "{player_icon} {dynamic}";
          format-paused = "{status_icon} <i>{dynamic}</i>";
          player-icons = {
            default = "▶";
            spotify = "";
          };
          status-icons = {
            paused = "⏸";
          };
          dynamic-len = 35;
          # Hard cap on the whole rendered label (icon + markup included).
          max-length = 40;
        };

        privacy = {
          icon-size = 14;
          icon-spacing = 4;
        };

        "custom/caffeine" = {
          exec = "caffeine status";
          return-type = "json";
          interval = 5;
          signal = 8;
          tooltip-format = "Caffeine {alt} (Super I)";
          on-click = "caffeine toggle";
        };

        "power-profiles-daemon" = {
          format = "{icon}";
          format-icons = {
            default = "󰗑";
            performance = "󱐋";
            balanced = "󰗑";
            power-saver = "󰌪";
          };
          tooltip-format = "Power profile: {profile}";
          on-click = "control-center-toggle";
        };

        disk = {
          format = "󰋊 {percentage_used}%";
          path = "/";
          interval = 30;
        };

        "systemd-failed-units" = {
          format = "✗ {nr_failed}";
          format-ok = "";
          hide-on-ok = true;
        };

        "hyprland/language" = {
          format = "󰌌 {short}";
        };

        "custom/weather" = {
          exec = "waybar-weather";
          return-type = "json";
          interval = 900;
          on-click = "waybar-weather-toggle";
        };

        "custom/public-ip" = {
          exec = "waybar-public-ip";
          return-type = "json";
          interval = 300;
          format = "󰩠 {}";
        };

        # Continuous exec: hwstat --bar emits a line every 2s.
        "custom/hwmon" = {
          exec = "hwstat --bar";
          return-type = "json";
          on-click = "hw-monitor-toggle";
        };

        # Reads the cache written by the ollama-usage-poll timer; no API call here.
        "custom/ollama" = {
          exec = "ollama-usage --waybar";
          return-type = "json";
          interval = 30;
          on-click = "control-center-toggle";
        };

        "custom/ha-fan" = {
          exec = "waybar-ha-fan";
          return-type = "json";
          interval = 30;
          on-click = "ha-toggle switch.s40lite_0_2";
        };

        "custom/ha-lamp" = {
          exec = "waybar-ha-lamp";
          return-type = "json";
          interval = 30;
          on-click = "ha-toggle switch.s40lite_0";
        };

        "custom/hermes-voice" = {
          exec = "waybar-hermes-voice";
          return-type = "json";
          interval = 10;
          on-click = "hermes-voice-toggle";
        };

        "custom/timer" = {
          exec = "waybar-timer";
          return-type = "json";
          interval = 1;
          on-click = "timer-start";
        };

        "custom/notification" = {
          tooltip-format = "Notifications (Super N)";
          format = "{icon}";
          format-icons = {
            notification = "󱅫";
            none = "󰂜";
            dnd-notification = "󱏨";
            dnd-none = "󰪑";
            inhibited-notification = "󱅫";
            inhibited-none = "󰂜";
            dnd-inhibited-notification = "󱏨";
            dnd-inhibited-none = "󰪑";
          };
          return-type = "json";
          exec = "swaync-client -swb";
          on-click = "swaync-client -t -sw";
          on-click-right = "swaync-client -d -sw";
          escape = true;
        };

        "custom/dict" = {
          format = "";
          tooltip-format = "Dictionary (Super D)";
          on-click = "ghostty --class=kotoba -e kotoba en --selection";
        };

        "custom/jp-dict" = {
          format = "󰗊";
          tooltip-format = "Japanese dictionary (Super Shift D)";
          on-click = "ghostty --class=kotoba -e kotoba jp --selection";
        };

        "custom/color-picker" = {
          format = "󰈊";
          tooltip-format = "Color picker (Super P)";
          on-click = "hyprpicker -a";
        };

        "custom/clipboard" = {
          format = "󰅍";
          tooltip-format = "Clipboard (Super C)";
          on-click = "waybar-clipboard";
        };

        "custom/screenshot" = {
          format = "󰹑";
          tooltip-format = "Screenshot (Super Shift S)";
          on-click = "grimblast copy area";
          on-click-right = "grimblast copy screen";
        };

        "custom/app-launcher" = {
          format = "󱓞";
          tooltip-format = "App launcher (Super Space)";
          on-click = "hyprctl dispatch 'hl.dsp.exec_cmd(\"fuzzel\")'";
        };

        "custom/status" = {
          exec = "status-center --waybar";
          return-type = "json";
          interval = 60;
          tooltip = true;
          on-click = "control-center-toggle";
        };

        "custom/control-center" = {
          format = "󰒓";
          tooltip-format = "Control center (Super A)";
          on-click = "control-center-toggle";
        }
        # Button colour follows the local comin state.
        // optionalAttrs cominBar {
          exec = "comin-state --waybar";
          return-type = "json";
          interval = 5;
          tooltip = true;
        };

        "custom/keybinds" = {
          format = "󰌌";
          tooltip-format = "Keybinds (Super /)";
          on-click = "keybinds-toggle";
        };
      };
    };
  };
}
