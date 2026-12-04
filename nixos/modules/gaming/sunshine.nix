{ config, pkgs, ... }:

{
  imports = [ ./gaming-mode.nix ];

  services.sunshine = {
    enable = true;
    capSysAdmin = true;
    openFirewall = true;
    autoStart = true;
    package = pkgs.sunshine.override {
      cudaSupport = true;
      cudaPackages = pkgs.cudaPackages;
    };
    settings = {
      port = 47989;
      capture = "wlr";
      output_name = "HEADLESS-STREAM";
      encoder = "nvenc";

      hevc_mode = 0;
      av1_mode = 0;

      nvenc_preset = 1;
      nvenc_twopass = "disabled";
      nvenc_spatial_aq = "disabled";
      nvenc_realtime_hags = true;
      nvenc_latency_over_power = true;

      lan_encryption_mode = 0;
      fec_percentage = 20;
      min_log_level = "info";

      # xpadneo grabs the virtual pad and leaves it stuck rumbling.
      gamepad = "x360";
    };

    applications.apps = [
      {
        name = "Desktop";
        "prep-cmd" = [
          {
            do = "mon-remote";
            undo = "mon-local";
          }
          {
            do = "${config.gaming-mode.package}/bin/gaming-mode on stream";
            undo = "${config.gaming-mode.package}/bin/gaming-mode off stream";
          }
        ];
      }
    ];
  };
}
