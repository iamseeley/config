{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  curl = lib.getExe pkgs.curl;
in
{
  # Every 5 minutes, check in with healthchecks.io only while ntfy answers as
  # healthy, and report failure when it doesn't. Silence, from ntfy, this
  # machine or the home connection being down, makes healthchecks.io email:
  # the one alert that can't come through ntfy.
  age.secrets.hc-ntfy-alive.file = "${inputs.secrets}/hc-ntfy-alive.age";

  systemd.services.ntfy-alive = {
    description = "Tell healthchecks.io whether ntfy is up";
    serviceConfig.Type = "oneshot";
    script = ''
      hc=$(cat ${config.age.secrets.hc-ntfy-alive.path})
      if ${curl} -fsS -m 10 https://push.seeley.me/v1/health | grep -q '"healthy":true'; then
        ${curl} -fsS -m 10 --retry 2 -o /dev/null "$hc" || true
      else
        ${curl} -fsS -m 10 --retry 2 -o /dev/null "$hc/fail" || true
      fi
    '';
  };

  systemd.timers.ntfy-alive = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*:0/5";
      Persistent = true;
    };
  };
}
