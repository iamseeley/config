{ ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/server.nix
    ../../modules/services/forgejo-runner.nix
  ];

  networking.hostName = "thinky";

  # the NixOS release this machine was installed with; never bump it
  system.stateVersion = "25.05";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  networking.networkmanager.enable = true;
  # wired server; with wifi up too it held a second LAN address the router's DNS pointed at
  networking.networkmanager.unmanaged = [ "wlp2s0" ];
}
