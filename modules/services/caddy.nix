{ lib, ... }:
{
  # Every host gets these headers. HSTS and nosniff are set after the upstream
  # answers, overriding nothing an app sets differently. X-Frame-Options is
  # only a default (the ?), so an app's own value wins; Caddy drops ? defaults
  # on some reverse_proxy responses, which is why the two that matter aren't
  # written that way. Content-Security-Policy is per site, since only the site
  # knows what it loads; static sites ship one in their _headers file.
  options.services.caddy.virtualHosts = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        config.extraConfig = lib.mkBefore ''
          import security-headers
        '';
      }
    );
  };

  config = {
    # sites are declared by each service module via services.caddy.virtualHosts
    services.caddy.enable = true;

    services.caddy.extraConfig = ''
      (security-headers) {
        header {
          defer
          Strict-Transport-Security "max-age=31536000; includeSubDomains"
          X-Content-Type-Options "nosniff"
        }
        header ?X-Frame-Options "SAMEORIGIN"
      }
    '';

    networking.firewall.allowedTCPPorts = [
      80
      443
    ];
  };
}
