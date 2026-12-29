{
  config,
  inputs,
  lib,
  ...
}:
{
  imports = [
    ./family-notes.nix
    ./static-sites.nix
  ];

  services.family-notes = {
    enable = true;
    # Kept here rather than fetched from the site repo, which is private and
    # so cannot be a flake input without handing nix a token.
    source = ./family-notes/notes.mjs;
    adminTokenFile = config.age.secrets.family-notes-admin.path;
  };

  age.secrets.family-notes-admin.file = "${inputs.secrets}/family-notes-admin.age";

  # One shared password for the whole family. The hash is a bcrypt digest
  # produced by `caddy hash-password`; agenix keeps it out of the repo.
  age.secrets.family-site-basicauth = {
    file = "${inputs.secrets}/family-site-basicauth.age";
    owner = config.services.caddy.user;
    group = config.services.caddy.group;
  };

  # The site repo uploads itself to git-pages (~60MB of record scans, changed
  # far more often than the machine), with a token whose hash is in DNS at
  # _git-pages-challenge.family.seeley.me.
  services.static-sites.sites.family = {
    domain = "family.seeley.me";
    # Everything is behind the family password: the tree includes living
    # people, so none of it should be public.
    basicAuthFile = config.age.secrets.family-site-basicauth.path;
    # its own scripts, styles, /data and /api; map tiles from OpenStreetMap;
    # data: for Leaflet's built-in images. The genealogy sites are only links.
    contentSecurityPolicy = lib.concatStringsSep "; " [
      "default-src 'self'"
      "script-src 'self'"
      "connect-src 'self'"
      "style-src 'self' 'unsafe-inline'"
      "img-src 'self' data: https://tile.openstreetmap.org"
      "object-src 'none'"
      "base-uri 'self'"
      "form-action 'self'"
      "frame-ancestors 'none'"
    ];
    extraConfig = ''
      handle /api/* {
        reverse_proxy 127.0.0.1:${toString config.services.family-notes.port}
      }
    '';
  };
}
