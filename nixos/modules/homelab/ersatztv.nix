{ pkgs, ... }:

let
  # Trigger the Media automount before ErsatzTV scans the library.
  requireMedia = pkgs.writeShellScript "require-unraid-media" ''
    for _ in $(seq 1 24); do
      ls /mnt/unraid/Media >/dev/null 2>&1 || true
      if grep -qs " /mnt/unraid/Media nfs" /proc/mounts; then
        exit 0
      fi
      sleep 5
    done
    echo "/mnt/unraid/Media is not an nfs mount after 120s" >&2
    exit 1
  '';
in
{
  services.ersatztv = {
    enable = true;
    openFirewall = true;
  };

  systemd.services.ersatztv = {
    serviceConfig.ExecStartPre = requireMedia;
  };
}
