{ config, lib, pkgs, voxtype, ... }:

{
  imports = [ voxtype.homeManagerModules.default ];

  programs.voxtype = {
    enable = true;
    package = voxtype.packages.${pkgs.stdenv.hostPlatform.system}.vulkan;
    model.name = "base.en";
    service.enable = true;
    settings = {
      hotkey.enabled = false;
      whisper = {
        language = "en";
        on_demand_loading = true;
      };
      output = {
        mode = "type";
        fallback_to_clipboard = true;
      };
    };
  };

  wayland.windowManager.hyprland.settings.bind = [
    { _args = [ "SHIFT + Page_Down" (lib.generators.mkLuaInline ''hl.dsp.exec_cmd("${lib.getExe config.programs.voxtype.package} record toggle")'') ]; }
  ];
}
