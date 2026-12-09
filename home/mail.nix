{ inputs, ... }:
let
  # addresses and the Fastmail login live in the private secrets repo
  me = import "${inputs.secrets}/mail.nix";
in
{
  # one Fastmail user receives every domain; aliases and rules live in Fastmail's settings
  accounts.email.accounts.Fastmail = {
    primary = true;
    flavor = "fastmail.com";
    inherit (me)
      realName
      address
      aliases
      userName
      ;
    imap.authentication = "xoauth2";
    smtp.authentication = "xoauth2";
    thunderbird.enable = true;
  };

  programs.thunderbird = {
    enable = true;
    profiles.default.isDefault = true;
  };

  # Thunderbird rewrites profiles.ini on start unless this is set, and Home Manager owns that file
  launchd.agents.moz-legacy-profiles = {
    enable = true;
    config = {
      ProgramArguments = [
        "/bin/launchctl"
        "setenv"
        "MOZ_LEGACY_PROFILES"
        "1"
      ];
      RunAtLoad = true;
    };
  };
}
