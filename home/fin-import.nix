# Nightly SimpleFIN -> hledger import. The code is in a private repo at
# ~/Workspace/fin-import and runs from there, so changing it needs no rebuild.
{ pkgs, config, ... }:
let
  home = config.home.homeDirectory;
  src = "${home}/Workspace/fin-import";
  python = pkgs.python3.withPackages (ps: [ ps.requests ]);

  # rules files pipe SimpleFIN data through this, so it's needed on PATH too
  simplefin-csv = pkgs.writeShellApplication {
    name = "simplefin-csv";
    runtimeInputs = [ python ];
    text = ''exec python3 ${src}/simplefin_csv.py "$@"'';
  };

  # its tools are on PATH so it runs the same under launchd's bare environment
  fin-import = pkgs.writeShellApplication {
    name = "fin-import";
    runtimeInputs = [
      python
      pkgs.hledger
      pkgs.git
      simplefin-csv
    ];
    text = ''exec python3 ${src}/fin_import.py "$@"'';
  };
in
{
  home.packages = [
    fin-import
    simplefin-csv
  ];

  launchd.agents.fin-import = {
    enable = true;
    config = {
      ProgramArguments = [ "${fin-import}/bin/fin-import" ];
      StartCalendarInterval = [
        {
          Hour = 4;
          Minute = 30;
        }
      ];
      # launchd doesn't load session variables
      EnvironmentVariables.LEDGER_FILE = config.home.sessionVariables.LEDGER_FILE;
      StandardErrorPath = "${home}/.local/share/fin-import/launchd.err.log";
    };
  };
}
