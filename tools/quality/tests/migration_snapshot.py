"""Check for the issue-number migration (#31): what the quality loop selects and what the judge
would be asked, per scenario.

Not a pytest test (it runs Godot to describe the scenarios). Run it with the quality venv:

  tools/quality/.venv/bin/python tools/quality/tests/migration_snapshot.py OUT.json
  tools/quality/.venv/bin/python tools/quality/tests/migration_snapshot.py --compare A.json B.json

Per scenario it records (a) whether run.py selects it with no arguments, with the GitHub issue
states, and (b) the rubric lines judge.lines_for gives it, with every closed issue counted as
done. #31 compared a snapshot taken on main before the migration (README ticket table, old
fields) with one taken after it: the same scenarios and the same rubric lines.
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

import judge  # noqa: E402
import run  # noqa: E402


def describe() -> dict:
    godot = run.find_godot()
    run.run_godot(godot, [run.RUNNER, "--", "--mode=describe"], run.DESCRIBE_TIMEOUT_S,
                  os.path.join(run.OUT, "describe.log"))
    with open(os.path.join(run.OUT, "scenarios.json")) as f:
        return json.load(f)


def snapshot() -> dict:
    scenarios = describe()
    with open(run.RUBRIC) as f:
        rubric = judge.parse_rubric(f.read())
    out = {}
    status = run.issue_status()
    done = {n for n, st in status.items() if st == "done"}
    selected, _ = run.select_scenarios(scenarios, status, [], [])
    for sid in sorted(scenarios):
        sc = scenarios[sid]
        out[sid] = {"selected": sid in selected, "lines": judge.lines_for(rubric, sc, done)}
    return out


def strip_ids(lines: list) -> list:
    """The line names and the clause text the judge sees. Knobs are for people (the judge never
    sees them), so their wording may change."""
    return [{"line": ln["line"], "text": ln["text"]} for ln in lines]


def compare(a: dict, b: dict) -> int:
    bad = 0
    knobs = sum(1 for sid in set(a) & set(b) for x, y in zip(a[sid]["lines"], b[sid]["lines"])
                if x["knobs"] != y["knobs"])
    if knobs:
        print(f"({knobs} Knobs line(s) reworded: old ticket numbers became issue numbers)")
    for sid in sorted(set(a) | set(b)):
        if sid not in a or sid not in b:
            print(f"{sid}: only in {'before' if sid in a else 'after'}")
            bad += 1
            continue
        if a[sid]["selected"] != b[sid]["selected"]:
            print(f"{sid}: selected {a[sid]['selected']} -> {b[sid]['selected']}")
            bad += 1
        if strip_ids(a[sid]["lines"]) != strip_ids(b[sid]["lines"]):
            print(f"{sid}: rubric lines differ")
            bad += 1
    print(f"{len(a)} scenarios before, {len(b)} after, {bad} difference(s)")
    return 1 if bad else 0


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--compare":
        with open(sys.argv[2]) as fa, open(sys.argv[3]) as fb:
            sys.exit(compare(json.load(fa), json.load(fb)))
    path = sys.argv[1] if len(sys.argv) > 1 else "tests/out/quality_snapshot.json"
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "w") as f:
        json.dump(snapshot(), f, indent=1, sort_keys=True)
    print("wrote", path)
