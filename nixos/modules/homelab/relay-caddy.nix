{ lib, config, pkgs, ... }:

let
  caddyPages = import ../web/404-caddy.nix { inherit lib pkgs; };

  # VPN upstreams by bare hostname (NetBird DNS, MagicDNS fallback)
  shikisha = "shikisha";
  wopr = "wopr";
  macnnix = "macnnix";
  stargazer = "stargazer";

  # 404 for probes of secret dotfiles
  dotGuard = ''
    @dotfiles path_regexp dotfiles (?i)(^|/)\.(env|aws|git|ssh|docker|npmrc|netrc)(\.|/|$)
    respond @dotfiles "404. The Earl is Grey, the Tea is Hot." 404
  '';

  authentik = ''
    reverse_proxy /outpost.goauthentik.io/* http://${shikisha}:9000
    forward_auth http://${shikisha}:9000 {
        uri /outpost.goauthentik.io/auth/caddy
        copy_headers X-Authentik-Username X-Authentik-Groups X-Authentik-Entitlements X-Authentik-Email X-Authentik-Name X-Authentik-Uid X-Authentik-Jwt X-Authentik-Meta-Jwks X-Authentik-Meta-Outpost X-Authentik-Meta-Provider X-Authentik-Meta-App X-Authentik-Meta-Version
    }
  '';

  proxy = upstream: {
    extraConfig = dotGuard + ''
      reverse_proxy ${upstream}
    '';
  };

  # Authentik forward auth as top-level directives
  proxyAuth = upstream: {
    extraConfig = dotGuard + authentik + ''
      reverse_proxy ${upstream}
    '';
  };

  # Authentik forward auth inside a route block
  proxyAuthRoute = upstream: {
    extraConfig = ''
      route {
      ${dotGuard}
      ${authentik}
      reverse_proxy ${upstream}
      }
    '';
  };

  # Authentik forward auth with rewritten forwarded host
  proxyAuthPort = host: port: {
    extraConfig = dotGuard + authentik + ''
      encode gzip
      tls acme@rawliyosh.com
      reverse_proxy /* ${host}:${toString port} {
          header_up X-Forwarded-Host {host}:${toString port}
          header_up -Origin
          header_up -Referer
      }
    '';
  };
in
{
  services.caddy = {
    enable = true;

    # Caddy 2.11+ cuts idle stream bodies at 60s; NetBird gRPC streams live on that path.
    globalConfig = lib.optionalString (
      lib.versionAtLeast config.services.caddy.package.version "2.11"
    ) ''
      servers {
        timeouts {
          read_body_idle -1s
        }
      }
    '';

    virtualHosts = {
      # apex
      "rawliyosh.com" = caddyPages.vhost { name = "rawliyosh-503"; tls = "acme@rawliyosh.com"; };

      # wopr
      "audiobooks.rawliyosh.com".extraConfig = ''
        ${dotGuard}
        encode gzip zstd
        reverse_proxy ${wopr}:23378
      '';
      "gift.rawliyosh.com" = proxy "${wopr}:15030";
      "photos.rawliyosh.com" = proxy "${wopr}:2283";
      "share.rawliyosh.com" = proxy "${wopr}:38584";
      "plex.rawliyosh.com" = proxy "${wopr}:32400";
      "plex.rawlinson.xyz" = proxy "http://${wopr}:32400";
      "radarr.rawliyosh.com" = proxyAuth "${wopr}:7878";
      "sonarr.rawliyosh.com" = proxyAuth "${wopr}:8989";
      "books.rawliyosh.com" = proxyAuthPort wopr 15000;
      "wizarr.rawliyosh.com" = proxy "${wopr}:5690";

      # shikisha
      "auth.rawliyosh.com".extraConfig = ''
        ${dotGuard}
        reverse_proxy http://${shikisha}:9000 {
            header_up X-Forwarded-Proto {scheme}
            header_up X-Forwarded-Host {host}
        }
      '';
      "chat.rawliyosh.com" = proxy "${shikisha}:443";
      "gitea.rawliyosh.com" = proxy "${shikisha}:30300";
      "git.rawliyosh.com" = proxy "http://${shikisha}:3002";
      "snippets.rawliyosh.com" = proxy "${shikisha}:25151";
      "pdf.rawliyosh.com" = proxyAuthRoute "${shikisha}:38080";
      "vikunja.rawliyosh.com" = proxy "${shikisha}:3456";
      "todo.rawliyosh.com" = proxy "${shikisha}:7610";
      "donetick.rawliyosh.com" = proxy "${shikisha}:2021";
      "loc.rawliyosh.com" = proxy "http://${shikisha}:31122";
      "paperless.rawliyosh.com" = proxy "${shikisha}:28981";
      "rss.rawliyosh.com" = proxy "${shikisha}:8989";
      "esphome.rawliyosh.com" = proxy "http://${shikisha}:6052";
      "grafana.rawliyosh.com" = proxy "${shikisha}:3000";

      # macnnix
      "mealie.rawliyosh.com" = proxyAuth "${macnnix}:9925";
      "remote.rawliyosh.com" = proxy "${macnnix}:8086";
      "search.rawliyosh.com" = proxy "${macnnix}:8080";
      "snipeit.rawliyosh.com" = proxyAuthPort macnnix 11234;
      "tools.rawliyosh.com" = proxyAuthRoute "${macnnix}:40001";
      "pdf.rawlinson.xyz" = proxyAuthRoute "${macnnix}:38080";

      # local
      "ld.rawliyosh.com" = proxy "localhost:9091";
      "status.rawliyosh.com" = proxyAuthRoute "localhost:3551";
    };
  };

  networking.firewall.allowedTCPPorts = [
    80
    443
  ];
  networking.firewall.allowedUDPPorts = [ 443 ];
}
