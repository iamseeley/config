{ pkgs, config, ... }:
let
  data = "${config.home.homeDirectory}/.local/share";
  creds = "${data}/vdirsyncer";

  # asks for the DAV login once, keeps it out of the repo and the store
  dav-login = pkgs.writeShellApplication {
    name = "dav-login";
    runtimeInputs = [ pkgs.vdirsyncer ];
    text = ''
      mkdir -p ${creds}
      chmod 700 ${creds}
      read -rp "DAV username: " user
      read -rsp "App password: " pass
      echo
      umask 077
      printf '%s' "$user" > ${creds}/username
      printf '%s' "$pass" > ${creds}/password
      yes | vdirsyncer discover
      vdirsyncer sync
      vdirsyncer metasync
      # khard needs one fixed path: the address book that isn't Fastmail's shared one
      book=$(find ${data}/contacts -mindepth 1 -maxdepth 1 -type d ! -name '*.Shared' | head -1)
      ln -sfn "$book" ${data}/addressbook
    '';
  };

  login = ''
    username.fetch = ["command", "cat", "${creds}/username"]
    password.fetch = ["command", "cat", "${creds}/password"]
  '';
in
{
  home.packages = with pkgs; [
    vdirsyncer
    khal
    khard
    dav-login
  ];

  xdg.configFile."vdirsyncer/config".text = ''
    [general]
    status_path = "${creds}/status/"

    [pair calendars]
    a = "calendars_remote"
    b = "calendars_local"
    collections = ["from a"]
    metadata = ["color", "displayname"]
    conflict_resolution = "a wins"

    [storage calendars_remote]
    type = "caldav"
    url = "https://caldav.fastmail.com/"
    ${login}
    [storage calendars_local]
    type = "filesystem"
    path = "${data}/calendars/"
    fileext = ".ics"

    [pair contacts]
    a = "contacts_remote"
    b = "contacts_local"
    collections = ["from a"]
    conflict_resolution = "a wins"

    [storage contacts_remote]
    type = "carddav"
    url = "https://carddav.fastmail.com/"
    ${login}
    [storage contacts_local]
    type = "filesystem"
    path = "${data}/contacts/"
    fileext = ".vcf"
  '';

  xdg.configFile."khal/config".text = ''
    [calendars]
    [[calendars]]
    path = ${data}/calendars/*
    type = discover

    [locale]
    timeformat = %H:%M
    dateformat = %Y-%m-%d
    longdateformat = %Y-%m-%d
    datetimeformat = %Y-%m-%d %H:%M
    longdatetimeformat = %Y-%m-%d %H:%M
  '';

  xdg.configFile."khard/khard.conf".text = ''
    [addressbooks]
    [[contacts]]
    path = ${data}/addressbook

    [general]
    default_action = list
  '';

  launchd.agents.vdirsyncer = {
    enable = true;
    config = {
      ProgramArguments = [
        "${pkgs.vdirsyncer}/bin/vdirsyncer"
        "sync"
      ];
      StartInterval = 900;
      StandardErrorPath = "${creds}/sync.err.log";
    };
  };
}
