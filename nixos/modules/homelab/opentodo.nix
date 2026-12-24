{ ... }:

{
  systemd.tmpfiles.rules = [
    "d /var/lib/opentodo/data 0750 65532 65532 -"
  ];

  virtualisation.oci-containers = {
    backend = "docker";
    containers.opentodo = {
      image = "ghcr.io/opentodoapp/opentodo:1.28.0";
      ports = [ "7610:8080" ];
      volumes = [ "/var/lib/opentodo/data:/data" ];
      environment = {
        OPENTODO_BASE_URL = "https://todo.rawliyosh.com";
        OPENTODO_TRUSTED_PROXIES = "private, 100.64.0.0/10";
        OPENTODO_SETUP_CODE = "required";
        OPENTODO_ALLOW_SIGNUP = "false";
        OPENTODO_MCP = "true";
      };
    };
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 7610 ];
  networking.firewall.interfaces.netbird0.allowedTCPPorts = [ 7610 ];
}
