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
      h=$(sed -nE 's/.*T([0-9]+)H.*/\1/p' <<<"$iso")
      m=$(sed -nE 's/.*[TH]([0-9]+)M.*/\1/p' <<<"$iso")
      printf '⏱ %s %d:%02d ' "''${tags[*]}" "''${h:-0}" "''${m:-0}"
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
in
{
  home.packages = [
    today
    timew-status
  ];

  programs.tmux.extraConfig = ''
    set -g status-interval 5
    set -g status-right-length 80
    set -g status-right "#(timew-status)%H:%M"
  '';
}
