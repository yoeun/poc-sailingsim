#!/usr/bin/env python3
"""Print the next ticket to build from the GitHub issue backlog (plans/issues/README.md step 1).

Run from the main checkout after `git pull --ff-only origin main`:

    python3 tools/next_ticket.py          # next buildable ticket, or nothing
    python3 tools/next_ticket.py --all    # every open ticket with why it is or isn't buildable

Rules: open issue titled `T<NN> ...`, not labelled `in progress`, `blocked` or `needs design`,
every issue it is "blocked by" (GitHub's native dependency links) closed, and its spec file
present in this checkout.
Order: priority label `P0`, then `P1`, `P2`, then no P label;
within one priority, the lowest ticket number (the T number in the title).
Output for the pick: `<issue number> <ticket number> <spec path> <title>` (tab separated).
Exit status 0 with a pick, 1 when nothing is buildable. Needs `gh` logged in to GitHub.
"""

import json
import os
import re
import subprocess
import sys

REPO = "yoeun/poc-sailingsim"


def fetch_tickets() -> list[dict]:
    issues: list[dict] = []
    page = 1
    while True:
        out = subprocess.check_output(
            [
                "gh",
                "api",
                f"repos/{REPO}/issues?state=all&per_page=100&page={page}",
            ],
            text=True,
        )
        batch = json.loads(out)
        issues += [i for i in batch if "pull_request" not in i and re.match(r"T\d+ ", i["title"])]
        if len(batch) < 100:
            return issues
        page += 1


def parse(issue: dict) -> dict:
    body = issue.get("body") or ""
    spec = re.search(r"^Spec: \[(plans/issues/[^\]]+)\]", body, re.M)
    tnum = re.match(r"T(\d+)", issue["title"])
    return {
        "number": issue["number"],
        "title": issue["title"],
        "open": issue["state"] == "open",
        "labels": {lab["name"] for lab in issue["labels"]},
        "spec": spec.group(1) if spec else "",
        "ticket": int(tnum.group(1)) if tnum else 10**6,
    }


PRIORITIES = ["P0", "P1", "P2"]


def open_blockers(number: int) -> list[int]:
    out = subprocess.check_output(
        ["gh", "api", f"repos/{REPO}/issues/{number}/dependencies/blocked_by"], text=True
    )
    return [i["number"] for i in json.loads(out) if i["state"] == "open"]


def prio(labels: set[str]) -> int:
    for i, name in enumerate(PRIORITIES):
        if name in labels:
            return i
    return len(PRIORITIES)


def main() -> int:
    show_all = "--all" in sys.argv
    tickets = [parse(i) for i in fetch_tickets()]
    candidates = sorted(
        (t for t in tickets if t["open"]),
        key=lambda t: (prio(t["labels"]), t["ticket"]),
    )
    pick = None
    for t in candidates:
        why = ""
        if "in progress" in t["labels"]:
            why = "in progress"
        elif "needs design" in t["labels"]:
            why = "needs design (no spec yet)"
        elif "blocked" in t["labels"]:
            why = "blocked"
        elif blockers := open_blockers(t["number"]):
            why = "blocked by " + ", ".join(f"#{d}" for d in blockers)
        elif not t["spec"] or not os.path.exists(t["spec"]):
            why = "spec file not on main yet"
        if show_all:
            print(f"#{t['number']}\t{t['title']}\t{why or 'BUILDABLE'}")
        if not why and pick is None:
            pick = t
            if not show_all:
                break
    if pick is None:
        if not show_all:
            print("No buildable ticket.", file=sys.stderr)
        return 1
    if not show_all:
        print(f"{pick['number']}\t{pick['ticket']}\t{pick['spec']}\t{pick['title']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
