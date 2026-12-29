{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  home = "/home/tseeley";
  wiki = "${home}/wiki";
  git = lib.getExe pkgs.git;
in
{
  # thinky is the always-on device that the Mac and the phone sync the wiki
  # through. Devices reach it through Syncthing's discovery and relays, so
  # nothing here is open to the internet; the port below is for direct
  # connections on the home network.
  services.syncthing = {
    enable = true;
    # 2.2.0 fixes CVE-2026-147690 (a folder-isolation leak); nixos-26.05 still
    # ships 2.1.7, so take it from unstable until the fix is backported
    package = (import inputs.nixpkgs-syncthing { inherit (pkgs.stdenv.hostPlatform) system; }).syncthing;
    user = "tseeley";
    group = "users";
    dataDir = home;
    configDir = "${home}/.config/syncthing";
    # the web interface only on thinky itself: ssh -L 8384:localhost:8384 thinky
    guiAddress = "127.0.0.1:8384";
    openDefaultPorts = true;
    # devices and folders come from here, never from clicks in the web interface
    overrideDevices = true;
    overrideFolders = true;
    settings = {
      # the usage report is opt-in anyway; say no so it never asks
      options = {
        urAccepted = -1;
        # don't ask the router (UPnP/NAT-PMP) to forward 22000 from the
        # internet; thinky stays home-only, and devices away from home come in
        # through relays or QUIC hole punching instead
        natEnabled = false;
      };
      devices = {
        mac.id = "RIY6R3F-6FTRPOX-5VHP42M-7CIAKQB-7HNPDMF-KW7RGJZ-XNAS6QX-ZBW4NA5";
        # GrapheneOS, Syncthing-Fork; always on Mullvad, so usually via a relay
        pixel.id = "DAIVJHQ-WNF4CXI-BC6RKCM-VGVZTBD-RMI5LYD-SXO5L6M-BCDQIVM-WKW5YQW";
      };
      # send & receive is Syncthing's default folder type
      folders.wiki = {
        path = wiki;
        devices = [
          "mac"
          "pixel"
        ];
      };
    };
  };

  # git keeps the wiki's history here, so Syncthing must not sync .git
  systemd.tmpfiles.rules = [
    "d ${wiki} 0700 tseeley users -"
    # f+ rewrites it on every activation, so this list stays the source of
    # truth; .obsidian and .trash are the phone's Obsidian app's own folders
    "f+ ${wiki}/.stignore 0600 tseeley users - .git\\n.obsidian\\n.trash\\n"
  ];

  # The wiki's history: commit whatever has synced, every hour. Syncthing has
  # no history of its own, so this is how a bad edit or deletion gets undone.
  systemd.services.wiki-commit = {
    description = "Commit the wiki's changes";
    serviceConfig = {
      Type = "oneshot";
      User = "tseeley";
      WorkingDirectory = wiki;
    };
    script = ''
      [ -d .git ] || exit 0
      ${git} add -A
      ${git} diff --cached --quiet || ${git} commit -q -m "wiki: $(date '+%Y-%m-%d %H:%M')"
    '';
  };
  systemd.timers.wiki-commit = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "hourly";
      Persistent = true;
    };
  };

  # the wiki and Syncthing's own key, so the device ID survives a reinstall
  services.backup.paths = [
    wiki
    config.services.syncthing.configDir
  ];
}
