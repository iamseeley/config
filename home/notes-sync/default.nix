{
  pkgs,
  lib,
  config,
  ...
}:
let
  home = config.home.homeDirectory;

  # rules files pipe SimpleFIN data through this, so it's needed on PATH too
  simplefin-csv = pkgs.writeShellApplication {
    name = "simplefin-csv";
    runtimeInputs = [ pkgs.python3 ];
    text = ''exec python3 ${./simplefin_csv.py} "$@"'';
  };

  # its tools are on PATH so it runs the same under launchd's bare environment
  notes-sync = pkgs.writeShellApplication {
    name = "notes-sync";
    runtimeInputs = with pkgs; [
      (python3.withPackages (ps: [
        ps.garminconnect
        ps.pyyaml
      ]))
      taskwarrior3
      timewarrior
      hledger
      git
      gh
      khal
      simplefin-csv
    ];
    text = ''exec python3 ${./notes_sync.py} "$@"'';
  };
in
{
  # what to sync is personal, so it's configured in ~/wiki/wiki.toml, not here
  home.packages = [
    notes-sync
    simplefin-csv
  ];

  launchd.agents.notes-sync = {
    enable = true;
    config = {
      ProgramArguments = [ "${notes-sync}/bin/notes-sync" ];
      StartCalendarInterval = [
        {
          Hour = 4;
          Minute = 30;
        }
      ];
      # launchd doesn't read the shell's session variables
      EnvironmentVariables = lib.optionalAttrs (config.home.sessionVariables ? LEDGER_FILE) {
        inherit (config.home.sessionVariables) LEDGER_FILE;
      };
      StandardOutPath = "${home}/data/launchd.out.log";
      StandardErrorPath = "${home}/data/launchd.err.log";
    };
  };
}
