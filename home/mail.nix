{ inputs, lib, ... }:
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

  accounts.calendar.accounts = lib.mapAttrs (_: cal: {
    primary = cal.primary or false;
    remote = {
      type = "caldav";
      inherit (cal) url;
      inherit (me) userName;
    };
    thunderbird = {
      enable = true;
      inherit (cal) color;
    };
  }) me.calendars;

  accounts.contact.accounts.Fastmail = {
    remote = {
      type = "carddav";
      url = "https://carddav.fastmail.com/dav/addressbooks/user/${me.userName}/Default/";
      inherit (me) userName;
    };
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
