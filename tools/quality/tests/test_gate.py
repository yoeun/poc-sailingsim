"""Ticket 71: 68's revised gate (deferred art-pass rubric lines, average rule on hold)."""

import run

QT = {"min_line_score": 3, "min_ticket_average": 4.0,
      "deferred_lines": {"Water": 72, "Wildlife": 74}, "average_rule_after": [72, 74]}
SC = {"s": {"tickets": [4]}}
LT = {"Water": [2], "Boat motion": [4], "Wildlife": [28]}


def _res(scores: dict) -> dict:
    lines = [{"line": k, "score": v, "reason": "r"} for k, v in scores.items()]
    return {"s": {"errors": [], "metrics": [], "image_checks": [],
                  "judge": {"ok": True, "lines": lines}, "regressions": []}}


def test_deferred_line_does_not_gate_until_its_ticket_is_done():
    g = run.decide(["s"], SC, _res({"Water": 2, "Boat motion": 3}), LT, QT, True, {4})
    assert g["passed"], g["reasons"]
    assert any("deferred to ticket 72" in k for k in g["known"])
    g = run.decide(["s"], SC, _res({"Water": 2, "Boat motion": 4}), LT, QT, True, {4, 72, 74})
    assert not g["passed"]
    assert any("Water scored 2" in r for r in g["reasons"])


def test_average_rule_waits_for_the_art_passes():
    g = run.decide(["s"], SC, _res({"Boat motion": 3}), LT, QT, True, {4, 72})
    assert g["passed"], g["reasons"]
    g = run.decide(["s"], SC, _res({"Boat motion": 3}), LT, QT, True, {4, 72, 74})
    assert not g["passed"]
    assert any("average" in r for r in g["reasons"])


def test_undeferred_line_under_3_fails():
    g = run.decide(["s"], SC, _res({"Boat motion": 2}), LT, QT, True, {4})
    assert not g["passed"]


def test_known_issue_scenario_reports_its_shots_and_lines():
    sc = {"s": {"tickets": [4], "known_issue": "stalls in irons"}}
    res = _res({"Boat motion": 2})
    res["s"]["errors"] = ["shot reach skipped: its marker is not in the telemetry run"]
    g = run.decide(["s"], sc, res, LT, QT, True, {4})
    assert g["passed"], g["reasons"]
    assert len(g["known"]) == 2
    res["s"]["errors"] = ["telemetry: Godot exited 1"]
    assert not run.decide(["s"], sc, res, LT, QT, True, {4})["passed"]
