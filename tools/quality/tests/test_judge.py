"""Judge prompt and JSON parsing, with a fake CLI; the rubric parser."""

import json
import subprocess

import pytest

import judge as J

LINES = [{"line": "Water", "issues": [2], "text": "waves", "knobs": ""},
         {"line": "Overall", "issues": [], "text": "polished", "knobs": ""}]
GOOD = 'Done.\n{"lines": [{"line": "Water", "score": 4, "reason": "ok", "frame": "a.png"}, ' \
       '{"line": "Overall", "score": 3, "reason": "fine", "frame": "b.png"}]}'


def fake_cli(results: list):
    calls = []

    def runner(cmd, **kw):
        calls.append((cmd, kw))
        res = results[min(len(calls) - 1, len(results) - 1)]
        if isinstance(res, int):
            return subprocess.CompletedProcess(cmd, res, "", "boom")
        out = json.dumps({"result": res, "total_cost_usd": 0.01, "is_error": False,
                          "usage": {"input_tokens": 10, "output_tokens": 5}})
        return subprocess.CompletedProcess(cmd, 0, out, "")

    return runner, calls


def test_valid_answer():
    runner, calls = fake_cli([GOOD])
    r = J.judge("p", LINES, "m", ".", runner=runner, log=lambda *_: None)
    assert r["ok"] and [s["score"] for s in r["lines"]] == [4, 3]
    cmd, kw = calls[0]
    assert cmd[:2] == ["claude", "-p"] and "--allowedTools" in cmd and "Read" in cmd
    assert "ANTHROPIC_API_KEY" not in kw["env"]


def test_invalid_then_valid_retries():
    runner, calls = fake_cli(["no json here", GOOD])
    r = J.judge("p", LINES, "m", ".", runner=runner, log=lambda *_: None)
    assert r["ok"] and len(calls) == 2


def test_invalid_twice_fails():
    runner, calls = fake_cli(["nope", '{"lines": [{"line": "Water", "score": 9}]}'])
    r = J.judge("p", LINES, "m", ".", runner=runner, log=lambda *_: None)
    assert not r["ok"] and len(calls) == 2 and r["error"]


def test_nonzero_exit_retries():
    runner, calls = fake_cli([1, GOOD])
    assert J.judge("p", LINES, "m", ".", runner=runner, log=lambda *_: None)["ok"]


def test_rubric_clauses_follow_done_issues():
    text = ("## Water (#2)\n- (#2) waves.\n- (#27) wake.\n- (-) always.\nKnobs: amp\n\n"
            "## Overall\n- (-) polished.\n")
    rub = J.parse_rubric(text)
    assert rub[0]["issues"] == [2] and rub[1]["issues"] == []
    sc = {"id": "s", "issues": [2]}
    lines = J.lines_for(rub, sc, {2})
    assert [ln["line"] for ln in lines] == ["Water", "Overall"]
    assert "wake" not in lines[0]["text"] and lines[0]["knobs"] == "amp"
    assert "always" in lines[0]["text"]
    assert "wake" in J.lines_for(rub, sc, {2, 27})[0]["text"]
    assert "waves" not in J.lines_for(rub, sc, set())[0]["text"]


def test_bare_number_in_a_clause_or_heading_is_an_error():
    with pytest.raises(ValueError, match=r"- \(18\) bare"):
        J.parse_rubric("## Water\n- (18) bare\n")
    with pytest.raises(ValueError, match="## Water \\(18\\)"):
        J.parse_rubric("## Water (18)\n- (-) ok\n")
    with pytest.raises(ValueError):
        J.parse_rubric("## Water (#2, 4)\n- (-) ok\n")


def test_heading_issue_numbers_and_scenario_matching():
    text = "## Ice (#18, #19)\n- (-) ice.\n\n## Water\n- (-) water.\n\n## Overall\n- (-) ok.\n"
    rub = J.parse_rubric(text)
    assert [(r["line"], r["issues"]) for r in rub] == [("Ice", [18, 19]), ("Water", []),
                                                       ("Overall", [])]
    names = lambda sc: [ln["line"] for ln in J.lines_for(rub, sc, set())]  # noqa: E731
    assert names({"issues": [19]}) == ["Ice", "Overall"]
    assert names({"issues": [4]}) == ["Overall"]
    assert names({"issues": [19], "rubric": ["Water"]}) == ["Water"]


def test_prompt_lists_images_and_json_shape():
    sc = {"id": "s", "issues": [2], "classify": {"fp_1": "over", "fp_2": "under"}}
    p = J.build_prompt(sc, LINES, ["/a/still.png"], ["/a/clip/0001.png"], [], {}, [])
    assert "/a/still.png" in p and "/a/clip/0001.png" in p and '"lines"' in p
    assert "classify" in p and "over" in p
    assert "each label is used once" in p


def test_prompt_marks_each_stills_lines():
    sc = {"id": "s", "stills": [{"name": "helm", "lines": ["Water"]}, {"name": "wide"}]}
    p = J.build_prompt(sc, LINES, ["/a/helm.png", "/a/wide.png"], [], [], {}, [])
    assert "/a/helm.png (for: Water)" in p
    assert "/a/wide.png\n" in p


def test_prompt_offers_classify_labels():
    sc = {"id": "s", "issues": [63], "classify": {"sheet": "bowline"},
          "classify_labels": ["bowline", "sheet bend", "clove hitch"]}
    p = J.build_prompt(sc, LINES, ["/a/sheet.png"], [], [], {}, [])
    assert "sheet bend" in p and "clove hitch" in p and "used once" not in p


def test_line_given_with_its_text_is_matched():
    ans = '{"lines": [{"line": "Water: The waves read as one sea.", "score": 4, "reason": "r", ' \
          '"frame": "a"}, {"line": "Overall", "score": 4, "reason": "r", "frame": "b"}]}'
    assert J.parse_scores(ans, LINES)["lines"][0]["line"] == "Water"
