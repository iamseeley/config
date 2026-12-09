{ pkgs, ... }:

let
  # see timew-hook.py for why it replaces timewarrior's stock hook
  timewHook = pkgs.writeScript "on-modify.timewarrior" (
    builtins.replaceStrings
      [ "#!/usr/bin/env python3" ''TIMEW = "timew"'' ]
      [ "#!${pkgs.python3}/bin/python3" ''TIMEW = "${pkgs.timewarrior}/bin/timew"'' ]
      (builtins.readFile ./timew-hook.py)
  );
in
{
  programs.taskwarrior = {
    enable = true;
    package = pkgs.taskwarrior3;
    colorTheme = "dark-blue-256";
    config = {
      default.command = "next";
    };
  };

  home.packages = [ pkgs.timewarrior ];

  xdg.dataFile."task/hooks/on-modify.timewarrior".source = timewHook;
}
