{ concord, pkgs, ... }:

{
  home.packages = [ concord.packages.${pkgs.stdenv.hostPlatform.system}.default ];
}
