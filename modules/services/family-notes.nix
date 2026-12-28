{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.family-notes;
in
{
  options.services.family-notes = {
    enable = lib.mkEnableOption "notes and corrections for family.seeley.me";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8787;
      description = "Loopback port. Caddy proxies /api/* here.";
    };

    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/family-notes";
      description = "Holds notes.db.";
    };

    source = lib.mkOption {
      type = lib.types.path;
      description = "The notes.mjs service file.";
    };

    adminTokenFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = ''
        A file holding the token required to delete a note. Without it,
        deletion is refused outright. Caddy's shared password gets a reader
        in; it must not also let them erase someone else's note.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.family-notes = {
      description = "family.seeley.me notes and corrections";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];

      environment = {
        PORT = toString cfg.port;
        DB_PATH = "${cfg.stateDir}/notes.db";
      };

      serviceConfig = {
        # node:sqlite is still flagged experimental, hence the warning suppression.
        ExecStart = "${pkgs.nodejs_22}/bin/node --no-warnings ${cfg.source}";
        Restart = "on-failure";
        RestartSec = 5;

        DynamicUser = true;
        StateDirectory = baseNameOf cfg.stateDir;
        WorkingDirectory = cfg.stateDir;

        EnvironmentFile = lib.mkIf (cfg.adminTokenFile != null) cfg.adminTokenFile;

        # It writes one SQLite file and listens on loopback. Nothing else.
        NoNewPrivileges = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" ];
        RestrictNamespaces = true;
        LockPersonality = true;
        # No MemoryDenyWriteExecute: V8 is a JIT and needs W^X pages to
        # generate code. With it set, node aborts at startup with ENOMEM.
        SystemCallArchitectures = "native";
        SystemCallFilter = [ "@system-service" "~@privileged" "~@resources" ];
      };
    };
  };
}
