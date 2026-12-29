{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  host = config.networking.hostName;
in
{
  # Any service that fails sends its last log lines to the phone, through
  # ntfy on apps (push.seeley.me), on this machine's own topic. The pattern is
  # systemd.unit(5)'s "top level drop-ins with template units"; see
  # https://samasaur1.github.io/blog/notifying-on-failed-systemd-services
  age.secrets.ntfy-alerts.file = "${inputs.secrets}/ntfy-alerts-${host}.age";

  systemd.services."notify-failure@" = {
    description = "Alert that %i failed";
    serviceConfig = {
      Type = "oneshot";
      # NTFY_TOKEN, which may only publish to alerts-<host>
      EnvironmentFile = config.age.secrets.ntfy-alerts.path;
    };
    scriptArgs = "%i";
    script = ''
      unit="$1"
      log=$(${pkgs.systemd}/bin/journalctl -u "$unit" -n 15 --no-pager -o cat | tail -c 3000)
      ${lib.getExe pkgs.curl} -fsS -o /dev/null --max-time 20 --retry 3 \
        -H "Authorization: Bearer $NTFY_TOKEN" \
        -H "Title: $unit failed on ${host}" \
        -H "Priority: high" \
        -H "Tags: warning" \
        --data-binary "$log" \
        https://push.seeley.me/alerts-${host}
    '';
  };

  # every service gets it, without each one having to ask
  systemd.units."service.d/10-notify-failure.conf".text = ''
    [Unit]
    OnFailure=notify-failure@%N.service
  '';

  # except the notifier itself, or a failed alert would alert about itself
  systemd.units."notify-failure@.service.d/10-notify-failure.conf".enable = false;
}
