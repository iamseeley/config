# notes-sync

Pulls personal data into `~/data/*.json` once a night. Neovim
(`home/neovim/lua/daily-notes.lua`) reads only those files to fill the
`<!-- auto:start -->` … `<!-- auto:end -->` block of daily, weekly, monthly and
yearly notes. Neovim makes no network calls and shows "—" for anything missing.

```
garmin, timew, task, hledger, git, gh → notes-sync (launchd, 04:30) → ~/data/*.json → Neovim → notes
```

The JSON schemas are documented at the top of `notes_sync.py`.

## Setup

1. What to sync lives in the `[sync]` part of `~/wiki/wiki.toml`, not in this flake: it is
   personal (goal tags, repos, accounts) and changes often. The format is at
   the top of `notes_sync.py`. A source runs only if its `[sync.<source>]` table is there.
   Edits take effect on the next run, with no rebuild. Nothing secret goes in it.
2. Rebuild: `just switch` (`sudo darwin-rebuild switch --flake .#work-mac`).
3. First Garmin login, in your own terminal:

   ```
   notes-sync --login garmin
   ```

   It asks for email, password and an MFA code if the account has one. The
   password is not stored; only Garmin's session tokens are, in
   `~/.local/share/notes-sync/garmin/` (dir 700, files 600). The nightly run
   reuses and refreshes them. Run the login again only when Garmin reports
   an error saying so.
4. Start timewarrior once (`timew`) if you have never used it, so it creates its
   database. notes-sync never creates it for you.

## Daily use

| | |
|---|---|
| `notes-sync` | sync every enabled source |
| `notes-sync --source garmin` | sync one source (even if disabled) |
| `<leader>nd/nw/nm/ny` | open today's / this week's / month's / year's note |
| `<leader>nD/nW/nM/nY` | open that kind's index |
| `:NotesRefreshAuto` | refresh the current note's auto block now (`!` also redoes a final one) |

Auto blocks keep themselves current:

- **Live while the period runs.** Opening a note whose day, week, month or year
  isn't over refreshes its block from `~/data` and saves it.
- **Final once it's over.** After the period ends and a sync has run on a later
  day, the next refresh is the last: the end marker becomes
  `<!-- auto:end final -->` and the block is frozen, because `~/data` only
  keeps ~400 days and the note is the long-term record.
- **The morning daily note finalizes the rest.** `<leader>nd` finalizes the last
  week of daily notes, the last two weekly notes, last month and last year, so
  an ended note is finalized even if you never reopen it.

The daily note covers **yesterday**. On Sunday evening this week's note lacks
Sunday until a sync runs, so start the Sunday review with `notes-sync`.

Templates are in `~/wiki/templates/` and use `{{key}}`: `date`, `title`,
`longdate`, `period`, `top3` (daily) and `auto`. The auto block is
`<!-- auto:start -->`, a line with just `{{auto}}`, and `<!-- auto:end -->`.
Only the lines between the markers are ever replaced.

## Troubleshooting

- **"no [sync] config … nothing to sync"**: `~/wiki/wiki.toml` is missing or has no `[sync]`.
- **What ran?** `~/data/last_sync.json` has ok/error, time and a message per
  source. `~/data/sync.log` has the details and tracebacks. launchd's own output
  goes to `~/data/launchd.{out,err}.log`.
- **Is the job loaded?** `launchctl list | grep notes-sync`. Run it right now:
  `launchctl start org.nix-community.home.notes-sync`.
- **Garmin "run: notes-sync --login garmin"**: the tokens expired or were
  rejected. Log in again. If logins fail for everyone, Garmin has changed
  something; wait for a `garminconnect` update in nixpkgs
  (`nix flake update`, then `just switch`). The other sources keep working.
- **Garmin 429 / too many requests**: wait an hour. The first run backfills
  400 days (about 1,200 requests) and is the only heavy one.
- **timew "no timewarrior database yet"**: run `timew` once.
- **Commit counts look low**: add every address you commit as to
  `authors` under `[sync.git]` in `~/wiki/wiki.toml`.
- **Missed a night**: launchd runs a job missed during sleep when the Mac
  wakes, but not one missed while the Mac was off. Run `notes-sync` by hand.
- **Neovim shows "—"**: that source has no data for those dates. Check
  `last_sync.json`.
