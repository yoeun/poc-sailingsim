"""Issue status from GitHub (gh), and which scenarios it lets run."""

import json
import subprocess

import run

ISSUES = [
    {"number": 6, "state": "OPEN", "labels": [{"name": "P2"}]},
    {"number": 7, "state": "OPEN", "labels": [{"name": "P1"}, {"name": "in progress"}]},
    {"number": 12, "state": "CLOSED", "labels": []},
    {"number": 13, "state": "CLOSED", "labels": [{"name": "in progress"}]},
]


def test_parse_issue_status():
    assert run.parse_issue_status(json.dumps(ISSUES)) == {
        6: "open", 7: "doing", 12: "done", 13: "done"}


def test_issue_status_calls_gh_once():
    calls = []

    def runner(cmd, **kw):
        calls.append(cmd)
        return subprocess.CompletedProcess(cmd, 0, json.dumps(ISSUES), "")

    assert run.issue_status(runner)[12] == "done"
    assert len(calls) == 1 and calls[0][:3] == ["gh", "issue", "list"]
    assert "--state" in calls[0] and "all" in calls[0] and "number,state,labels" in calls[0]


def test_gh_failing_gives_all_open_and_a_warning(capsys):
    def missing(cmd, **kw):
        raise FileNotFoundError("gh")

    def logged_out(cmd, **kw):
        return subprocess.CompletedProcess(cmd, 4, "", "not logged in")

    def garbage(cmd, **kw):
        return subprocess.CompletedProcess(cmd, 0, "not json", "")

    for runner in (missing, logged_out, garbage):
        assert run.issue_status(runner) == {}
        out = capsys.readouterr().out
        assert "WARNING: issue status unavailable (gh)" in out


def test_requires_issue_selection():
    scenarios = {
        "plain": {},
        "closed": {"requires_issue": 12},
        "open": {"requires_issue": 6},
        "doing": {"requires_issue": 7},
        "mine": {"issues": [12]},
    }
    status = run.parse_issue_status(json.dumps(ISSUES))
    order, skipped = run.select_scenarios(scenarios, status, [], [])
    assert order == ["closed", "doing", "mine", "plain"] and skipped == {"open": 6}
    # named on the command line, an unmet requirement still skips (not silently run)
    assert run.select_scenarios(scenarios, status, ["open", "plain"], []) == (["plain"],
                                                                              {"open": 6})
    assert run.select_scenarios(scenarios, status, [], [12]) == (["mine"], {})
    # gh unavailable: every issue is open, scenarios without a requirement still run
    order, skipped = run.select_scenarios(scenarios, {}, [], [])
    assert order == ["mine", "plain"] and set(skipped) == {"closed", "open", "doing"}
