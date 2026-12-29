{ config, inputs, ... }:
let
  cfg = config.services.taskchampion-sync-server;
  domain = "tasks.seeley.me";
in
{
  imports = [
    ./backup.nix
    ./caddy.nix
  ];

  # Taskwarrior 3's sync server, for the Mac and Termux on the phone. It's here
  # because the phone (always-on Mullvad, so no Tailscale) has to reach it from
  # anywhere, and thinky is home-only. Each device encrypts its tasks with a
  # secret that never leaves them, so this only ever stores unreadable blobs.
  services.taskchampion-sync-server = {
    enable = true;
    # only my client may store anything; its id lives in the private repo
    allowClientIds = [ (import "${inputs.secrets}/private.nix").taskchampionClientId ];
  };

  services.caddy.virtualHosts.${domain}.extraConfig = ''
    reverse_proxy ${cfg.host}:${toString cfg.port}
  '';

  # the devices each hold every task too, but a restore shouldn't depend on them
  services.backup.paths = [ cfg.dataDir ];
}
