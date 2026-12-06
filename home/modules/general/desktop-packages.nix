{
  config,
  pkgs,
  lib,
  ...
}:

{
  # GUI/desktop-only packages. Never import this from a headless server profile.
  home.packages =
    with pkgs;
    [
      alacritty
      cool-retro-term
      localsend
      xclip
    ]
    ++ lib.optionals stdenv.hostPlatform.isLinux [
      firefox
      ghostty
      google-chrome
      kitty
      (legcord.overrideAttrs (old: {
        # venmic-x64.node segfaults in its ELF initializer; dlopen failure makes Legcord fall back instead
        postInstall = ''
          rm -f "$out/share/lib/legcord/resources/app.asar.unpacked/dist/venmic-"*.node
        '';
      }))
      moonlight-qt
      mullvad-vpn
      mumble
      nextcloud-client
      obsidian
      prismlauncher
      remmina
      scrcpy
      signal-desktop
      solaar
      swayosd
      thunderbird
      ulauncher
      vlc
      waybar
      wireshark
      xpipe

      # Testing network tools
      iw
      kismet
      linssid
      wavemon
    ]
    ++ lib.optionals stdenv.hostPlatform.isDarwin [
      mas
      m-cli
      pinentry_mac
    ];
}
