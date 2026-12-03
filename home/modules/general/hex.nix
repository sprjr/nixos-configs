{ config, hex, lib, pkgs, ... }:

let
  # Start hex on demand, stop it after each dictation so the model leaves VRAM
  hexToggle = pkgs.writeShellApplication {
    name = "hex-toggle";
    runtimeInputs = [ config.programs.hex.package pkgs.systemd pkgs.util-linux ];
    text = ''
      exec 9>"''${XDG_RUNTIME_DIR:-/tmp}/hex-toggle.lock"
      flock 9

      if ! systemctl --user is-active --quiet hex; then
        systemctl --user start hex
        hex dictation start
      else
        hex dictation stop || true
        # Grace period for transcription and paste before unloading
        sleep 3
        systemctl --user stop hex
      fi
    '';
  };
in
{
  imports = [ hex.homeManagerModules.hex ];

  programs.hex = {
    enable = true;
    autostart = false;
    systemdTarget = "hyprland-session.target";
    shortcut = "option+space";
    model = "parakeet_v3";
    installModel = true;
  };

  home.packages = [ hexToggle ];

  # Exec the toggle wrapper; the portal shortcut only exists while hex is running.
  wayland.windowManager.hyprland.settings.bind = [
    { _args = [ "SHIFT + Page_Down" (lib.generators.mkLuaInline ''hl.dsp.exec_cmd("${lib.getExe hexToggle}")'') ]; }
  ];
}
