{ lib, pkgs, ... }:
{
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    matchBlocks = {
      "*" = {
        addKeysToAgent = "yes";
        extraOptions = lib.optionalAttrs pkgs.stdenv.isDarwin {
          UseKeychain = "yes";
          # Apple's ssh lists ecdh-sha2-nistp256 first; prefer the PQ hybrid
          KexAlgorithms = "^sntrup761x25519-sha512@openssh.com";
        };
      };
      "d2" = {
        user = "membrane";
        forwardAgent = true;
      };
      "github.com" = {
        hostname = "ssh.github.com";
        port = 443;
        user = "git";
      };
      "mk2" = {
        user = "thomas";
        forwardAgent = true;
      };
      # personal machines by their tailnet (MagicDNS) names, so IPs and leases never matter
      "mail" = {
        hostname = "mail";
        user = "root";
      };
      "apps" = {
        hostname = "apps";
        user = "root";
      };
      "thinky" = {
        # the router's name until thinky runs Tailscale, then "thinky"
        hostname = "thinky.localdomain";
        user = "root";
      };
    };
  };
}
