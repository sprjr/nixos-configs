let
  dataDir = "/var/lib/home-assistant";
in
{
  systemd.tmpfiles.rules = [
    "d ${dataDir} 0755 root root -"
    "d ${dataDir}/esphome 0755 root root -"
  ];

  virtualisation.oci-containers = {
    backend = "docker";
    containers.home-assistant = {
      image = "ghcr.io/home-assistant/home-assistant@sha256:03c0f60f78b6957be16883a996aca11ba3b8bb9cdde4110e6f926a85cdcb2c6d";
      privileged = true;
      extraOptions = [ "--network=host" ];
      volumes = [
        "${dataDir}/config:/config"
        "${dataDir}/esphome/config:/esphome/config"
        "/etc/localtime:/etc/localtime:ro"
        "/run/dbus:/run/dbus:ro"
      ];
    };
  };
}
