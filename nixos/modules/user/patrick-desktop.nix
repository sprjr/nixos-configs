{
  config,
  pkgs,
  lib,
  home-manager,
  ags,
  caelestia-shell,
  voxtype,
  concord,
  sops-nix,
  spicetify-nix,
  hokum,
  kotoba,
  dark-wallpaper-laptop,
  dark-wallpaper-2,
  dark-wallpaper-3,
  dark-wallpaper-4,
  dark-wallpaper-5,
  dark-wallpaper-6,
  dark-wallpaper-7,
  dark-wallpaper-8,
  ...
}:

{
  users.users.patrick = {
    isNormalUser = true;
    description = "Patrick";
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIYxyYpBB8K35/1+c22hBDV6mQFkqvxJeBC/SWs8Yyh+ patrick@macnnix"
    ];
    extraGroups = [
      "networkmanager"
      "wheel"
      "audio"
      "dialout"
      "gamemode"
    ];
    packages = with pkgs; [
      kdePackages.kate
      (wineWow64Packages.full.override {
        wineRelease = "staging";
        mingwSupport = true;
      })
      winetricks
    ];
    shell = pkgs.zsh;
  };

  programs.zsh.enable = true;

  # Home-Manager
  home-manager = {
    extraSpecialArgs = {
      inherit
        dark-wallpaper-laptop
        ags
        spicetify-nix
        voxtype
        concord
        hokum
        kotoba
        ;
      hyprlandWallpapers = [
        dark-wallpaper-laptop
        dark-wallpaper-2
        dark-wallpaper-3
        dark-wallpaper-4
        dark-wallpaper-5
        dark-wallpaper-6
        dark-wallpaper-7
        dark-wallpaper-8
      ];
      configRoot = "/home/patrick/.nixos/nixos-configs";
    };
    useGlobalPkgs = true;
    users.patrick =
      { config, pkgs, ... }:
      let
        t3codeBase = pkgs.t3code.override { enableOpencode = true; };
        t3codeEnvFile = config.sops.templates."t3code-ollama-env".path;
        t3codeWrapper = name: pkgs.writeShellScript "t3code-${name}-ollama-cloud" ''
          set -a
          [ -r ${t3codeEnvFile} ] && . ${t3codeEnvFile}
          set +a
          exec ${t3codeBase}/bin/${name} "$@"
        '';
        t3codeCloud = pkgs.runCommandLocal "t3code-ollama-cloud" { } ''
          mkdir -p $out
          cp -rs ${t3codeBase}/. $out/
          chmod -R u+w $out
          rm -f $out/bin/t3code-desktop $out/bin/t3
          ln -s ${t3codeWrapper "t3code-desktop"} $out/bin/t3code-desktop
          ln -s ${t3codeWrapper "t3"} $out/bin/t3
        '';
      in
      {
        imports = [
          sops-nix.homeManagerModules.sops
          ags.homeManagerModules.default
          caelestia-shell.homeManagerModules.default
          ../../../home/desktop-home.nix
        ];

        sops.secrets."hermes-agent/cloud-api-key" = { };
        sops.templates."t3code-ollama-env" = {
          content = ''
            OLLAMA_API_KEY=${config.sops.placeholder."hermes-agent/cloud-api-key"}
          '';
        };

        patrick.home.opencode.envFile = config.sops.templates."t3code-ollama-env".path;

        programs.t3code = {
          package = t3codeCloud;
          userSettings.providerInstances.opencode = {
            driver = "opencode";
            enabled = true;
          };
        };
      };
  };
}
