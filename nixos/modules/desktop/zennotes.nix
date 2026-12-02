{ zennotes, pkgs, lib, ... }:

{
  home-manager.users.patrick.home.packages = lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
    zennotes.packages.${pkgs.stdenv.hostPlatform.system}.zennotes-desktop
  ];
}
