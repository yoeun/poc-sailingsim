"""The gate: deferred art-pass rubric lines, the average rule on hold, grouping per issue."""

import run

QT = {"min_line_score": 3, "min_issue_average": 4.0,
      "deferred_lines": {"Water": 97, "Wildlife": 99}, "average_rule_after": [97, 99]}
SC = {"s": {"issues": [4]}}
LT = {"Water": [2], "Boat motion": [4], "Wildlife": [28]}


def _res(scores: dict) -> dict:
    lines = [{"line": k, "score": v, "reason": "r"} for k, v in scores.items()]
    return {"s": {"errors": [], "metrics": [], "image_checks": [],
                  "judge": {"ok": True, "lines": lines}, "regressions": []}}


def test_deferred_line_does_not_gate_until_its_issue_is_done():
    g = run.decide(["s"], SC, _res({"Water": 2, "Boat motion": 3}), LT, QT, True, {4})
    assert g["passed"], g["reasons"]
    assert any("deferred to #97" in k for k in g["known"])
    g = run.decide(["s"], SC, _res({"Water": 2, "Boat motion": 4}), LT, QT, True, {4, 97, 99})
    assert not g["passed"]
    assert any("Water scored 2" in r for r in g["reasons"])


def test_average_rule_waits_for_the_art_passes():
    g = run.decide(["s"], SC, _res({"Boat motion": 3}), LT, QT, True, {4, 97})
    assert g["passed"], g["reasons"]
    g = run.decide(["s"], SC, _res({"Boat motion": 3}), LT, QT, True, {4, 97, 99})
    assert not g["passed"]
    assert any("average" in r for r in g["reasons"])


def test_undeferred_line_under_3_fails():
    g = run.decide(["s"], SC, _res({"Boat motion": 2}), LT, QT, True, {4})
    assert not g["passed"]


def test_known_issue_scenario_reports_its_shots_and_lines():
    sc = {"s": {"issues": [4], "known_issue": "stalls in irons"}}
    res = _res({"Boat motion": 2})
    res["s"]["errors"] = ["shot reach skipped: its marker is not in the telemetry run"]
    g = run.decide(["s"], sc, res, LT, QT, True, {4})
    assert g["passed"], g["reasons"]
    assert len(g["known"]) == 2
    res["s"]["errors"] = ["telemetry: Godot exited 1"]
    assert not run.decide(["s"], sc, res, LT, QT, True, {4})["passed"]


def test_issue_zero_targets_and_scenarios_group_under_the_scenario_id():
    sc = {"s": {"issues": []}}
    res = _res({"Boat motion": 3})
    res["s"]["metrics"] = [{"id": "m", "issue": 0, "passed": True}]
    g = run.decide(["s"], sc, res, LT, QT, True, {4, 97, 99})
    assert set(g["issues"]) == {"s"}
    assert not g["passed"] and any("s: rubric average 3.00" in r for r in g["reasons"])
    sc = {"s": {"issues": [12]}}
    res["s"]["metrics"] = [{"id": "m", "issue": 0, "passed": True}]
    g = run.decide(["s"], sc, res, LT, QT, True, {4, 97, 99})
    assert set(g["issues"]) == {"#12", "s"}


def test_deferred_issue_gates_once_done_and_average_waits_for_its_issues():
    qt = {"min_line_score": 3, "min_issue_average": 4.0, "deferred_lines": {"First person": 6},
          "average_rule_after": [6]}
    sc = {"s": {"issues": []}}
    res = _res({"First person": 2})
    g = run.decide(["s"], sc, res, {}, qt, True, set())
    assert g["passed"] and any("deferred to #6" in k for k in g["known"])
    g = run.decide(["s"], sc, res, {}, qt, True, {6})
    assert not g["passed"] and any("First person scored 2" in r for r in g["reasons"])
