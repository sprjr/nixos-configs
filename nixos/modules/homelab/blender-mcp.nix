{
  config,
  pkgs,
  lib,
  ...
}:

let
  cfg = config.services.blender-mcp;

  stateDir = "/var/lib/blender-mcp";

  blenderMcp = pkgs.python3Packages.buildPythonPackage rec {
    pname = "blender-headless-mcp";
    version = "0.1.0";
    pyproject = true;

    src = pkgs.fetchFromGitHub {
      owner = "ysrg2003";
      repo = "blender-headless-mcp";
      rev = "cc5fe7675273010626ffc6ceca59f8de63c219e8";
      hash = "sha256-4wM4MaXT7YilToftV2UabeQDZkS5q58TVAHIVyOGyTA=";
    };

    build-system = [ pkgs.python3Packages.setuptools ];
    dependencies = [ pkgs.python3Packages.mcp ];
    doCheck = false;
  };

  pythonEnv = pkgs.python3.withPackages (_: [ blenderMcp ]);

  server = pkgs.writeText "blender-mcp-http.py" ''
    import argparse
    import inspect

    from blendermcp.server import make_server

    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8651)
    args = ap.parse_args()

    srv = make_server()
    kinds = [p.kind for p in inspect.signature(srv.run).parameters.values()]
    if inspect.Parameter.VAR_KEYWORD in kinds:
        srv.run(transport="streamable-http", host=args.host, port=args.port)
    else:
        srv.settings.host = args.host
        srv.settings.port = args.port
        srv.run(transport="streamable-http")
  '';

  hardening = {
    User = "blender-mcp";
    Group = "blender-mcp";
    StateDirectory = "blender-mcp";
    WorkingDirectory = stateDir;
    NoNewPrivileges = true;
    ProtectSystem = "strict";
    ProtectHome = true;
    PrivateTmp = true;
    Nice = 10;
    IOSchedulingClass = "idle";
  };
in
{
  options.services.blender-mcp = {
    enable = lib.mkEnableOption "Blender headless MCP server";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8651;
      description = "MCP streamable-HTTP port.";
    };

    filePort = lib.mkOption {
      type = lib.types.port;
      default = 8652;
      description = "Read-only HTTP port serving rendered files.";
    };

    interface = lib.mkOption {
      type = lib.types.str;
      default = "podman1";
      description = "Bridge interface of hermes-net; the ports are opened only there.";
    };

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.blender;
      description = "Blender package driven by the MCP server.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.blender-mcp = {
      isSystemUser = true;
      group = "blender-mcp";
      home = stateDir;
    };
    users.groups.blender-mcp = { };

    systemd.services.blender-mcp = {
      description = "Blender headless MCP server";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];

      environment = {
        BLENDER_BIN = "${cfg.package}/bin/blender";
        HOME = stateDir;
      };

      serviceConfig = hardening // {
        ExecStartPre = [
          "${pkgs.coreutils}/bin/mkdir -p ${stateDir}/out"
          "${pkgs.coreutils}/bin/mkdir -p ${stateDir}/scenes"
        ];
        ExecStart = "${pythonEnv}/bin/python ${server} --host 0.0.0.0 --port ${toString cfg.port}";
        Restart = "on-failure";
        RestartSec = 10;
      };
    };

    systemd.services.blender-mcp-files = {
      description = "Read-only HTTP view of Blender renders";
      wantedBy = [ "multi-user.target" ];
      after = [ "blender-mcp.service" ];

      serviceConfig = hardening // {
        ExecStart = "${pkgs.python3}/bin/python -m http.server ${toString cfg.filePort} --bind 0.0.0.0 --directory ${stateDir}/out";
        Restart = "on-failure";
        RestartSec = 10;
      };
    };

    networking.firewall.interfaces.${cfg.interface}.allowedTCPPorts = [
      cfg.port
      cfg.filePort
    ];
  };
}

