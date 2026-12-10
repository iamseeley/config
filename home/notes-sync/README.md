# notes-sync

Every night at 04:30 (launchd), `notes-sync` pulls data into `~/data/*.json`:
Garmin, timewarrior, taskwarrior, SimpleFIN bank transactions (imported into the
hledger journal), hledger totals, git commits and posts, the calendar, Anki
reviews, people/places/media notes, CSV row counts, and the 12-week cycle. Neovim
reads only those files to fill the auto sections of daily, weekly, monthly and
yearly notes; missing data shows "—".

What to sync is configured in `~/wiki/wiki.toml` (each `[sync.<source>]` table
that's present is on). Data file formats are at the top of `notes_sync.py`.

## Commands

| | |
|---|---|
| `notes-sync` | sync everything configured |
| `notes-sync --source garmin` | one source |
| `notes-sync --login garmin` / `simplefin` | one-time interactive login (tokens in `~/.local/share/notes-sync/`, dir 700) |
| `<leader>nd/nw/nm/ny` | open today's / this week's / month's / year's note |
| `:NotesRefreshAuto` | regenerate the current note's auto section now |
| `today` | tmux window: today's note + `task` |
| `pick [work] ID…` | set the day's +next picks (personal by default) |

A note's auto section updates whenever it's opened, until its period ends (two
days later for weekly/monthly/yearly notes, so the last sync lands), then it
stays as the record. Only the lines between `<!-- auto:start -->` and
`<!-- auto:end -->` ever change.

## Troubleshooting

- **What ran?** `~/data/last_sync.json` (ok/error per source), details in
  `~/data/sync.log`. Run now: `launchctl start org.nix-community.home.notes-sync`.
- **"run: notes-sync --login garmin"**: tokens expired; log in again.
- **Garmin 429**: wait an hour.
- **timew "no database yet"**: run `timew` once.
- **Missed a night**: launchd catches up after sleep, not after power-off; run
  `notes-sync`.
