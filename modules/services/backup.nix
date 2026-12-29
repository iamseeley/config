{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.backup;
  name = config.networking.hostName;
  # database dumps made just before each backup, so restic never copies a
  # database mid-write
  dumps = "/var/backup/restic";
  postgres = config.services.postgresql.package;
in
{
  options.services.backup = {
    server = lib.mkOption {
      type = lib.types.str;
      default = "thinky";
      description = "Tailnet name of the machine running the append-only rest-server.";
    };
    paths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Files and directories to back up, besides the database dumps.";
    };
    exclude = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Paths under those not worth keeping (logs, caches).";
    };
    postgresDatabases = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
    sqliteDatabases = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "SQLite files to copy with SQLite's own .backup, which is safe while the app writes.";
    };
    stopServices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Services stopped for the backup, so their files and databases match.";
    };
  };

  config = lib.mkIf (cfg.paths != [ ] || cfg.postgresDatabases != [ ] || cfg.sqliteDatabases != [ ]) {
    age.secrets."restic-${name}-password".file = "${inputs.secrets}/restic-${name}-password.age";
    age.secrets."restic-${name}-rest".file = "${inputs.secrets}/restic-${name}-rest.age";

    systemd.tmpfiles.rules = [ "d ${dumps} 0700 root root -" ];

    services.restic.backups.${name} = {
      repository = "rest:http://${cfg.server}:8000/${name}/";
      # RESTIC_REST_USERNAME and RESTIC_REST_PASSWORD
      environmentFile = config.age.secrets."restic-${name}-rest".path;
      passwordFile = config.age.secrets."restic-${name}-password".path;
      initialize = true;
      paths = [ dumps ] ++ cfg.paths;
      inherit (cfg) exclude;
      timerConfig = {
        OnCalendar = "04:00";
        RandomizedDelaySec = "30m";
        Persistent = true;
      };
      # the server is append-only, so forget and prune run there, not here

      backupPrepareCommand = ''
        set -euo pipefail
        rm -rf ${dumps}/*
        ${lib.concatMapStrings (db: ''
          ${pkgs.util-linux}/bin/runuser -u postgres -- ${postgres}/bin/pg_dump --format=custom ${db} > ${dumps}/${db}.pgdump
        '') cfg.postgresDatabases}
        ${lib.concatMapStrings (db: ''
          ${lib.getExe pkgs.sqlite} ${db} ".backup '${dumps}/${baseNameOf db}'"
        '') cfg.sqliteDatabases}
        ${lib.concatMapStrings (s: ''
          systemctl stop ${s}
        '') cfg.stopServices}
      '';
      # runs whether or not the backup worked, so nothing stays stopped
      backupCleanupCommand = lib.concatMapStrings (s: ''
        systemctl start ${s}
      '') cfg.stopServices;
    };
  };
}
