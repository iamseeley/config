#!/usr/bin/env python3
"""taskwarrior on-modify hook: `task start`/`task stop` drive timewarrior.

Replaces timewarrior's stock hook so timew tags stay a small vocabulary:
each interval is tagged with the task's goal and project, and the task
description goes in an annotation instead of becoming a tag.

The goal is the task's `goal` attribute if set, otherwise it is looked up
from the project's top-level area in the [goals] table of ~/wiki/wiki.toml
(or $WIKI_CONFIG), e.g.

  [goals]
  default = "admin"     # areas not listed
  study = "deep"        # study.math, study.music, ...
"""

import json
import os
import subprocess
import sys
import tomllib
from pathlib import Path

TIMEW = "timew"  # Nix replaces this with the store path


def goals():
    path = Path(os.environ.get("WIKI_CONFIG", "~/wiki/wiki.toml")).expanduser()
    try:
        return tomllib.loads(path.read_text()).get("goals", {})
    except (OSError, tomllib.TOMLDecodeError):
        return {}


def tags(task):
    project = task.get("project", "")
    mapping = goals()
    goal = task.get("goal") or mapping.get(project.split(".")[0]) or mapping.get("default")
    return [t for t in (goal, project) if t]


def timew(*args):
    subprocess.call([TIMEW, *args])


def main():
    old = json.loads(sys.stdin.readline())
    new = json.loads(sys.stdin.readline())
    # taskwarrior reads the task from the first line; timew's output follows
    print(json.dumps(new), flush=True)

    if "start" in new and "start" not in old:
        timew("start", *tags(new), ":yes")
        timew("annotate", "@1", new["description"])
    elif "start" in old and "start" not in new:
        timew("stop", *tags(old), ":yes")
    elif "start" in new:  # edited while running: keep the interval in step
        if tags(old) != tags(new):
            timew("untag", "@1", *tags(old), ":yes")
            timew("tag", "@1", *tags(new), ":yes")
        if old.get("description") != new.get("description"):
            timew("annotate", "@1", new["description"])


if __name__ == "__main__":
    main()
