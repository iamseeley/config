"""notes-sync: pull personal data into ~/data/*.json for the wiki notes.

Each source is independent: it runs in its own try/except, writes its own
files atomically, and reports to ~/data/last_sync.json and ~/data/sync.log.
Neovim only ever reads these files.

Config: the [sync] part of ~/wiki/wiki.toml (or --config / $NOTES_SYNC_CONFIG).
It lives in the wiki, not the flake, because it is personal and changes often.
A source runs only if its table is present (and has no `enabled = false`):

  [sync]
  data_dir = "~/data"                       # optional, this is the default
  [sync.garmin]
  keep_days = 400                           # optional, this is the default
  [sync.timew]
  goal_tags = ["deep", "admin"]             # count only these; default: the
                                            # values of [goals], else all tags
  [sync.task]
  highlight = ["study"]                     # extra per-day counts for these projects
  [sync.hledger]
  journal = "~/ledger.journal"              # optional, default $LEDGER_FILE
  accounts = ["assets:savings:emergency"]   # month-end balances to track
  exclude = ["income:unrealized"]           # left out of income and savings
  [sync.git]
  authors = ["me@example.com"]              # optional, default each repo's user.email
  repos = { blog = "~/code/blog" }
  posts = { repo = "~/code/blog", dir = "content/posts" }
  [sync.gh]
  repos = ["owner/name"]
  [sync.simplefin]                          # bank transactions, see simplefin_csv.py
  import = true                             # add new ones from rules/simplefin/*.rules
  days = 40                                 # how far back each fetch looks
  [sync.wiki]                               # people, places, media notes
  path = "~/wiki"                           # links from daily notes, Garmin
  radius_km = 2                             # visits within this of a place
                                            # (a place's own radius_km wins)
  suggest_after = 5                         # starts before suggesting a place
  [sync.cards]                              # CARD: q :: a #tag lines -> Anki
  deck = "Default"                          # through AnkiConnect, when Anki is open
  paths = ["notes/daily/*.md"]              # files to scan, relative to wiki
  [sync.cards.forms.WORD]                   # "WORD: a | b | c #tag" lines
  note_type = "Word"                        # Anki note type to create
  fields = ["Term", "Meaning", "Example"]   # filled in order
  card_decks = { Reverse = "Default::Rev" } # move some card types elsewhere
  tags = ["src::notes"]
  [sync.anki]                               # review history, read-only
  collection = "~/Anki2/User 1/collection.anki2"
  [sync.calendar]                           # events from khal
  days = 14
  exclude = ["Blocks"]                      # calendars to leave out
  [sync.csv.books]                          # rows per day of any CSV
  path = "~/books.csv"
  date_column = "finished"

  [cycle]                                   # current 12-week cycle, copied to
  number = 1                                # ~/data/cycle.json for the scorecard
  start = 2026-12-09
  weeks = 12
  hours = { deep = 6 }                      # weekly hours target per goal
  days = { anki = 5 }                       # days per week with data in <name>.json
  tasks = { study = 3 }                     # weekly completed tasks per project
  counts = { books = 1 }                    # weekly rows from [sync.csv.<name>]
  activities.sessions = { count = 3, exclude = ["walking"] }  # weekly Garmin
  activities.swims = { count = 1, types = ["lap_swimming"] }   # activities

JSON schemas (dates are local YYYY-MM-DD; units are imperial):

  garmin_daily.json      {"2026-12-07": {"sleep_hours": 7.4, "sleep_score": 81,
                           "resting_hr": 52, "hrv_status": "BALANCED", "hrv_avg": 55,
                           "steps": 10234, "body_battery_high": 90,
                           "body_battery_low": 20, "weight_lb": 170.2}}
                         (any field may be missing; the day holds the night that
                          ended that morning, which is how Garmin dates sleep)
  garmin_activities.json [{"id": 123, "date": "2026-12-07", "start": "2026-12-07 18:02",
                           "type": "running", "name": "Morning Run",
                           "duration_min": 30.0, "distance_mi": 3.1,
                           "elevation_ft": 0, "avg_hr": 120, "calories": 450,
                           "lat": 40.1, "lon": -75.2}]          (oldest first)
  timew.json             {"2026-12-07": {"deep": 2.5, "admin": 1.0}}
                         (hours per tag, only goal_tags when set, so the
                          description/project tags the taskwarrior hook adds
                          are ignored; an interval with two tags counts for both)
  tasks.json             {"2026-12-07": {"done": 4, "highlight": {"study": 1},
                           "projects": {"study": 2},
                           "titles": ["fix the build", ...]}}
  simplefin.json         SimpleFIN's /accounts response as is (accounts with
                          balances and transactions); read by simplefin-csv
  calendar.json          {"2026-12-09": [{"title": "Dentist", "start": "15:00",
                           "end": "16:00", "all_day": false, "location": "",
                           "calendar": "personal"}]}   (today onward)
  anki.json              {"2026-12-09": {"reviews": 120, "new": 10, "minutes": 18.5}}
  wiki.json              {"people": {"people/jane": {...frontmatter, "linked": [dates]}},
                          "places": {"places/gym": {..., "linked": [...], "visits": [...]}},
                          "media": {"media/books/x": {..., "linked": [...]}},
                          "place_suggestions": [{"lat", "lon", "count", "last", "types"}]}
                         (linked = daily notes that link it; visits = Garmin starts nearby)
  counts.json            {"books": {"2026-11-17": 1}}   (rows per day,
                          one entry per [sync.csv.<name>])
  cycle.json             the [cycle] table as is, e.g. {"number": 1,
                           "start": "2026-12-09", "weeks": 12,
                           "hours": {"deep": 6}, "tasks": {...}}
  hledger.json           {"months": {"2026-11": {"income": 5000, "expenses": 800}},
                          "weeks": {"2026-11-30": {"income": 0, "expenses": 120}},
                          "balances": {"2026-11": {"assets:savings:emergency": 1500}},
                          "networth": {"2026-11": 25000}}
                         (weeks keyed by their Monday; balances and net worth
                          (assets + liabilities) are month-end)
  git.json               {"2026-12-07": {"blog": 5}}   (your commits per repo)
  posts.json             [{"date": "2026-12-07", "path": "content/posts/x.md"}]
  gh_stars.json          {"2026-12-07": {"owner/name": 42}}  (one snapshot per day)
  last_sync.json         {"garmin": {"ok": true, "at": "2026-12-08T04:30:12",
                           "message": "41 days, 3 activities"}}

Usage:
  notes-sync                    sync every enabled source
  notes-sync --source garmin    sync one source (works even if disabled)
  notes-sync --login garmin     one-time interactive Garmin login
"""

import argparse
import csv
import io
import json
import os
import re
import subprocess
import sys
import tomllib
import traceback
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

CONFIG_PATH = Path(os.environ.get("NOTES_SYNC_CONFIG", "~/wiki/wiki.toml")).expanduser()
STATE_DIR = Path("~/.local/share/notes-sync").expanduser()

KG_TO_LB = 2.20462
M_TO_MI = 1 / 1609.344
M_TO_FT = 3.28084


def load_config(path):
    try:
        full = tomllib.loads(Path(path).expanduser().read_text())
    except FileNotFoundError:
        return {}
    config = full.get("sync", {})
    # timew hours default to the goals the taskwarrior hook tags with
    timew = config.get("timew")
    if timew is not None and "goal_tags" not in timew and full.get("goals"):
        timew["goal_tags"] = sorted(set(full["goals"].values()))
    if "cycle" in full:
        config["cycle"] = full["cycle"]
    return config


def read_json(path, default):
    try:
        return json.loads(path.read_text())
    except (FileNotFoundError, json.JSONDecodeError):
        return default


def write_json(path, data):
    """Write via a temp file and rename, so Neovim never sees a half file."""
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=1, sort_keys=True, default=str) + "\n")
    tmp.replace(path)


def run(*cmd, cwd=None):
    # stdin closed: a tool that wants to ask something fails instead of hanging
    return subprocess.run(cmd, cwd=cwd, check=True, capture_output=True, text=True,
                          stdin=subprocess.DEVNULL).stdout


def days_ago(n):
    return date.today() - timedelta(days=n)


def local_day(utc_stamp):
    """Taskwarrior/timewarrior stamp 20261207T150000Z -> local datetime."""
    dt = datetime.strptime(utc_stamp, "%Y%m%dT%H%M%SZ").replace(tzinfo=timezone.utc)
    return dt.astimezone()


def garmin_client(login=False):
    from garminconnect import Garmin

    tokens = STATE_DIR / "garmin"
    if login:
        import getpass

        email = input("Garmin email: ").strip()
        password = getpass.getpass("Garmin password: ")
        # the length only, so a stray pasted space or newline shows up
        print(f"(read {len(password)} characters)")
        client = Garmin(email, password, prompt_mfa=lambda: input("MFA code: "))
    else:
        client = Garmin()
    try:
        client.login(tokenstore=str(tokens))
    except Exception as e:
        if login:
            raise
        raise RuntimeError(f"{e} (run: notes-sync --login garmin)") from e
    return client, tokens


def sync_garmin(cfg, data_dir):
    keep = cfg.get("keep_days", 400)
    client, tokens = garmin_client()
    daily_path = data_dir / "garmin_daily.json"
    acts_path = data_dir / "garmin_activities.json"
    daily = read_json(daily_path, {})

    # Incremental: refetch the last 3 days (Garmin revises them), else backfill.
    start = days_ago(keep)
    if daily:
        start = max(start, date.fromisoformat(max(daily)) - timedelta(days=3))
    end = date.today()

    day = start
    while day <= end:
        d = day.isoformat()
        row = daily.get(d, {})
        sleep = (client.get_sleep_data(d) or {}).get("dailySleepDTO") or {}
        if sleep.get("sleepTimeSeconds"):
            row["sleep_hours"] = round(sleep["sleepTimeSeconds"] / 3600, 2)
        score = ((sleep.get("sleepScores") or {}).get("overall") or {}).get("value")
        if score is not None:
            row["sleep_score"] = score
        summary = client.get_user_summary(d) or {}
        for src, dst in [
            ("restingHeartRate", "resting_hr"),
            ("totalSteps", "steps"),
            ("bodyBatteryHighestValue", "body_battery_high"),
            ("bodyBatteryLowestValue", "body_battery_low"),
        ]:
            if summary.get(src) is not None:
                row[dst] = summary[src]
        hrv = ((client.get_hrv_data(d) or {}).get("hrvSummary")) or {}
        if hrv.get("status"):
            row["hrv_status"] = hrv["status"]
        if hrv.get("lastNightAvg") is not None:
            row["hrv_avg"] = hrv["lastNightAvg"]
        if row:
            daily[d] = row
        day += timedelta(days=1)

    # Weight comes as one range call; Garmin reports grams.
    body = client.get_body_composition(start.isoformat(), end.isoformat()) or {}
    for w in body.get("dateWeightList") or []:
        if w.get("weight") and w.get("calendarDate"):
            daily.setdefault(w["calendarDate"], {})["weight_lb"] = round(
                w["weight"] / 1000 * KG_TO_LB, 1
            )

    # Activities: replace everything from `start` on, keep older ones.
    acts = [a for a in read_json(acts_path, []) if a["date"] < start.isoformat()]
    new = client.get_activities_by_date(start.isoformat(), end.isoformat(), sortorder="asc")
    for a in new or []:
        stamp = a.get("startTimeLocal", "")
        acts.append(
            {
                "id": a.get("activityId"),
                "date": stamp[:10],
                "start": stamp[:16],
                "type": (a.get("activityType") or {}).get("typeKey", "other"),
                "name": a.get("activityName"),
                "duration_min": round((a.get("duration") or 0) / 60, 1),
                "distance_mi": round((a.get("distance") or 0) * M_TO_MI, 2),
                "elevation_ft": round((a.get("elevationGain") or 0) * M_TO_FT),
                "avg_hr": a.get("averageHR"),
                "calories": a.get("calories"),
                "lat": a.get("startLatitude"),
                "lon": a.get("startLongitude"),
            }
        )

    cutoff = days_ago(keep).isoformat()
    daily = {d: v for d, v in daily.items() if d >= cutoff}
    acts = sorted((a for a in acts if a["date"] >= cutoff), key=lambda a: a["start"])
    write_json(daily_path, daily)
    write_json(acts_path, acts)
    client.client.dump(str(tokens))
    return f"{(end - start).days + 1} days refreshed, {len(new or [])} activities"


def sync_timew(cfg, data_dir):
    # timew offers to create its database interactively; never do that here
    db = os.environ.get("TIMEWARRIORDB")
    candidates = [db] if db else ["~/.timewarrior", "~/.local/share/timewarrior"]
    if not any(Path(c).expanduser().is_dir() for c in candidates):
        raise RuntimeError("no timewarrior database yet (run timew once to create it)")
    since = days_ago(cfg.get("keep_days", 400)).isoformat()
    goals = set(cfg.get("goal_tags", []))
    intervals = json.loads(run("timew", "export", "from", since) or "[]")
    hours = {}
    now = datetime.now().astimezone()
    for iv in intervals:
        start = local_day(iv["start"])
        end = local_day(iv["end"]) if "end" in iv else now
        tags = [t for t in iv.get("tags", []) if not goals or t in goals]
        if not tags:
            continue
        # Split intervals that cross midnight so each day gets its share.
        while start < end:
            midnight = (start + timedelta(days=1)).replace(hour=0, minute=0, second=0)
            chunk_end = min(end, midnight)
            day = hours.setdefault(start.date().isoformat(), {})
            for tag in tags:
                day[tag] = day.get(tag, 0) + (chunk_end - start).total_seconds() / 3600
            start = chunk_end
    hours = {d: {t: round(h, 2) for t, h in tags.items()} for d, tags in hours.items()}
    write_json(data_dir / "timew.json", hours)
    return f"{len(intervals)} intervals over {len(hours)} days"


def sync_task(cfg, data_dir):
    since = days_ago(cfg.get("keep_days", 400)).isoformat()
    highlight = cfg.get("highlight", [])
    out = run("task", "rc.verbose=nothing", "rc.json.array=on",
              "status:completed", f"end.after:{since}", "export")
    days = {}
    for t in json.loads(out or "[]"):
        d = local_day(t["end"]).date().isoformat()
        day = days.setdefault(d, {"done": 0, "highlight": {}, "projects": {}, "titles": []})
        day["done"] += 1
        project = t.get("project", "")
        if project:
            day["projects"][project] = day["projects"].get(project, 0) + 1
        for h in highlight:
            if project == h or project.startswith(h + "."):
                day["highlight"][h] = day["highlight"].get(h, 0) + 1
        day["titles"].append(t["description"])
    write_json(data_dir / "tasks.json", days)
    return f"{sum(d['done'] for d in days.values())} completed tasks"


def simplefin_login():
    import base64
    import getpass

    import requests

    # the setup token is a base64 claim URL; claiming it returns the access URL once
    token = getpass.getpass("SimpleFIN setup token: ").strip()
    r = requests.post(base64.b64decode(token).decode(), timeout=30)
    r.raise_for_status()
    folder = STATE_DIR / "simplefin"
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    folder.chmod(0o700)
    fd = os.open(folder / "access_url", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    os.write(fd, r.text.strip().encode())
    os.close(fd)
    return folder


def sync_simplefin(cfg, data_dir):
    import requests

    try:
        url = (STATE_DIR / "simplefin" / "access_url").read_text().strip()
    except FileNotFoundError:
        raise RuntimeError("no access URL (run: notes-sync --login simplefin)")
    start = datetime.now() - timedelta(days=cfg.get("days", 40))
    r = requests.get(url.rstrip("/") + "/accounts",
                     params={"start-date": int(start.timestamp())}, timeout=120)
    r.raise_for_status()
    body = r.json()
    write_json(data_dir / "simplefin.json", body)
    message = f"{len(body.get('accounts', []))} accounts"
    if body.get("errors"):
        message += "; " + "; ".join(map(str, body["errors"]))
    if cfg.get("import"):
        message += f", {import_by_code(cfg)} new transactions imported"
    return message


def import_by_code(cfg):
    """Append transactions from rules/simplefin/*.rules whose code isn't in the
    journal yet. hledger's own import dedups by date, which skips transactions
    that post late with an earlier date; codes don't have that problem."""
    ledger = Path(cfg.get("journal") or os.environ["LEDGER_FILE"]).expanduser()
    seen = set(run("hledger", "-f", str(ledger), "codes").split())
    added = 0
    for rules in sorted((ledger.parent / "rules" / "simplefin").glob("*.rules")):
        printed = run("hledger", "-f", str(rules), "print")
        for block in printed.strip().split("\n\n"):
            m = re.match(r"(\d{4})-\d\d-\d\d \(([^)]+)\)", block)
            if not m or m.group(2) in seen:
                continue
            year = ledger.parent / f"{m.group(1)}.journal"
            if not year.exists():
                year.write_text(f"; {m.group(1)} transactions\n")
                with open(ledger, "a") as f:
                    f.write(f"include {m.group(1)}.journal\n")
            with open(year, "a") as f:
                f.write("\n" + block + "\n")
            seen.add(m.group(2))
            added += 1
    if added:
        run("hledger", "-f", str(ledger), "check")
    return added


def hledger_csv(journal, *args, period="-M"):
    out = run("hledger", "-f", journal, "balance", *args,
              period, "--layout", "tidy", "-O", "csv")
    return list(csv.DictReader(io.StringIO(out)))


def sync_hledger(cfg, data_dir):
    journal = cfg.get("journal") or os.environ.get("LEDGER_FILE")
    if not journal:
        raise RuntimeError("no journal: set [hledger] journal or $LEDGER_FILE")
    journal = str(Path(journal).expanduser())
    flow = ["^income", "^expenses", *[f"not:{a}" for a in cfg.get("exclude", [])]]
    months = {}
    for row in hledger_csv(journal, *flow, "--depth", "1"):
        # income is negative in double-entry; flip it so both are positive
        value = abs(float(row["value"] or 0))
        months.setdefault(row["period"], {"income": 0, "expenses": 0})[row["account"]] = value
    weeks = {}
    for row in hledger_csv(journal, *flow, "--depth", "1", period="-W"):
        value = abs(float(row["value"] or 0))
        weeks.setdefault(row["start_date"], {"income": 0, "expenses": 0})[row["account"]] = value
    networth = {}
    for row in hledger_csv(journal, "^assets", "^liabilities", "--depth", "1", "-H"):
        networth[row["period"]] = networth.get(row["period"], 0) + float(row["value"] or 0)
    balances = {}
    accounts = cfg.get("accounts", [])
    if accounts:
        for row in hledger_csv(journal, *[f"^{a}$" for a in accounts], "-H"):
            balances.setdefault(row["period"], {})[row["account"]] = float(row["value"] or 0)
    write_json(data_dir / "hledger.json",
               {"months": months, "weeks": weeks, "balances": balances, "networth": networth})
    return f"{len(months)} months"


def sync_git(cfg, data_dir):
    since = days_ago(cfg.get("keep_days", 400)).isoformat()
    days = {}
    for name, path in cfg.get("repos", {}).items():
        path = Path(path).expanduser()
        # several --author flags match any of them
        authors = cfg.get("authors") or [run("git", "config", "user.email", cwd=path).strip()]
        out = run("git", "log", "--all", f"--since={since}",
                  *[f"--author={a}" for a in authors],
                  "--format=%ad", "--date=short", cwd=path)
        for d in out.split():
            row = days.setdefault(d, {})
            row[name] = row.get(name, 0) + 1
    write_json(data_dir / "git.json", days)

    posts = []
    if cfg.get("posts"):
        repo = Path(cfg["posts"]["repo"]).expanduser()
        # A post is "published" the day its file was first added.
        out = run("git", "log", "--diff-filter=A", "--format=@%ad", "--date=short",
                  "--name-only", "--", cfg["posts"]["dir"], cwd=repo)
        d = None
        for line in out.splitlines():
            if line.startswith("@"):
                d = line[1:]
            elif line.strip() and not Path(line).name.startswith("_"):
                posts.append({"date": d, "path": line})
        posts.sort(key=lambda p: p["date"])
        write_json(data_dir / "posts.json", posts)
    return f"{sum(sum(r.values()) for r in days.values())} commits, {len(posts)} posts"


def sync_gh(cfg, data_dir):
    path = data_dir / "gh_stars.json"
    stars = read_json(path, {})
    today = {}
    for repo in cfg.get("repos", []):
        today[repo] = int(run("gh", "api", f"repos/{repo}", "--jq", ".stargazers_count"))
    stars[date.today().isoformat()] = today
    write_json(path, stars)
    return ", ".join(f"{r} {n}" for r, n in today.items())


def sync_calendar(cfg, data_dir):
    # khal prints one JSON list per day, starting today
    days = cfg.get("days", 14)
    fields = ["title", "start-time", "end-time", "all-day", "location", "calendar"]
    out = run("khal", "list", "--day-format", "", *[a for f in fields for a in ("--json", f)],
              "today", f"{days}d")
    skip = set(cfg.get("exclude", []))  # e.g. a calendar of planned time blocks
    events = {}
    for i, line in enumerate(out.splitlines()):
        day = (date.today() + timedelta(days=i)).isoformat()
        for e in json.loads(line or "[]"):
            if e["calendar"] in skip:
                continue
            events.setdefault(day, []).append({
                "title": e["title"], "start": e["start-time"], "end": e["end-time"],
                "all_day": e["all-day"] == "True", "location": e["location"],
                "calendar": e["calendar"]})
    write_json(data_dir / "calendar.json", events)
    return f"{sum(map(len, events.values()))} events in the next {days} days"


def sync_anki(cfg, data_dir):
    import sqlite3

    import shutil
    import tempfile

    # read a copy: SQLite can't open Anki's WAL database read-only once Anki
    # has closed, and a copy never touches the real one. revlog ids are
    # millisecond timestamps, time is milliseconds spent on the card
    path = Path(cfg["collection"]).expanduser()
    tmp = Path(tempfile.mkdtemp())
    for suffix in ("", "-wal"):
        if Path(f"{path}{suffix}").exists():
            shutil.copy(f"{path}{suffix}", tmp / f"collection.anki2{suffix}")
    con = sqlite3.connect(tmp / "collection.anki2")
    since = int(datetime.combine(days_ago(cfg.get("keep_days", 400)), datetime.min.time()).timestamp() * 1000)
    days = {}
    # type 4 and 5 are reschedules and manual changes, not reviews
    for rid, ms, kind in con.execute("select id, time, type from revlog where id > ? and type < 4", (since,)):
        d = datetime.fromtimestamp(rid / 1000).date().isoformat()
        day = days.setdefault(d, {"reviews": 0, "new": 0, "minutes": 0.0})
        day["reviews"] += 1
        day["new"] += kind == 0
        day["minutes"] += ms / 60000
    con.close()
    shutil.rmtree(tmp)
    days = {d: {**v, "minutes": round(v["minutes"], 1)} for d, v in days.items()}
    write_json(data_dir / "anki.json", days)
    return f"{sum(v['reviews'] for v in days.values())} reviews over {len(days)} days"


def km(lat1, lon1, lat2, lon2):
    from math import asin, cos, radians, sin, sqrt

    a = sin(radians(lat2 - lat1) / 2) ** 2 + cos(radians(lat1)) * cos(radians(lat2)) * sin(radians(lon2 - lon1) / 2) ** 2
    return 12742 * asin(sqrt(a))


def sync_wiki(cfg, data_dir):
    import collections

    import yaml

    wiki = Path(cfg.get("path", "~/wiki")).expanduser()
    radius = cfg.get("radius_km", 2)

    def notes(pattern):
        for path in sorted(wiki.glob(pattern)):
            if path.name == "index.md":
                continue
            text, fm = path.read_text(), {}
            if text.startswith("---\n"):
                try:
                    fm = yaml.safe_load(text[4:text.find("\n---", 4)]) or {}
                except yaml.YAMLError:
                    pass
            # dates become strings so the JSON stays plain
            yield path.relative_to(wiki).with_suffix("").as_posix(), {
                k: v.isoformat() if hasattr(v, "isoformat") else v for k, v in fm.items()}

    out = {kind: dict(notes(pattern)) for kind, pattern in
           (("people", "people/*.md"), ("places", "places/*.md"), ("media", "media/*/*.md"))}

    # every daily note that links an entity counts as seeing it that day
    links = collections.defaultdict(set)
    for path in (wiki / "notes" / "daily").glob("????-??-??.md"):
        for target in re.findall(r"\[\[((?:people|places|media)/[^\]|#]+)", path.read_text()):
            links[target.strip()].add(path.stem)
    for kind in out:
        for key, e in out[kind].items():
            e["linked"] = sorted(links.get(key, ()))

    # an activity that starts near a place's location is a visit; frequent
    # starts near no place become suggestions
    # a place's own radius_km wins, e.g. 0.3 for a gym in town
    located = {k: (*e["location"], e.get("radius_km") or radius) for k, e in out["places"].items()
               if isinstance(e.get("location"), list) and len(e["location"]) == 2}
    visits, clusters = collections.defaultdict(set), []
    for a in read_json(data_dir / "garmin_activities.json", []):
        if a.get("lat") is None:
            continue
        hits = [k for k, (lat, lon, r) in located.items() if km(a["lat"], a["lon"], lat, lon) <= r]
        for k in hits:
            visits[k].add(a["date"])
        if hits:
            continue
        for c in clusters:
            if km(a["lat"], a["lon"], c["lat"], c["lon"]) <= radius:
                c["count"] += 1
                c["last"] = max(c["last"], a["date"])
                c["types"][a["type"]] += 1
                break
        else:
            clusters.append({"lat": a["lat"], "lon": a["lon"], "count": 1, "last": a["date"],
                             "types": collections.Counter({a["type"]: 1})})
    for k, e in out["places"].items():
        e["visits"] = sorted(visits.get(k, ()))
    out["place_suggestions"] = sorted(
        ({**c, "lat": round(c["lat"], 4), "lon": round(c["lon"], 4), "types": dict(c["types"])}
         for c in clusters if c["count"] >= cfg.get("suggest_after", 5)),
        key=lambda c: -c["count"])
    write_json(data_dir / "wiki.json", out)
    return (f"{len(out['people'])} people, {len(out['places'])} places, {len(out['media'])} media, "
            f"{len(out['place_suggestions'])} place suggestions")


def sync_cards(cfg, data_dir):
    import hashlib
    import urllib.error
    import urllib.request

    # "CARD: question :: answer #tag" lines become Basic notes; [sync.cards.forms.NAME]
    # adds "NAME: field | field | ... #tag" lines for other note types. They go
    # to Anki through AnkiConnect; sent ones are remembered here, notes stay as is
    forms = {"CARD": {"note_type": cfg.get("note_type", "Basic"), "fields": ["Front", "Back"], "sep": "::"}}
    forms.update(cfg.get("forms", {}))
    line_re = re.compile(rf"\b({'|'.join(map(re.escape, forms))}):\s*(.+)$")
    wiki = Path(cfg.get("wiki", "~/wiki")).expanduser()
    sent_path = data_dir / "cards_sent.json"
    sent = read_json(sent_path, {})
    todo = []
    for pattern in cfg.get("paths", ["notes/daily/????-??-??.md"]):
        for path in sorted(wiki.glob(pattern)):
            for line in path.read_text().splitlines():
                m = line_re.search(line)
                if not m:
                    continue
                form, body, tags = forms[m.group(1)], m.group(2), []
                while (t := re.search(r"\s+#([\w:-]+)$", body)):
                    tags.insert(0, t.group(1))
                    body = body[:t.start()]
                values = [v.strip() for v in body.split(form.get("sep", "|"))]
                if len(values) < 2 or not values[0]:
                    continue
                key = hashlib.sha1(f"{m.group(1)}:{body}".encode()).hexdigest()[:12]
                if key not in sent:
                    todo.append((key, path.stem, form, dict(zip(form["fields"], values)), tags))
    if not todo:
        return "no new cards"

    def ankiconnect(action, **params):
        body = json.dumps({"action": action, "version": 6, "params": params}).encode()
        reply = json.load(urllib.request.urlopen("http://localhost:8765", body, timeout=5))
        if reply["error"]:
            raise RuntimeError(reply["error"])
        return reply["result"]

    try:
        ankiconnect("version")
    except (urllib.error.URLError, OSError):
        return f"{len(todo)} cards waiting; Anki isn't open"
    added = 0
    for key, day, form, fields, tags in todo:
        try:
            note = ankiconnect("addNote", note={
                "deckName": form.get("deck", cfg.get("deck", "Default")), "modelName": form["note_type"],
                "fields": fields, "tags": tags + form.get("tags", cfg.get("tags", [])) + [f"from::{day}"]})
            # some card types belong in another deck, e.g. re-solve cards
            for template, deck in form.get("card_decks", {}).items():
                cards = ankiconnect("findCards", query=f'nid:{note} "card:{template}"')
                if cards:
                    ankiconnect("changeDeck", cards=cards, deck=deck)
            sent[key] = day
            added += 1
        except RuntimeError as e:
            if "duplicate" not in str(e):
                raise
            sent[key] = day  # already in Anki
    write_json(sent_path, sent)
    return f"{added} cards added"


def sync_csv(cfg, data_dir):
    counts = {}
    for name, c in cfg.items():
        if not isinstance(c, dict):  # skip `enabled = ...`
            continue
        day = counts.setdefault(name, {})
        with open(Path(c["path"]).expanduser(), newline="") as f:
            for row in csv.DictReader(f):
                d = (row.get(c["date_column"]) or "").strip()[:10]
                if d:
                    day[d] = day.get(d, 0) + 1
    write_json(data_dir / "counts.json", counts)
    return ", ".join(f"{n} {sum(d.values())}" for n, d in counts.items())


def sync_cycle(cfg, data_dir):
    write_json(data_dir / "cycle.json", cfg)
    return f"cycle {cfg.get('number', '?')} from {cfg.get('start')}"


SOURCES = {
    "garmin": sync_garmin,
    "timew": sync_timew,
    "task": sync_task,
    "simplefin": sync_simplefin,
    "hledger": sync_hledger,
    "git": sync_git,
    "gh": sync_gh,
    "calendar": sync_calendar,
    "anki": sync_anki,
    "wiki": sync_wiki,
    "cards": sync_cards,
    "csv": sync_csv,
    "cycle": sync_cycle,
}


def main():
    p = argparse.ArgumentParser(prog="notes-sync", description="Pull personal data into ~/data for the wiki notes.")
    p.add_argument("--source", choices=SOURCES, help="sync only this source")
    p.add_argument("--login", choices=["garmin", "simplefin"], help="interactive first login")
    p.add_argument("--config", default=CONFIG_PATH, help="config file")
    p.add_argument("--data-dir", help="override data_dir (for testing)")
    p.add_argument("--debug", action="store_true",
                   help="show the Garmin library's log (no passwords or tokens)")
    args = p.parse_args()
    if args.debug:
        import logging
        logging.basicConfig(level=logging.DEBUG, format="%(name)s: %(message)s")

    if args.login:
        STATE_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
        STATE_DIR.chmod(0o700)
        if args.login == "garmin":
            garmin_client(login=True)
            print(f"Logged in; tokens saved in {STATE_DIR / 'garmin'}")
        else:
            print(f"Access URL saved in {simplefin_login()}")
        return 0

    config = load_config(args.config)
    data_dir = Path(args.data_dir or config.get("data_dir", "~/data")).expanduser()
    data_dir.mkdir(parents=True, exist_ok=True)
    status_path = data_dir / "last_sync.json"
    status = read_json(status_path, {})

    if not config:
        print(f"no [sync] config in {args.config}; nothing to sync")
    names = [args.source] if args.source else [
        n for n in SOURCES if n in config and config[n].get("enabled", True)
    ]
    failed = False
    with open(data_dir / "sync.log", "a") as log:
        for name in names:
            at = datetime.now().isoformat(timespec="seconds")
            try:
                message = SOURCES[name](config.get(name, {}), data_dir)
                status[name] = {"ok": True, "at": at, "message": message}
                log.write(f"{at} {name}: ok, {message}\n")
            except Exception as e:
                failed = True
                message = str(e).strip().splitlines()[-1] if str(e).strip() else repr(e)
                status[name] = {"ok": False, "at": at, "message": message}
                log.write(f"{at} {name}: FAILED {message}\n{traceback.format_exc()}")
            print(f"{name}: {'ok' if status[name]['ok'] else 'FAILED'}, {status[name]['message']}")
            log.flush()
    write_json(status_path, status)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
