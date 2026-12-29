{ config, inputs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/server.nix
    ../../modules/services/forgejo-runner.nix
    ../../modules/services/backup-server.nix
    ../../modules/services/backup.nix
    ../../modules/services/syncthing.nix
    ../../modules/nixos/ntfy-alive.nix
  ];

  networking.hostName = "thinky";

  # until the storage box takes over; see modules/services/backup-server.nix
  services.backup-server.clients = [ "apps" ];

  # thinky's own data goes straight to B2 (it can't back up to itself), an
  # hour after apps' backup and before the morning copy of apps' repository
  services.backup = {
    server = null;
    repositoryFile = config.age.secrets.restic-thinky-repository.path;
    environmentFile = config.age.secrets.b2.path;
    startAt = "05:00";
    # this repository isn't append-only, so it prunes itself
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 5"
      "--keep-monthly 12"
    ];
    paths = [
      # finances.git, pushed from the Mac
      "/home/tseeley/git"
      # what's left of apps' old Docker volumes; the only copy
      "/var/lib/archive"
    ];
  };
  age.secrets.restic-thinky-repository.file = "${inputs.secrets}/restic-thinky-repository.age";

  # the NixOS release this machine was installed with; never bump it
  system.stateVersion = "25.05";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  networking.networkmanager.enable = true;
  # wired server; with wifi up too it held a second LAN address the router's DNS pointed at
  networking.networkmanager.unmanaged = [ "wlp2s0" ];
}
