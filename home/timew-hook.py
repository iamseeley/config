#!/usr/bin/env python3
"""taskwarrior on-modify hook: `task start`/`task stop` drive timewarrior.

Replaces timewarrior's stock hook so timew tags stay a small vocabulary:
each interval is tagged with the task's project (`timew summary :week learn`),
and the task description goes in an annotation instead of becoming a tag.
"""

import json
import subprocess
import sys


def tags(task):
    return [task["project"]] if task.get("project") else []


def timew(*args):
    subprocess.call(["timew", *args])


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
