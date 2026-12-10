#!/usr/bin/env python3
"""Old ticket numbers -> GitHub issue numbers (issue #31).

The project used to number tickets (`ticket 29`, `T91`); a ticket's only number is now its GitHub
issue number `#N`. This tool finds the old references and rewrites the unambiguous ones.

  python3 tools/ticket_refs.py --check          list every old reference (exit 1 if any)
  python3 tools/ticket_refs.py --fix [PATH...]  rewrite the unambiguous patterns in place
  python3 tools/ticket_refs.py --map 29         print the issue for an old number

Rewrites: "ticket 29" / "Ticket 29" -> "#61" ("## Ticket 55:" in a GDScript doc comment ->
"## Issue #80:"), "tickets 4, 7 and 12" -> "#36, #39 and #44", a number on the next comment line
keeps the word ("ticket\n## 29" -> "ticket\n## #61"). Bare numbers in parentheses ("Settings
(52)"), ranges ("34-41"), numbers 46-49 and 106-109 (never used) and anything else are only
reported: fix them by hand, reading the context.

Parked branches that still use old numbers (issue/75-art-first-person, issue/101-leg-encounters,
issue/115-art-marine-mammals) need `--fix` after merging main, on their new files. This file's
table is the only place old numbers may stay; tools/tests/test_no_ticket_numbers.py allowlists it.
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys

# Old ticket number -> GitHub issue number. Numbers 46-49 and 106-109 were never used.
OLD_TO_ISSUE = {
    1: 33, 2: 34, 3: 35, 4: 36, 5: 37, 6: 38,
    7: 39, 8: 40, 9: 41, 10: 42, 11: 43, 12: 44,
    13: 45, 14: 46, 15: 47, 16: 48, 17: 49, 18: 50,
    19: 51, 20: 52, 21: 53, 22: 54, 23: 55, 24: 56,
    25: 57, 26: 58, 27: 59, 28: 60, 29: 61, 30: 62,
    31: 3, 32: 4, 33: 63, 34: 64, 35: 65, 36: 66,
    37: 67, 38: 68, 39: 69, 40: 70, 41: 71, 42: 72,
    43: 73, 44: 74, 45: 5, 50: 75, 51: 76, 52: 77,
    53: 78, 54: 79, 55: 80, 56: 81, 57: 82, 58: 83,
    59: 84, 60: 85, 61: 86, 62: 87, 63: 88, 64: 89,
    65: 90, 66: 91, 67: 92, 68: 93, 69: 94, 70: 95,
    71: 96, 72: 97, 73: 98, 74: 99, 75: 6, 76: 100,
    77: 101, 78: 102, 79: 103, 80: 104, 81: 105, 82: 106,
    83: 107, 84: 108, 85: 109, 86: 110, 87: 111, 88: 7,
    89: 8, 90: 9, 91: 10, 92: 11, 93: 112, 94: 113,
    95: 12, 96: 13, 97: 14, 98: 15, 99: 16, 100: 114,
    101: 17, 102: 18, 103: 19, 104: 20, 105: 21, 110: 22,
    111: 23, 112: 24, 113: 25, 114: 26, 115: 27, 116: 29,
}

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP_PREFIXES = ("poc/", "tests/out/", "tests/quality/out/", "tests/quality/baseline/",
                 "tests/quality/reference/")
SKIP_FILES = ("tools/ticket_refs.py", "tools/tests/test_no_ticket_numbers.py")

NUM = r"\d{1,3}"
SEP = r"(?:\s*(?:,|/|&|\+)\s*|\s+(?:and|or)\s+)"
# "ticket 29", "Tickets 4, 7 and 12", "ticket 04/08"; the number may sit on the next comment line.
TICKET = re.compile(
    r"(?<![A-Za-z_])(?P<word>[Tt]ickets?)(?P<gap>[ \t]+|[ \t]*\n[ \t]*#*[ \t]*)"
    rf"(?P<nums>{NUM}(?:{SEP}{NUM})*)(?![\d]|\.\d|[-\u2013]\d)")
T_NUMBER = re.compile(r"\bT\d{2,3}\b")
OTHER = (
    (re.compile(r"\brequires_ticket\b"), "field requires_ticket (now requires_issue)"),
    (re.compile(r"@export var tickets\b|^tickets = Array"), "field tickets (now issues)"),
    (re.compile(r'"tickets?"\s*:'), 'key "ticket" (now "issue")'),
    (re.compile(r"min_ticket_average"), "min_ticket_average (now min_issue_average)"),
    (re.compile(r"plans/issues"), "path plans/issues (now docs/)"),
)


# Only in tests/quality/rubric.md: a clause tag or heading written with a bare number.
RUBRIC_BARE = re.compile(r"^(?:- \(\d+\)|## .*\(\d[\d, ]*\)$)")


def issue_for(old: int) -> int | None:
    return OLD_TO_ISSUE.get(old)


def _convert_nums(nums: str) -> tuple[str, bool]:
    """'4, 7 and 12' -> '#36, #39 and #44'; False if a number has no issue."""
    ok = True

    def one(m: re.Match) -> str:
        nonlocal ok
        n = issue_for(int(m.group(0)))
        if n is None:
            ok = False
            return m.group(0)
        return f"#{n}"

    return re.sub(NUM, one, nums), ok


def fix_text(text: str, path: str = "") -> tuple[str, list]:
    """The text with the unambiguous old references rewritten, and the (line, why) it left."""
    left = []
    doc_comment = path.endswith(".gd")

    def sub(m: re.Match) -> str:
        new, ok = _convert_nums(m.group("nums"))
        line_no = text.count("\n", 0, m.start()) + 1
        if not ok:
            left.append((line_no, "number with no issue (46-49 and 106-109 were never used)"))
            return m.group(0)
        if "\n" in m.group("gap"):
            return m.group("word") + m.group("gap") + new
        start = text.rfind("\n", 0, m.start()) + 1
        if doc_comment and re.fullmatch(r"\s*##\s*", text[start:m.start()]):
            return "Issue " + new
        return new

    return TICKET.sub(sub, text), left


def _git_files() -> list:
    out = subprocess.run(["git", "ls-files", "--cached", "--others", "--exclude-standard"],
                         cwd=ROOT, capture_output=True, text=True, check=True).stdout
    return [p for p in out.splitlines() if os.path.isfile(os.path.join(ROOT, p))]


def in_scope(path: str) -> bool:
    return not (path.startswith(SKIP_PREFIXES) or path in SKIP_FILES)


def read_text(path: str) -> str | None:
    """The file as text, or None for binary files."""
    try:
        with open(os.path.join(ROOT, path), "rb") as f:
            data = f.read()
        if b"\0" in data:
            return None
        return data.decode("utf-8")
    except (OSError, UnicodeDecodeError):
        return None


def scan_text(text: str, path: str = "") -> list:
    """(line number, what, the line) for every old reference in text (path: the file it is from,
    for the rules that only apply to one file)."""
    found = []
    lines = text.split("\n")
    for m in TICKET.finditer(text):
        n = text.count("\n", 0, m.start()) + 1
        found.append((n, "ticket number", lines[n - 1].strip()))
    for i, line in enumerate(lines, 1):
        if T_NUMBER.search(line):
            found.append((i, "T<NN> number", line.strip()))
        for rx, what in OTHER:
            if rx.search(line):
                found.append((i, what, line.strip()))
        if path.endswith("rubric.md") and RUBRIC_BARE.search(line):
            found.append((i, "rubric tag or heading with a bare number", line.strip()))
    return sorted(set(found))


def scan(paths: list | None = None) -> list:
    """(path, line, what, text) for every old reference in the repo's in-scope text files."""
    out = []
    for p in sorted(paths if paths is not None else _git_files()):
        if not in_scope(p):
            continue
        text = read_text(p)
        if text is None:
            continue
        out += [(p, n, what, s) for n, what, s in scan_text(text, p)]
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--fix", action="store_true")
    ap.add_argument("--map", type=int, metavar="OLD")
    ap.add_argument("paths", nargs="*")
    a = ap.parse_args()
    if a.map is not None:
        n = issue_for(a.map)
        print(f"#{n}" if n else f"{a.map}: no issue (never used)")
        return 0 if n else 1
    if a.fix:
        changed = 0
        for p in sorted(a.paths or _git_files()):
            if not in_scope(p):
                continue
            text = read_text(p)
            if text is None:
                continue
            new, left = fix_text(text, p)
            for n, why in left:
                print(f"{p}:{n}: left: {why}")
            if new != text:
                with open(os.path.join(ROOT, p), "w", encoding="utf-8", newline="") as f:
                    f.write(new)
                changed += 1
        print(f"rewrote {changed} file(s); run --check for what is left")
        return 0
    if a.check or not a.fix:
        found = scan(a.paths or None)
        for p, n, what, s in found:
            print(f"{p}:{n}: {what}: {s}")
        return 1 if found else 0
    return 0


if __name__ == "__main__":
    sys.exit(main())
