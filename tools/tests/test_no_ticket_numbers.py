#!/usr/bin/env python3
"""Guard (#31): no old ticket number anywhere in the repo.

A ticket's only number is its GitHub issue number, written `#N`. This fails, naming file and
line, on `ticket 29` / `Ticket 29` (a bare number after the word), `T91`, the quality fields
`requires_ticket`, `tickets`, `"ticket"`, a rubric tag or heading with a bare number, and any
`plans/issues` path. Scope: every file git tracks (or would track), except poc/, binary files and
generated output (tests/out/, tests/quality/out/, the quality baseline and reference images).

Run by tools/check.sh (`python3 tools/tests/test_no_ticket_numbers.py`, exit 1 on a finding) and
collectable by pytest. The rules live in tools/ticket_refs.py, which also fixes what it finds.
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

import ticket_refs  # noqa: E402

# Files that may name old numbers or the retired fields, each with its reason. Keep it small: real
# false positives only.
ALLOWLIST = {
    "tools/ticket_refs.py": "holds the old number -> issue table and the patterns it searches for",
    "tools/tests/test_no_ticket_numbers.py": "names the patterns it rejects, in text and in tests",
}


def findings() -> list:
    return [f for f in ticket_refs.scan() if f[0] not in ALLOWLIST]


def test_repo_has_no_old_ticket_numbers():
    found = findings()
    assert not found, "old ticket numbers:\n" + "\n".join(
        f"{p}:{n}: {what}: {s}" for p, n, what, s in found)


def test_allowlist_is_only_existing_files():
    for p in ALLOWLIST:
        assert os.path.isfile(os.path.join(ticket_refs.ROOT, p)), p


def test_guard_catches_a_planted_old_number():
    # Synthetic lines, never written to a tracked file.
    for line in ("# ticket 68: fish schools", "## Ticket 55: passage mode", "see tickets 4, 7",
                 "var x := 1  # T91", "@export var requires_ticket: int = 0",
                 "@export var tickets: Array[int] = []", '{"id": "a", "ticket": 4}',
                 "See plans/issues/README.md"):
        assert ticket_refs.scan_text(line + "\n"), line
    assert ticket_refs.scan_text("- (18) bare\n## Water (2, 4)\n", "tests/quality/rubric.md")
    for line in ("# #61: fish schools", "## Issue #80: passage mode", "the ticket's notes",
                 "- (#18) clause\n- (-) clause\n## Ice (#18)", "# ticket #61 (wrapped)"):
        assert not ticket_refs.scan_text(line + "\n", "tests/quality/rubric.md"), line


def main() -> int:
    found = findings()
    for p, n, what, s in found:
        print(f"{p}:{n}: {what}: {s}")
    if found:
        print(f"FAILED: {len(found)} old ticket reference(s); write the issue number #N "
              "(tools/ticket_refs.py --fix rewrites the common patterns)")
        return 1
    for name in (test_allowlist_is_only_existing_files, test_guard_catches_a_planted_old_number):
        name()
    print("no old ticket numbers")
    return 0


if __name__ == "__main__":
    sys.exit(main())
