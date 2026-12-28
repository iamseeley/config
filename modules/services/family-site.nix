{ config, inputs, ... }:
let
  # Where the built site is rsynced to. The content is deployed on its own,
  # not as a flake input: it carries 41MB of record scans and is regenerated
  # far more often than the machine, so pinning it here would mean a full
  # nixos-rebuild to change a paragraph and a copy of every scan in the store
  # for every generation.
  root = "/var/www/family";
in
{
  imports = [
    ./caddy.nix
    ./family-notes.nix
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

  systemd.tmpfiles.rules = [
    "d ${root} 0755 ${config.services.caddy.user} ${config.services.caddy.group} -"
  ];

  services.caddy.virtualHosts."family.seeley.me".extraConfig = ''
    # Everything is behind the family password: the tree includes living
    # people, so none of it should be public.
    basic_auth {
      import ${config.age.secrets.family-site-basicauth.path}
    }

    handle /api/* {
      reverse_proxy 127.0.0.1:${toString config.services.family-notes.port}
    }

    handle {
      root * ${root}
      encode zstd gzip

      # Record scans never change once written; the HTML is regenerated often.
      @media path /media/*
      header @media Cache-Control "public, max-age=31536000, immutable"
      header Cache-Control "public, max-age=600, must-revalidate"

      file_server
    }

    # A sibling of handle, not nested inside it: handle_errors is not an
    # ordered HTTP handler and Caddy refuses it within a handle block.
    handle_errors 404 {
      rewrite * /404.html
      file_server
    }
  '';
}
