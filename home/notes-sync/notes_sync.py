"""notes-sync: pull personal data into ~/data/*.json for the wiki notes.

Config is ~/wiki/wiki.toml (or $NOTES_SYNC_CONFIG): each [sync.<source>] table
that is present turns that source on; its comments explain the settings. Every
source runs on its own and reports to ~/data/last_sync.json and ~/data/sync.log.

Data files (dates are local YYYY-MM-DD, units imperial):
  garmin_daily.json      {date: {sleep_hours, sleep_score, weight_lb}}
  garmin_activities.json [{date, start, type, duration_min, distance_mi, elevation_ft, lat, lon}]
  timew.json             {date: {goal: hours}}
  tasks.json             {date: {done, projects: {project: n}}}
  hledger.json           {months|weeks: {period: {income, expenses}},
                          balances: {month: {account: amount}}, networth: {month: amount}}
  git.json, posts.json   {date: {repo: commits}}, [{date, path}]
  calendar.json          {date: [{title, start, all_day}]}   (today onward)
  anki.json              {date: {reviews, new, minutes}}
  wiki.json              {people|places|media: {path: {frontmatter…, linked: [dates],
                          visits: [dates]}}}   (visits: Garmin starts near a place)
  counts.json            {name: {date: rows}}
  cycle.json             the [cycle] table
  simplefin.json, cards_sent.json   raw bank data; Anki cards already sent

Usage: notes-sync [--source NAME] [--login garmin|simplefin] [--debug]
"""

import argparse
import collections
import csv
import hashlib
import io
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import tomllib
import traceback
import urllib.error
import urllib.request
from datetime import date, datetime, timedelta, timezone
from math import asin, cos, radians, sin, sqrt
from pathlib import Path

CONFIG_PATH = Path(os.environ.get("NOTES_SYNC_CONFIG", "~/wiki/wiki.toml")).expanduser()
WIKI = CONFIG_PATH.parent
STATE_DIR = Path("~/.local/share/notes-sync").expanduser()
SINCE = date.today() - timedelta(days=400)

KG_TO_LB = 2.20462
M_TO_MI = 1 / 1609.344
M_TO_FT = 3.28084


def load_config(path):
    try:
        full = tomllib.loads(Path(path).read_text())
    except FileNotFoundError:
        return {}
    config = full.get("sync", {})
    if "timew" in config:
        config["timew"]["goals"] = set(full.get("goals", {}).values())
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


def local_day(utc_stamp):
    """Taskwarrior/timewarrior stamp 20261207T150000Z -> local datetime."""
    dt = datetime.strptime(utc_stamp, "%Y%m%dT%H%M%SZ").replace(tzinfo=timezone.utc)
    return dt.astimezone()


def private_dir(name):
    folder = STATE_DIR / name
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    STATE_DIR.chmod(0o700)
    folder.chmod(0o700)
    return folder


def garmin_client(login=False):
    from garminconnect import Garmin

    tokens = private_dir("garmin")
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
        import requests

        # a slow Garmin surfaces as an auth error; only a real one needs a new login
        if isinstance(e.__cause__, requests.RequestException):
            raise RuntimeError(f"Garmin didn't answer ({type(e.__cause__).__name__}); try again later") from e
        raise RuntimeError(f"{e} (run: notes-sync --login garmin)") from e
    return client, tokens


def sync_garmin(cfg, data_dir):
    client, tokens = garmin_client()
    daily_path, acts_path = data_dir / "garmin_daily.json", data_dir / "garmin_activities.json"
    daily = read_json(daily_path, {})

    # Incremental: refetch the last 3 days (Garmin revises them), else backfill.
    start = SINCE
    if daily:
        start = max(start, date.fromisoformat(max(daily)) - timedelta(days=3))
    end = date.today()

    day = start
    while day <= end:
        d = day.isoformat()
        sleep = (client.get_sleep_data(d) or {}).get("dailySleepDTO") or {}
        row = daily.get(d, {})
        if sleep.get("sleepTimeSeconds"):
            row["sleep_hours"] = round(sleep["sleepTimeSeconds"] / 3600, 2)
        score = ((sleep.get("sleepScores") or {}).get("overall") or {}).get("value")
        if score is not None:
            row["sleep_score"] = score
        if row:
            daily[d] = row
        day += timedelta(days=1)

    # Weight comes as one range call; Garmin reports grams.
    body = client.get_body_composition(start.isoformat(), end.isoformat()) or {}
    for w in body.get("dateWeightList") or []:
        if w.get("weight") and w.get("calendarDate"):
            daily.setdefault(w["calendarDate"], {})["weight_lb"] = round(w["weight"] / 1000 * KG_TO_LB, 1)

    # Activities: replace everything from `start` on, keep older ones.
    acts = [a for a in read_json(acts_path, []) if a["date"] < start.isoformat()]
    new = client.get_activities_by_date(start.isoformat(), end.isoformat(), sortorder="asc") or []
    for a in new:
        stamp = a.get("startTimeLocal", "")
        acts.append({
            "date": stamp[:10],
            "start": stamp[:16],
            "type": (a.get("activityType") or {}).get("typeKey", "other"),
            "duration_min": round((a.get("duration") or 0) / 60, 1),
            "distance_mi": round((a.get("distance") or 0) * M_TO_MI, 2),
            "elevation_ft": round((a.get("elevationGain") or 0) * M_TO_FT),
            "lat": a.get("startLatitude"),
            "lon": a.get("startLongitude"),
        })

    cutoff = SINCE.isoformat()
    write_json(daily_path, {d: v for d, v in daily.items() if d >= cutoff})
    write_json(acts_path, sorted((a for a in acts if a["date"] >= cutoff), key=lambda a: a["start"]))
    client.client.dump(str(tokens))
    return f"{(end - start).days + 1} days refreshed, {len(new)} activities"


def sync_timew(cfg, data_dir):
    # timew offers to create its database interactively; never do that here
    db = os.environ.get("TIMEWARRIORDB")
    if not any(Path(c).expanduser().is_dir() for c in ([db] if db else ["~/.timewarrior", "~/.local/share/timewarrior"])):
        raise RuntimeError("no timewarrior database yet (run timew once to create it)")
    goals = cfg.get("goals")
    intervals = json.loads(run("timew", "export", "from", SINCE.isoformat()) or "[]")
    hours = collections.defaultdict(lambda: collections.defaultdict(float))
    now = datetime.now().astimezone()
    for iv in intervals:
        start = local_day(iv["start"])
        end = local_day(iv["end"]) if "end" in iv else now
        # the taskwarrior hook also tags project and description; count goals only
        tags = [t for t in iv.get("tags", []) if not goals or t in goals]
        # split intervals that cross midnight so each day gets its share
        while tags and start < end:
            chunk_end = min(end, (start + timedelta(days=1)).replace(hour=0, minute=0, second=0))
            for tag in tags:
                hours[start.date().isoformat()][tag] += (chunk_end - start).total_seconds() / 3600
            start = chunk_end
    write_json(data_dir / "timew.json", {d: {t: round(h, 2) for t, h in v.items()} for d, v in hours.items()})
    return f"{len(intervals)} intervals over {len(hours)} days"


def sync_task(cfg, data_dir):
    out = run("task", "rc.verbose=nothing", "rc.json.array=on",
              "status:completed", f"end.after:{SINCE}", "export")
    days = {}
    for t in json.loads(out or "[]"):
        day = days.setdefault(local_day(t["end"]).date().isoformat(), {"done": 0, "projects": {}})
        day["done"] += 1
        if project := t.get("project"):
            day["projects"][project] = day["projects"].get(project, 0) + 1
    write_json(data_dir / "tasks.json", days)
    return f"{sum(d['done'] for d in days.values())} completed tasks"


def ledger_path():
    return Path(os.environ.get("LEDGER_FILE") or WIKI / "finances" / "ledger.journal").expanduser()


def simplefin_login():
    import base64
    import getpass

    import requests

    # the setup token is a base64 claim URL; claiming it returns the access URL once
    token = getpass.getpass("SimpleFIN setup token: ").strip()
    r = requests.post(base64.b64decode(token).decode(), timeout=30)
    r.raise_for_status()
    folder = private_dir("simplefin")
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
    r = requests.get(url.rstrip("/") + "/accounts", params={"start-date": int(start.timestamp())}, timeout=120)
    r.raise_for_status()
    body = r.json()
    write_json(data_dir / "simplefin.json", body)
    message = f"{len(body.get('accounts', []))} accounts"
    if body.get("errors"):
        message += "; " + "; ".join(map(str, body["errors"]))
    return message + f", {import_by_code()} new transactions imported"


def import_by_code():
    """Append transactions from rules/simplefin/*.rules whose code isn't in the
    journal yet. hledger's own import dedups by date, which skips transactions
    that post late with an earlier date; codes don't have that problem."""
    ledger = ledger_path()
    seen = set(run("hledger", "-f", str(ledger), "codes").split())
    added = 0
    for rules in sorted((ledger.parent / "rules" / "simplefin").glob("*.rules")):
        for block in run("hledger", "-f", str(rules), "print").strip().split("\n\n"):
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


def sync_hledger(cfg, data_dir):
    journal = str(ledger_path())

    def balance(*args):
        out = run("hledger", "-f", journal, "balance", *args, "--layout", "tidy", "-O", "csv")
        return list(csv.DictReader(io.StringIO(out)))

    out = {"months": {}, "weeks": {}, "balances": {}, "networth": {}}
    flow = ["^income", "^expenses", "--depth", "1", *[f"not:{a}" for a in cfg.get("exclude", [])]]
    for key, period, column in (("months", "-M", "period"), ("weeks", "-W", "start_date")):
        for row in balance(*flow, period):
            # income is negative in double-entry; flip it so both are positive
            out[key].setdefault(row[column], {"income": 0, "expenses": 0})[row["account"]] = abs(float(row["value"] or 0))
    for row in balance("^assets", "^liabilities", "--depth", "1", "-M", "-H"):
        out["networth"][row["period"]] = out["networth"].get(row["period"], 0) + float(row["value"] or 0)
    if accounts := cfg.get("accounts"):
        for row in balance(*[f"^{a}$" for a in accounts], "-M", "-H"):
            out["balances"].setdefault(row["period"], {})[row["account"]] = float(row["value"] or 0)
    write_json(data_dir / "hledger.json", out)
    return f"{len(out['months'])} months"


def sync_git(cfg, data_dir):
    days = collections.defaultdict(lambda: collections.defaultdict(int))
    for name, path in cfg.get("repos", {}).items():
        path = Path(path).expanduser()
        # several --author flags match any of them
        authors = cfg.get("authors") or [run("git", "config", "user.email", cwd=path).strip()]
        out = run("git", "log", "--all", f"--since={SINCE}", *[f"--author={a}" for a in authors],
                  "--format=%ad", "--date=short", cwd=path)
        for d in out.split():
            days[d][name] += 1
    write_json(data_dir / "git.json", days)

    posts = []
    if p := cfg.get("posts"):
        # a post is published the day its file was first added
        out = run("git", "log", "--diff-filter=A", "--format=@%ad", "--date=short", "--name-only",
                  "--", p["dir"], cwd=Path(p["repo"]).expanduser())
        d = None
        for line in out.splitlines():
            if line.startswith("@"):
                d = line[1:]
            elif line.strip() and not Path(line).name.startswith("_"):
                posts.append({"date": d, "path": line})
        write_json(data_dir / "posts.json", sorted(posts, key=lambda p: p["date"]))
    return f"{sum(sum(r.values()) for r in days.values())} commits, {len(posts)} posts"


def sync_calendar(cfg, data_dir):
    # khal prints one JSON list per day, starting today
    days = cfg.get("days", 14)
    out = run("khal", "list", "--day-format", "", "--json", "title", "--json", "start-time",
              "--json", "all-day", "--json", "calendar", "today", f"{days}d")
    skip = set(cfg.get("exclude", []))
    events = {}
    for i, line in enumerate(out.splitlines()):
        day = (date.today() + timedelta(days=i)).isoformat()
        for e in json.loads(line or "[]"):
            if e["calendar"] not in skip:
                events.setdefault(day, []).append(
                    {"title": e["title"], "start": e["start-time"], "all_day": e["all-day"] == "True"})
    write_json(data_dir / "calendar.json", events)
    return f"{sum(map(len, events.values()))} events in the next {days} days"


def sync_anki(cfg, data_dir):
    # read a copy: SQLite can't open Anki's WAL database read-only once Anki has
    # closed, and a copy never touches the real one
    path = Path(cfg["collection"]).expanduser()
    days = {}
    with tempfile.TemporaryDirectory() as tmp:
        for suffix in ("", "-wal"):
            if Path(f"{path}{suffix}").exists():
                shutil.copy(f"{path}{suffix}", f"{tmp}/c.anki2{suffix}")
        con = sqlite3.connect(f"{tmp}/c.anki2")
        since = int(datetime.combine(SINCE, datetime.min.time()).timestamp() * 1000)
        # revlog ids are ms timestamps; types 4 and 5 are reschedules, not reviews
        for rid, ms, kind in con.execute("select id, time, type from revlog where id > ? and type < 4", (since,)):
            day = days.setdefault(datetime.fromtimestamp(rid / 1000).date().isoformat(),
                                  {"reviews": 0, "new": 0, "minutes": 0.0})
            day["reviews"] += 1
            day["new"] += kind == 0
            day["minutes"] += ms / 60000
        con.close()
    write_json(data_dir / "anki.json", {d: {**v, "minutes": round(v["minutes"], 1)} for d, v in days.items()})
    return f"{sum(v['reviews'] for v in days.values())} reviews over {len(days)} days"


def km(lat1, lon1, lat2, lon2):
    a = sin(radians(lat2 - lat1) / 2) ** 2 + cos(radians(lat1)) * cos(radians(lat2)) * sin(radians(lon2 - lon1) / 2) ** 2
    return 12742 * asin(sqrt(a))


def sync_wiki(cfg, data_dir):
    import yaml

    def notes(pattern):
        for path in sorted(WIKI.glob(pattern)):
            text, fm = path.read_text(), {}
            if path.name != "index.md" and text.startswith("---\n"):
                try:
                    fm = yaml.safe_load(text[4:text.find("\n---", 4)]) or {}
                except yaml.YAMLError:
                    pass
                yield path.relative_to(WIKI).with_suffix("").as_posix(), {
                    k: v.isoformat() if hasattr(v, "isoformat") else v for k, v in fm.items()}

    out = {kind: dict(notes(pattern)) for kind, pattern in
           (("people", "people/*.md"), ("places", "places/*.md"), ("media", "media/*/*.md"))}

    # a daily note that links an entity counts as seeing it that day
    links = collections.defaultdict(set)
    for path in (WIKI / "notes" / "daily").glob("????-??-??.md"):
        for target in re.findall(r"\[\[((?:people|places|media)/[^\]|#]+)", path.read_text()):
            links[target.strip()].add(path.stem)
    for kind in out:
        for key, e in out[kind].items():
            e["linked"] = sorted(links.get(key, ()))

    # an activity that starts near a place is a visit (a place's radius_km wins)
    radius = cfg.get("radius_km", 2)
    acts = read_json(data_dir / "garmin_activities.json", [])
    for e in out["places"].values():
        loc = e.get("location")
        e["visits"] = sorted({a["date"] for a in acts if a.get("lat") is not None and isinstance(loc, list)
                              and len(loc) == 2 and km(a["lat"], a["lon"], *loc) <= (e.get("radius_km") or radius)})
    write_json(data_dir / "wiki.json", out)
    return f"{len(out['people'])} people, {len(out['places'])} places, {len(out['media'])} media"


def ankiconnect(action, **params):
    body = json.dumps({"action": action, "version": 6, "params": params}).encode()
    reply = json.load(urllib.request.urlopen("http://localhost:8765", body, timeout=5))
    if reply["error"]:
        raise RuntimeError(reply["error"])
    return reply["result"]


def sync_cards(cfg, data_dir):
    # "CARD: question :: answer #tag" lines become Basic notes; [sync.cards.forms.NAME]
    # adds "NAME: field | field … #tag" lines for other note types. Sent lines are
    # remembered in cards_sent.json, so the notes themselves are never changed.
    forms = {"CARD": {"note_type": "Basic", "fields": ["Front", "Back"], "sep": "::"}, **cfg.get("forms", {})}
    line_re = re.compile(rf"\b({'|'.join(map(re.escape, forms))}):\s*(.+)$")
    sent_path = data_dir / "cards_sent.json"
    sent = read_json(sent_path, {})
    todo = []
    for pattern in cfg.get("paths", ["notes/daily/????-??-??.md"]):
        for path in sorted(WIKI.glob(pattern)):
            for line in path.read_text().splitlines():
                if not (m := line_re.search(line)):
                    continue
                form, body, tags = forms[m.group(1)], m.group(2), []
                while t := re.search(r"\s+#([\w:-]+)$", body):
                    tags.insert(0, t.group(1))
                    body = body[:t.start()]
                values = [v.strip() for v in body.split(form.get("sep", "|"))]
                key = hashlib.sha1(f"{m.group(1)}:{body}".encode()).hexdigest()[:12]
                if len(values) >= 2 and values[0] and key not in sent:
                    todo.append((key, path.stem, form, dict(zip(form["fields"], values)), tags))
    if not todo:
        return "no new cards"
    try:
        ankiconnect("version")
    except (urllib.error.URLError, OSError):
        return f"{len(todo)} cards waiting; Anki isn't open"
    added = 0
    for key, day, form, fields, tags in todo:
        try:
            note = ankiconnect("addNote", note={
                "deckName": cfg.get("deck", "Default"), "modelName": form["note_type"], "fields": fields,
                "tags": tags + form.get("tags", cfg.get("tags", [])) + [f"from::{day}"]})
            # some card types belong in another deck, e.g. re-solve cards
            for template, deck in form.get("card_decks", {}).items():
                if cards := ankiconnect("findCards", query=f'nid:{note} "card:{template}"'):
                    ankiconnect("changeDeck", cards=cards, deck=deck)
            added += 1
        except RuntimeError as e:
            if "duplicate" not in str(e):
                raise
        sent[key] = day
    write_json(sent_path, sent)
    return f"{added} cards added"


def sync_csv(cfg, data_dir):
    counts = {}
    for name, c in cfg.items():
        day = counts.setdefault(name, {})
        with open(Path(c["path"]).expanduser(), newline="") as f:
            for row in csv.DictReader(f):
                if d := (row.get(c["date_column"]) or "").strip()[:10]:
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
    "simplefin": sync_simplefin,  # before hledger, so its numbers include new transactions
    "hledger": sync_hledger,
    "git": sync_git,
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
    p.add_argument("--config", type=Path, default=CONFIG_PATH, help="config file")
    p.add_argument("--data-dir", type=Path, default=Path("~/data").expanduser(), help="for testing")
    p.add_argument("--debug", action="store_true", help="show the Garmin library's log (no passwords or tokens)")
    args = p.parse_args()
    if args.debug:
        import logging

        logging.basicConfig(level=logging.DEBUG, format="%(name)s: %(message)s")
    if args.login:
        if args.login == "garmin":
            garmin_client(login=True)
            print(f"Logged in; tokens saved in {STATE_DIR / 'garmin'}")
        else:
            print(f"Access URL saved in {simplefin_login()}")
        return 0

    global WIKI
    WIKI = args.config.parent
    config = load_config(args.config)
    if not config:
        print(f"no [sync] config in {args.config}; nothing to sync")
    args.data_dir.mkdir(parents=True, exist_ok=True)
    status_path = args.data_dir / "last_sync.json"
    status = read_json(status_path, {})
    failed = False
    with open(args.data_dir / "sync.log", "a") as log:
        for name in [args.source] if args.source else [n for n in SOURCES if n in config]:
            at = datetime.now().isoformat(timespec="seconds")
            try:
                message = SOURCES[name](config.get(name, {}), args.data_dir)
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
