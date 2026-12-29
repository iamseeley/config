{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.static-sites;
  caddy = config.services.caddy;
  rsyncSites = lib.filterAttrs (_: site: site.deploy == "rsync") cfg.sites;
  pagesSites = lib.filterAttrs (_: site: site.deploy == "pages") cfg.sites;

  # The only thing a site's deploy key may run. An rsync upload lands in a new
  # release seeded with hard links to the current one, so unchanged files cost
  # nothing, and `current` is switched only once the upload finishes; visitors
  # never see a half-copied site. `rollback` points `current` at the release
  # before it.
  deployCommand =
    name: site:
    pkgs.writeShellApplication {
      name = "deploy-site-${name}";
      runtimeInputs = with pkgs; [
        coreutils
        findutils
        gnugrep
        rrsync
        rsync
        util-linux
      ];
      text = ''
        root=${cfg.root}/${name}
        releases=$root/releases

        exec 9>"$root/.lock"
        flock 9

        switch() {
          ln -sfn "$1" "$root/.current.tmp"
          mv -T "$root/.current.tmp" "$root/current"
        }

        case "''${SSH_ORIGINAL_COMMAND:-}" in
          "rsync --server "*)
            new=$releases/$(date -u +%Y%m%dT%H%M%SZ)
            if [ -e "$root/current" ]; then
              cp -al "$(readlink -f "$root/current")" "$new"
              # directories are copies, not links, so this leaves old releases alone
              find "$new" -type d -exec chmod u+w {} +
            else
              mkdir -p "$new"
            fi
            if ! rrsync -wo "$new"; then
              rm -rf "$new"
              exit 1
            fi
            switch "$new"
            find "$releases" -mindepth 1 -maxdepth 1 -type d | sort | head -n -${toString site.keep} | xargs -r rm -rf
            ;;
          rollback)
            current=$(basename "$(readlink -f "$root/current")")
            previous=$(find "$releases" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort | grep -B1 -x "$current" | head -n1)
            if [ -z "$previous" ] || [ "$previous" = "$current" ]; then
              echo "no earlier release to roll back to" >&2
              exit 1
            fi
            switch "$releases/$previous"
            echo "now serving $previous"
            ;;
          *)
            echo "this key only accepts rsync uploads and 'rollback'" >&2
            exit 1
            ;;
        esac
      '';
    };
in
{
  imports = [
    ./caddy.nix
    ./git-pages.nix
  ];

  options.services.static-sites = {
    root = lib.mkOption {
      type = lib.types.str;
      default = "/var/www";
    };
    sites = lib.mkOption {
      default = { };
      description = ''
        Static sites that deploy themselves. An rsync site gets a user named
        site-<name> whose key can only upload to its own releases; a pages
        site uploads an archive to git-pages with a token whose hash is in
        DNS at _git-pages-challenge.<domain>.
      '';
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            domain = lib.mkOption { type = lib.types.str; };
            deploy = lib.mkOption {
              type = lib.types.enum [
                "rsync"
                "pages"
              ];
              default = "rsync";
            };
            deployKey = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Public SSH key allowed to deploy this site (rsync only).";
            };
            keep = lib.mkOption {
              type = lib.types.ints.positive;
              default = 5;
              description = "Releases kept for rollback, the current one included.";
            };
            basicAuthFile = lib.mkOption {
              type = lib.types.nullOr lib.types.path;
              default = null;
              description = ''
                Caddy basic_auth credentials ("user bcrypt-hash" lines) needed to
                read the site.
              '';
            };
            extraConfig = lib.mkOption {
              type = lib.types.lines;
              default = "";
              description = "Caddyfile directives placed before the file server.";
            };
          };
        }
      );
    };
  };

  config = lib.mkIf (cfg.sites != { }) {
    assertions = lib.mapAttrsToList (name: site: {
      assertion = site.deploy == "rsync" -> site.deployKey != null;
      message = "static-sites.sites.${name} deploys with rsync and needs a deployKey";
    }) cfg.sites;

    services.git-pages.enable = lib.mkIf (pagesSites != { }) true;

    users.users = lib.mapAttrs' (
      name: site:
      lib.nameValuePair "site-${name}" {
        isSystemUser = true;
        group = "site-${name}";
        home = "${cfg.root}/${name}";
        # sshd runs the forced command through the login shell, so nologin won't do
        useDefaultShell = true;
        openssh.authorizedKeys.keys = [
          ''restrict,command="${lib.getExe (deployCommand name site)}" ${site.deployKey}''
        ];
      }
    ) rsyncSites;

    users.groups = lib.mapAttrs' (name: _: lib.nameValuePair "site-${name}" { }) rsyncSites;

    systemd.tmpfiles.rules = lib.concatLists (
      lib.mapAttrsToList (name: _: [
        "d ${cfg.root}/${name} 0750 site-${name} ${caddy.group} -"
        "d ${cfg.root}/${name}/releases 0750 site-${name} ${caddy.group} -"
      ]) rsyncSites
    );

    services.caddy.virtualHosts =
      lib.mapAttrs' (
        name: site:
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
            ${site.extraConfig}
            handle {
              encode zstd gzip
              # git-pages sends its own Cache-Control (fresh for 60s, then
              # stale while revalidating), so Caddy doesn't add one
              reverse_proxy localhost:${toString config.services.git-pages.port}
            }
          '';
        }
      ) pagesSites
      // lib.mapAttrs' (
        name: site:
        lib.nameValuePair site.domain {
          extraConfig = ''
            ${lib.optionalString (site.basicAuthFile != null) ''
              basic_auth {
                import ${site.basicAuthFile}
              }
            ''}
            ${site.extraConfig}
            handle {
              root * ${cfg.root}/${name}/current
              encode zstd gzip
              header Cache-Control "public, max-age=600, must-revalidate"
              file_server
            }

            handle_errors 404 {
              root * ${cfg.root}/${name}/current
              rewrite * /404.html
              file_server
            }
          '';
        }
      ) rsyncSites;
  };
}
