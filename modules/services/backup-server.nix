{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.backup-server;
  dataDir = config.services.restic.server.dataDir;
in
{
  options.services.backup-server.clients = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = ''
      Machines that back up here. Each gets a repository at <dataDir>/<name>,
      reached with its own rest-server login, and a weekly forget and prune
      run from this machine, since the clients themselves can only append.
    '';
  };

  config = lib.mkIf (cfg.clients != [ ]) {
    # Reachable only over Tailscale: the firewall trusts tailscale0 and doesn't
    # open the port anywhere else. Append-only means a client, or whoever takes
    # one over, can add backups but never delete them.
    services.restic.server = {
      enable = true;
      appendOnly = true;
      # each login only reaches the repository named after it
      privateRepos = true;
      htpasswd-file = config.age.secrets.restic-server-htpasswd.path;
    };

    age.secrets = {
      restic-server-htpasswd = {
        file = "${inputs.secrets}/restic-server-htpasswd.age";
        owner = "restic";
      };
    }
    // lib.listToAttrs (
      map (
        name:
        lib.nameValuePair "restic-${name}-password" {
          file = "${inputs.secrets}/restic-${name}-password.age";
          owner = "restic";
        }
      ) cfg.clients
    );

    systemd.services = lib.listToAttrs (
      map (
        name:
        lib.nameValuePair "restic-prune-${name}" {
          description = "Forget and prune ${name}'s backups, then check the repository";
          serviceConfig = {
            Type = "oneshot";
            User = "restic";
            CacheDirectory = "restic-prune-${name}";
            Environment = [
              "RESTIC_REPOSITORY=${dataDir}/${name}"
              "RESTIC_PASSWORD_FILE=${config.age.secrets."restic-${name}-password".path}"
              "RESTIC_CACHE_DIR=/var/cache/restic-prune-${name}"
            ];
            # keep-within, not keep-daily: restic's docs recommend it for
            # append-only repositories, so a compromised client adding junk
            # snapshots can't push the real ones out of the keep window
            ExecStart = "${lib.getExe pkgs.restic} forget --prune --keep-within-daily 7d --keep-within-weekly 35d --keep-within-monthly 365d";
            ExecStartPost = "${lib.getExe pkgs.restic} check";
          };
        }
      ) cfg.clients
    );

    systemd.timers = lib.listToAttrs (
      map (
        name:
        lib.nameValuePair "restic-prune-${name}" {
          wantedBy = [ "timers.target" ];
          # Sundays, well after the nightly backups
          timerConfig = {
            OnCalendar = "Sun 06:00";
            Persistent = true;
          };
        }
      ) cfg.clients
    );
  };
}
