{ pkgs, ... }:

let
  media = pkgs.writeShellApplication {
    name = "media";
    runtimeInputs = with pkgs; [ coreutils util-linux gnugrep gnused ];
    text = ''
      dir="''${MEDIA_DIR:-$HOME/wiki/media}"
      log="$dir/log.md"
      queue="$dir/queue.md"

      # table rows only, minus the |---| separator, as aligned columns
      show() {
        grep '^|' | grep -v '^|[-: |]*$' \
          | sed -e 's/^| *//' -e 's/ *|$//' -e 's/ *| */\t/g' \
          | column -t -s $'\t'
      }
      # a literal | would split the cell
      cell() { printf '%s' "''${1//|/\/}"; }

      usage() {
        echo "usage:"
        echo "  media TYPE TITLE [CREATOR] [RATING] [NOTES]   log an entry dated today"
        echo "  media ls                                      show the log"
        echo "  media year [YYYY]                             show one year + count"
        echo "  media q [TYPE TITLE [CREATOR]]                show or add to the queue"
        echo "  media edit | qedit                            open log.md | queue.md"
      }

      case "''${1:-}" in
        "" | ls)
          show < "$log"
          ;;
        year)
          y="''${2:-$(date +%Y)}"
          { head -n 1 < <(grep '^|' "$log"); grep "^| $y" "$log" || true; } | show
          echo
          echo "$y: $(grep -c "^| $y" "$log" || true) entries"
          ;;
        q)
          if [ $# -eq 1 ]; then
            grep '^- \[ \]' "$queue" || echo "queue is empty"
          elif [ $# -lt 3 ]; then
            echo "usage: media q TYPE TITLE [CREATOR]" >&2
            exit 1
          else
            line="- [ ] $2: $3"
            [ -n "''${4:-}" ] && line="$line ($4)"
            echo "$line" >> "$queue"
            echo "$line"
          fi
          ;;
        edit)
          exec "''${EDITOR:-nvim}" + "$log"
          ;;
        qedit)
          exec "''${EDITOR:-nvim}" "$queue"
          ;;
        -h | --help | help)
          usage
          ;;
        *)
          if [ $# -lt 2 ]; then
            usage >&2
            exit 1
          fi
          printf '| %s | %s | %s | %s | %s | %s |\n' \
            "$(date +%F)" "$(cell "$1")" "$(cell "$2")" "$(cell "''${3:-}")" \
            "$(cell "''${4:-}")" "$(cell "''${5:-}")" >> "$log"
          tail -n 1 "$log" | show
          ;;
      esac
    '';
  };
in
{
  home.packages = [ media ];
}
