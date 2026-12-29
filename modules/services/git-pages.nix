{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.git-pages;

  # Anything left out keeps git-pages' own default (conf/config.default.toml
  # upstream).
  configFile = (pkgs.formats.toml { }).generate "git-pages.toml" {
    log-format = "text";
    server = {
      pages = "tcp/localhost:${toString cfg.port}";
      # Caddy's hosts are declared here, so its on-demand TLS check isn't needed
      caddy = "-";
      metrics = "-";
    };
    storage = {
      type = "fs";
      fs.root = "/var/lib/git-pages/data";
    };
    limits = {
      # family.seeley.me is ~60MB of record scans and growing
      max-site-size = "512MB";
      # a whole-site upload from a home connection can outlast the 1m default
      update-timeout = "10m";
      # each site ships its own policy in a _headers file, since only the site
      # knows what its pages load
      allowed-custom-headers = [ "Content-Security-Policy" ];
    };
  };
in
{
  options.services.git-pages = {
    enable = lib.mkEnableOption "git-pages, a static site server that sites upload themselves to";
    port = lib.mkOption {
      type = lib.types.port;
      # 3000 is umami, 3001 forgejo
      default = 3010;
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.git-pages = {
      description = "git-pages static site server";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      serviceConfig = {
        ExecStart = "${lib.getExe pkgs.git-pages} -config ${configFile}";
        Restart = "on-failure";
        DynamicUser = true;
        StateDirectory = "git-pages";
        WorkingDirectory = "/var/lib/git-pages";
        # it serves files from its own directory and looks up DNS for upload
        # authorization; nothing else
        NoNewPrivileges = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        SystemCallArchitectures = "native";
      };
    };
  };
}
