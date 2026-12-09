{ pkgs, config, ... }:
let
  # Shows new transactions from the rules files next to the journal, then
  # imports them into this year's file on confirmation.
  fin-import = pkgs.writeShellApplication {
    name = "fin-import";
    runtimeInputs = [ pkgs.hledger ];
    text = ''
      dir=$(dirname "''${LEDGER_FILE:?LEDGER_FILE is not set}")
      year=$(date +%Y)
      journal="$dir/$year.journal"
      if [ ! -f "$journal" ]; then
        printf '; %s transactions\n' "$year" > "$journal"
        printf 'include %s.journal\n' "$year" >> "$LEDGER_FILE"
      fi

      shopt -s nullglob
      rules=("$dir"/rules/*.rules)
      if [ ''${#rules[@]} -eq 0 ]; then
        echo "no rules files in $dir/rules"
        exit 1
      fi

      new=$(hledger -f "$journal" import --dry-run "''${rules[@]}")
      if [ -z "$new" ]; then
        echo "nothing new to import"
        exit 0
      fi
      printf '%s\n\n' "$new"
      unknown=$(printf '%s\n' "$new" | grep -c ':unknown' || true)
      echo "$unknown postings to an :unknown account; add a rule for them or fix them after"

      read -rp "Import these? [y/N] " answer
      if [ "$answer" = y ]; then
        hledger -f "$journal" import "''${rules[@]}"
        hledger check
      fi
    '';
  };
in
{
  home.packages = with pkgs; [
    hledger
    hledger-ui
    fin-import
  ];

  home.sessionVariables.LEDGER_FILE = "${config.home.homeDirectory}/wiki/finances/ledger.journal";

  xdg.configFile."hledger/hledger.conf".text = ''
    [ui]
    --theme=terminal.dark
  '';
}
