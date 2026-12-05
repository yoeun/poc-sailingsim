"""Baseline regression flags (ticket 68 section 7)."""

import baseline as B


def row(v):
    return {"id": "m", "value": v, "min": 0.0, "max": 10.0, "tolerance": 0.5}


def test_metric_moved_6_percent_of_range_is_a_regression():
    rows = [row(5.6)]
    regs = B.compare(rows, [], {"m": 5.0}, {})
    assert rows[0]["regression"] and regs


def test_metric_moved_4_percent_is_not():
    rows = [row(5.4)]
    assert not B.compare(rows, [], {"m": 5.0}, {})
    assert not rows[0]["regression"]


def test_score_drop_is_a_regression():
    s = [{"line": "Water", "score": 3}]
    assert B.compare([], s, {}, {"Water": 4})
    assert not B.compare([], [{"line": "Water", "score": 4}], {}, {"Water": 4})
