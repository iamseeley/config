{ pkgs, ... }:
let
  # "⏱ practice learn.rust 0:42" while timewarrior is tracking, nothing otherwise
  timew-status = pkgs.writeShellApplication {
    name = "timew-status";
    runtimeInputs = [ pkgs.timewarrior ];
    text = ''
      [ "$(timew get dom.active 2>/dev/null)" = 1 ] || exit 0
      tags=()
      for i in $(seq 1 "$(timew get dom.active.tags.count)"); do
        tags+=("$(timew get "dom.active.tags.$i")")
      done
      iso=$(timew get dom.active.duration)
      d=$(sed -nE 's/^P([0-9]+)D.*/\1/p' <<<"$iso")
      h=$(sed -nE 's/.*T([0-9]+)H.*/\1/p' <<<"$iso")
      m=$(sed -nE 's/.*[TH]([0-9]+)M.*/\1/p' <<<"$iso")
      printf '⏱ %s %d:%02d ' "''${tags[*]}" "$(( ''${d:-0} * 24 + ''${h:-0} ))" "''${m:-0}"
    '';
  };

  # the "today" tmux window: today's daily note on the left, task on the right
  today = pkgs.writeShellApplication {
    name = "today";
    text = ''
      setup() {
        local session=$1
        if tmux list-windows -t "$session" -F '#W' | grep -qx today; then
          tmux select-window -t "$session:today"
          return
        fi
        note=$(tmux new-window -P -F '#{pane_id}' -t "$session" -n today -c ~/wiki "nvim +NotesToday")
        list=$(tmux split-window -P -F '#{pane_id}' -h -l 40% -t "$note" -c ~/wiki)
        tmux send-keys -t "$list" task Enter
        tmux split-window -v -t "$list" -c ~/wiki
        tmux select-pane -t "$note"
      }

      if [ -n "''${TMUX:-}" ]; then
        setup "$(tmux display-message -p '#S')"
      else
        tmux has-session -t main 2>/dev/null || tmux new-session -d -s main
        setup main
        exec tmux attach -t main
      fi
    '';
  };
  # pick [context] ID…: make these tasks the +next picks for that taskwarrior
  # context ("off" = personal by default, "work"), clearing its old picks
  pick = pkgs.writeShellApplication {
    name = "pick";
    runtimeInputs = [ pkgs.taskwarrior3 ];
    text = ''
      context=off
      if [ $# -gt 0 ] && ! [[ $1 =~ ^[0-9]+$ ]]; then context=$1; shift; fi
      read -ra filter <<<"$(task _get "rc.context.$context.read")"
      task rc.confirmation=off rc.verbose=nothing +next status:pending "(" "''${filter[@]}" ")" modify -next || true
      for id in "$@"; do task rc.verbose=nothing "$id" modify +next; done
      task rc.verbose=nothing +next status:pending "(" "''${filter[@]}" ")" list
    '';
  };
in
{
  home.packages = [
    today
    timew-status
    pick
  ];

  programs.tmux.extraConfig = ''
    set -g status-interval 5
    set -g status-right-length 80
    set -g status-right "#(timew-status)%H:%M"
  '';
}
