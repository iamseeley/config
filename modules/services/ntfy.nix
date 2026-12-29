{ config, inputs, ... }:
let
  cfg = config.services.ntfy-sh;
  domain = "push.seeley.me";
in
{
  imports = [ ./caddy.nix ];

  # One push server for two jobs: alerts from the machines, and UnifiedPush for
  # apps on the phone, with ntfy's Android app as the distributor. It runs here
  # because apps is the public machine; thinky stays home-only. If apps itself
  # is down, healthchecks.io and the uptime monitor still reach me by email.
  services.ntfy-sh = {
    enable = true;
    # users and tokens (NTFY_AUTH_USERS, NTFY_AUTH_TOKENS) stay out of the
    # store; everything below is not secret
    environmentFile = config.age.secrets.ntfy-server.path;
    settings = {
      base-url = "https://${domain}";
      listen-http = "127.0.0.1:2586";
      behind-proxy = true;
      cache-file = "/var/lib/ntfy-sh/cache.db";
      auth-file = "/var/lib/ntfy-sh/user.db";
      # nobody reads or writes anything unless a rule below allows it
      auth-default-access = "deny-all";
      enable-signup = false;
      web-root = "disable";
      auth-access = [
        # UnifiedPush: app servers (Matrix, Mastodon) push without logging in,
        # to the random up… topics the phone's apps register. So no alert
        # topic may ever start with "up".
        "*:up*:write-only"
        "phone:up*:read-write"
        "phone:alerts-*:read-only"
        "apps:alerts-apps:write-only"
        "thinky:alerts-thinky:write-only"
      ];
    };
  };

  age.secrets.ntfy-server.file = "${inputs.secrets}/ntfy-server.age";

  services.caddy.virtualHosts.${domain}.extraConfig = ''
    reverse_proxy ${cfg.settings.listen-http}
  '';
}
