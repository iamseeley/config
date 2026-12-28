{ ... }:
{
  imports = [
    ./hardware-configuration.nix
    ./disk-config.nix
    ../../modules/nixos/server.nix
    ../../modules/nixos/hetzner.nix
    ../../modules/services/umami.nix
    ../../modules/services/miniflux.nix
    ../../modules/services/shaarli.nix
    ../../modules/services/static-sites.nix
    ../../modules/services/family-site.nix
    ../../modules/services/forgejo.nix
  ];

  networking.hostName = "apps";

  # each site's repo builds and uploads itself; see modules/services/static-sites.nix
  services.static-sites.sites = {
    # Bunny CDN fetches from here and serves tseeley.com
    tseeley = {
      domain = "origin.tseeley.com";
      deploy = "pages";
    };
  };

  # the NixOS release this machine was installed with; never bump it
  system.stateVersion = "24.11";
}
