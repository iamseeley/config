{
  inputs,
  lib,
  pkgs,
  ...
}:
let
  # work machines live in the private secrets repo, not here
  private = import "${inputs.secrets}/private.nix";
in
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
      "github.com" = {
        hostname = "ssh.github.com";
        port = 443;
        user = "git";
      };
      # personal machines by their tailnet (MagicDNS) names, so IPs and leases never matter
      "apps" = {
        hostname = "apps";
        user = "root";
      };
      "thinky" = {
        hostname = "thinky";
        user = "root";
      };
    }
    // private.sshHosts;
  };
}
