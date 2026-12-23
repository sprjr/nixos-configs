{
  bootvine,
  ...
}:
{
  imports = [ bootvine.nixosModules.default ];
  boot.consoleLogLevel = 3;
  services.bootvine.enable = true;
}
