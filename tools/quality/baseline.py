"""Baseline comparison and acceptance for the quality loop (ticket 68).

tests/quality/baseline/<scenario>/metrics.json ({target id: value}), scores.json ({line: score})
and the stills (640 px JPEGs) are the last accepted run. A metric that moved by more than its target's
tolerance, or a rubric line that dropped a point, is a regression even when still in range.
"""

from __future__ import annotations

import json
import math
import os
import shutil


def load(baseline_dir: str, scenario: str) -> tuple[dict, dict]:
    d = os.path.join(baseline_dir, scenario)
    metrics, scores = {}, {}
    p = os.path.join(d, "metrics.json")
    if os.path.exists(p):
        with open(p) as f:
            metrics = json.load(f)
    p = os.path.join(d, "scores.json")
    if os.path.exists(p):
        with open(p) as f:
            scores = json.load(f)
    return metrics, scores


def compare(metric_rows: list, score_rows: list, base_metrics: dict, base_scores: dict) -> list:
    """Adds baseline/delta/regression to each metric and score row; returns the regressions."""
    regressions = []
    for m in metric_rows:
        b = base_metrics.get(m["id"])
        m["baseline"] = b
        m["delta"] = None
        m["regression"] = False
        v = m.get("value")
        if b is None or v is None or not math.isfinite(v) or not math.isfinite(b):
            continue
        m["delta"] = v - b
        if abs(v - b) > float(m.get("tolerance", 0.0)) + 1e-9:
            m["regression"] = True
            regressions.append(f"{m['id']}: {b:.3g} -> {v:.3g} (tolerance {m.get('tolerance', 0):g})")
    for s in score_rows:
        b = base_scores.get(s["line"])
        s["baseline"] = b
        s["regression"] = b is not None and s["score"] < int(b)
        if s["regression"]:
            regressions.append(f"rubric {s['line']}: {b} -> {s['score']}")
    return regressions


def accept(out_dir: str, baseline_dir: str, scenario: str) -> bool:
    """Copies the last run's metrics, scores and stills of one scenario into the baseline."""
    res_path = os.path.join(out_dir, scenario, "result.json")
    if not os.path.exists(res_path):
        return False
    with open(res_path) as f:
        res = json.load(f)
    d = os.path.join(baseline_dir, scenario)
    _, old_scores = load(baseline_dir, scenario)
    if os.path.isdir(d):
        shutil.rmtree(d)
    os.makedirs(d)
    metrics = {m["id"]: m["value"] for m in res.get("metrics", [])
               if m.get("value") is not None and math.isfinite(m["value"])}
    with open(os.path.join(d, "metrics.json"), "w") as f:
        json.dump(metrics, f, indent=2, sort_keys=True)
    if res.get("judge", {}).get("ok"):
        scores = {s["line"]: s["score"] for s in res["judge"]["lines"]}
        with open(os.path.join(d, "scores.json"), "w") as f:
            json.dump(scores, f, indent=2, sort_keys=True)
    elif old_scores:  # a --no-judge run keeps the last accepted scores
        with open(os.path.join(d, "scores.json"), "w") as f:
            json.dump(old_scores, f, indent=2, sort_keys=True)
    for s in res.get("stills", []):
        src = os.path.join(out_dir, scenario, s["name"] + ".png")
        if os.path.exists(src):
            _thumb(src, os.path.join(d, s["name"] + ".jpg"))
    return True


def _thumb(src: str, dst: str) -> None:
    """Baseline renders are kept small (640 px JPEG) so the repository stays light."""
    from PIL import Image

    with Image.open(src) as im:
        im = im.convert("RGB")
        im.thumbnail((640, 640))
        im.save(dst, quality=82)
