{
  config,
  lib,
  ...
}:
let
  cfg = config.services.static-sites;
in
{
  imports = [
    ./caddy.nix
    ./git-pages.nix
  ];

  options.services.static-sites.sites = lib.mkOption {
    default = { };
    description = ''
      Static sites that deploy themselves: each site's repo uploads an archive
      to git-pages with a token whose hash is in DNS at
      _git-pages-challenge.<domain>, and Caddy serves the domain from it.
    '';
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          domain = lib.mkOption { type = lib.types.str; };
          basicAuthFile = lib.mkOption {
            type = lib.types.nullOr lib.types.path;
            default = null;
            description = ''
              Caddy basic_auth credentials ("user bcrypt-hash" lines) needed to
              read the site.
            '';
          };
          contentSecurityPolicy = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = ''
              What the site's pages may load. Written from what the site
              actually uses, so it needs updating when that changes.
            '';
          };
          extraConfig = lib.mkOption {
            type = lib.types.lines;
            default = "";
            description = "Caddyfile directives placed before the site itself.";
          };
        };
      }
    );
  };

  config = lib.mkIf (cfg.sites != { }) {
    services.git-pages.enable = true;

    services.caddy.virtualHosts = lib.mapAttrs' (
      _: site:
      lib.nameValuePair site.domain {
        extraConfig = ''
          ${lib.optionalString (site.basicAuthFile != null) ''
            # uploads carry their own Authorization header, which git-pages
            # checks against DNS, so the site password can't also be asked of them
            @readers not {
              method PUT PATCH DELETE
              header Authorization "Pages *"
            }
            basic_auth @readers {
              import ${site.basicAuthFile}
            }
          ''}
          header Cross-Origin-Opener-Policy "same-origin"
          ${lib.optionalString (site.contentSecurityPolicy != null) ''
            header Content-Security-Policy "${site.contentSecurityPolicy}"
          ''}
          ${site.extraConfig}
          handle {
            encode zstd gzip
            # git-pages sends its own Cache-Control (fresh for 60s, then
            # stale while revalidating), so Caddy doesn't add one
            reverse_proxy localhost:${toString config.services.git-pages.port}
          }
        '';
      }
    ) cfg.sites;
  };
}
