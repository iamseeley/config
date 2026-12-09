{ pkgs, config, ... }:
let
  # AnkiWeb login, kept out of the repo and the store
  secrets = "${config.home.homeDirectory}/.local/share/anki";

  # nixpkgs' Anki on macOS ships only bin/anki; this small bundle makes it a
  # normal app (Spotlight, Dock) once copyApps puts it in Home Manager Apps
  ankiApp = pkgs.runCommand "anki-app" { } ''
    app="$out/Applications/Anki.app/Contents"
    mkdir -p "$app/MacOS"
    cat > "$app/Info.plist" <<EOF
    <?xml version="1.0" encoding="UTF-8"?>
    <plist version="1.0"><dict>
      <key>CFBundleName</key><string>Anki</string>
      <key>CFBundleExecutable</key><string>Anki</string>
      <key>CFBundleIdentifier</key><string>org.nixos.anki-launcher</string>
      <key>CFBundlePackageType</key><string>APPL</string>
      <key>NSHighResolutionCapable</key><true/>
    </dict></plist>
    EOF
    printf '#!/bin/sh\nexec %s/bin/anki "$@"\n' "${config.home.profileDirectory}" > "$app/MacOS/Anki"
    chmod +x "$app/MacOS/Anki"
  '';
in
{
  home.packages = [ ankiApp ];

  programs.anki = {
    enable = true;
    addons = [ pkgs.ankiAddons.anki-connect ];
    profiles."User 1" = {
      default = true;
      sync = {
        usernameFile = "${secrets}/username";
        keyFile = "${secrets}/sync-key";
        autoSync = true;
      };
    };
  };
}
