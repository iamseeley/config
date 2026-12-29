{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.forgejo;
  domain = "forge.seeley.me";
in
{
  imports = [
    ./backup.nix
    ./caddy.nix
  ];

  services.forgejo = {
    enable = true;
    # clone URLs read git@forge.seeley.me, as on other forges
    user = "git";
    group = "git";
    # sqlite: one user, and the whole forge is a directory to back up
    database.type = "sqlite3";
    settings = {
      server = {
        DOMAIN = domain;
        ROOT_URL = "https://${domain}/";
        HTTP_ADDR = "127.0.0.1";
        # umami has 3000
        HTTP_PORT = 3001;
        # git over ssh goes through the system sshd on port 22, which already
        # only takes keys
        SSH_PORT = 22;
      };
      # public to read, but only accounts the admin makes can sign in
      service = {
        DISABLE_REGISTRATION = true;
        REQUIRE_SIGNIN_VIEW = false;
      };
      # pushing to a new git@forge.seeley.me:<user>/<repo>.git creates it, private
      repository = {
        ENABLE_PUSH_CREATE_USER = true;
        DEFAULT_PUSH_CREATE_PRIVATE = true;
      };
      session.COOKIE_SECURE = true;
      actions.ENABLED = true;
    };
  };

  # the module only creates its user when it is named forgejo
  users.users.git = {
    isSystemUser = true;
    group = "git";
    home = cfg.stateDir;
    useDefaultShell = true;
  };
  users.groups.git = { };

  # `forgejo admin ...` from a root shell, as the forge's user and with its config
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "forgejo" ''
      cd ${cfg.stateDir}
      exec ${pkgs.util-linux}/bin/runuser -u ${cfg.user} -- \
        env GITEA_WORK_DIR=${cfg.stateDir} GITEA_CUSTOM=${cfg.customDir} \
        ${lib.getExe cfg.package} "$@"
    '')
  ];

  services.caddy.virtualHosts.${domain}.extraConfig = ''
    reverse_proxy ${cfg.settings.server.HTTP_ADDR}:${toString cfg.settings.server.HTTP_PORT}
  '';

  # Forgejo's docs ask for it to be stopped while backed up, so repositories
  # and database match; it's down for the minute the backup takes
  services.backup = {
    paths = [ cfg.stateDir ];
    exclude = [
      "${cfg.stateDir}/log"
      "${cfg.stateDir}/data/tmp"
      "${cfg.stateDir}/data/repo-archive"
    ];
    stopServices = [ "forgejo" ];
  };
}
