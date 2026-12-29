{
  config,
  inputs,
  pkgs,
  ...
}:
let
  wiki = "${config.home.homeDirectory}/wiki";
in
{
  # The wiki syncs with thinky, the always-on device, and through it with the
  # phone. thinky keeps the wiki's git history; this copy is just the files.
  services.syncthing = {
    enable = true;
    # 2.2.0 for CVE-2026-147690; see the nixpkgs-syncthing input
    package =
      (import inputs.nixpkgs-syncthing { inherit (pkgs.stdenv.hostPlatform) system; }).syncthing;
    guiAddress = "127.0.0.1:8384";
    overrideDevices = true;
    overrideFolders = true;
    settings = {
      options.urAccepted = -1;
      devices.thinky = {
        id = "HBTQZ3P-Q7A23V6-3TO5FFE-ODTV77J-HUU4FON-OHPF67T-RSMOLI3-E3AUUAM";
        # straight over Tailscale when it's up, discovery and relays otherwise
        addresses = [
          "tcp://thinky:22000"
          "dynamic"
        ];
      };
      folders.wiki = {
        path = wiki;
        devices = [ "thinky" ];
      };
    };
  };

  # macOS clutter stays here; (?d) lets Syncthing delete it if it blocks a
  # folder removal
  home.file."wiki/.stignore".text = ''
    (?d).DS_Store
    .git
    .obsidian
    .trash
  '';
}
