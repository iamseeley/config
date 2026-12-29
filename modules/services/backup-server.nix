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
  # healthchecks.io: a check-in at the start, then success or failure. A
  # failed check-in never fails the job.
  ping =
    secret: path:
    ''${lib.getExe pkgs.curl} -fsS -m 10 --retry 3 -o /dev/null "$(cat ${
      config.age.secrets.${secret}.path
    })${path}" || true'';
  pinged = secret: {
    preStart = ping secret "/start";
    postStop = ''
      if [ "$SERVICE_RESULT" = success ]; then ${ping secret ""}; else ${ping secret "/fail"}; fi
    '';
  };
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
    // {
      b2 = {
        file = "${inputs.secrets}/b2.age";
        owner = "restic";
      };
    }
    // lib.listToAttrs (
      lib.concatMap (name: [
        (lib.nameValuePair "restic-${name}-password" {
          file = "${inputs.secrets}/restic-${name}-password.age";
          owner = "restic";
        })
        (lib.nameValuePair "hc-${name}-prune" {
          file = "${inputs.secrets}/hc-${name}-prune.age";
          owner = "restic";
        })
        (lib.nameValuePair "hc-${name}-offsite" {
          file = "${inputs.secrets}/hc-${name}-offsite.age";
          owner = "restic";
        })
      ]) cfg.clients
    );

    systemd.services = lib.listToAttrs (
      map (
        name:
        lib.nameValuePair "restic-prune-${name}" (
          pinged "hc-${name}-prune"
          // {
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
        )
      ) cfg.clients
      ++ map (
        name:
        lib.nameValuePair "restic-offsite-${name}" (
          pinged "hc-${name}-offsite"
          // {
            description = "Copy ${name}'s backups to Backblaze B2";
            # never while a prune rewrites the repository
            after = [ "restic-prune-${name}.service" ];
            path = [ pkgs.rclone ];
            serviceConfig = {
              Type = "oneshot";
              User = "restic";
              # B2_BUCKET and the rclone remote "b2"
              EnvironmentFile = config.age.secrets.b2.path;
            };
            # A mirror of the repository: B2 holds a complete restic repository
            # that restores without this machine. Files a prune removes here
            # are only hidden in B2, and the bucket keeps hidden versions for 30
            # days, so a bad prune or a wiped disk can still be undone.
            script = ''
              repo=${dataDir}/${name}
              if [ ! -s "$repo/config" ]; then
                echo "$repo has no restic repository; refusing to mirror an empty one over the copy" >&2
                exit 1
              fi
              rclone sync "$repo" "b2:$B2_BUCKET/${name}" --fast-list --transfers 4 --stats-one-line --stats 0
            '';
          }
        )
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
      ++ map (
        name:
        lib.nameValuePair "restic-offsite-${name}" {
          wantedBy = [ "timers.target" ];
          # every morning, after the nightly backups (04:00 to 04:30) and,
          # on Sundays, after the prune
          timerConfig = {
            OnCalendar = "07:00";
            Persistent = true;
          };
        }
      ) cfg.clients
    );
  };
}
