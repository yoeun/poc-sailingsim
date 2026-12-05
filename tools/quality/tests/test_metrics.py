"""Metrics on synthetic telemetry (ticket 68 section 7)."""

import math

import numpy as np

import metrics as M

COLS = ["t", "x", "z", "heading_deg", "sog_kn", "stw_kn", "heel_deg", "pitch_deg", "twa_deg",
        "tws_kn", "yaw_rate_dps", "reef", "furl", "rudder_deg", "leeway_deg", "heave_m",
        "wind_from_deg", "main_aoa_deg", "jib_aoa_deg", "main_luff", "jib_luff"]


def run(n: int, sid: str = "s", info: dict | None = None, **cols) -> M.Run:
    t = np.arange(n) * 0.1
    d = {c: np.zeros(n) for c in COLS}
    d["t"] = t
    d["furl"] = np.ones(n)
    for k, v in cols.items():
        d[k] = v(t) if callable(v) else np.asarray(v, dtype=float)
    return M.Run(sid, d, info or {})


def test_roll_period_from_a_sine():
    # Released at t = 10 s, then a 4 s damped roll.
    r = run(600, "flat_calm", {"markers": {"heel_release": 10.0, "pitch_impulse": 40.0}},
            heel_deg=lambda t: np.where(t >= 10, 10 * np.cos(2 * math.pi * (t - 10) / 4.0)
                                        * np.exp(-0.1 * (t - 10)), 0.0))
    v = M.m_roll_period({"flat_calm": r}, "flat_calm")
    assert abs(v - 4.0) < 0.1


def test_pitch_period():
    r = run(700, "flat_calm", {"markers": {"heel_release": 10.0, "pitch_impulse": 40.0}},
            pitch_deg=lambda t: np.where(t >= 40, np.sin(2 * math.pi * (t - 40) / 2.5), 0.0))
    v = M.m_pitch_period({"flat_calm": r}, "flat_calm")
    assert abs(v - 2.5) < 0.1


def tack_trace() -> M.Run:
    # 5 kn close-hauled, tack at 100 s: down to 3.5 kn at 106 s, back to 4.5 (90%) at 119.3 s;
    # TWA 42 -> -42 over 7 s: through the wind (sign change) 3.5 s after the helm goes over.
    def stw(t):
        v = np.full_like(t, 5.0)
        dip = (t >= 100) & (t < 106)
        v[dip] = 5.0 - 1.5 * (t[dip] - 100) / 6.0
        rec = (t >= 106) & (t < 126)
        v[rec] = 3.5 + 1.5 * (t[rec] - 106) / 20.0
        return v

    def heading(t):
        h = np.full_like(t, 318.0)
        turn = (t >= 100) & (t < 107)
        h[turn] = 318.0 + 90.0 * (t[turn] - 100) / 7.0
        h[t >= 107] = 408.0 % 360.0
        return h

    info = {"markers": {"tack_start": 100.0, "tack_through": 106.0, "turn_end": 106.5},
            "tack_t": [103.0]}
    return run(2000, "tack_jibe", info, sog_kn=stw, heading_deg=heading,
               twa_deg=lambda t: np.where(t < 103, 42.0 - 84.0 * np.clip((t - 100) / 7.0, 0, 1),
                                          42.0 - 84.0 * np.clip((t - 100) / 7.0, 0, 1)))


def test_tack_known_times():
    r = tack_trace()
    runs = {"tack_jibe": r}
    assert abs(M.m_tack_loss(runs, "tack_jibe") - 30.0) < 0.5
    assert abs(M.m_tack_recover(runs, "tack_jibe") - 12.9) < 0.2  # from the turn's end
    assert abs(M.m_tack_heading(runs, "tack_jibe") - 90.0) < 0.5
    assert abs(M.m_tack_turn(runs, "tack_jibe") - 3.5) < 0.2  # helm over to TWA sign change


def test_turn_circle_diameter():
    th = np.linspace(0, 4 * math.pi, 400)
    x, z = 12.0 * np.cos(th) + 5, 12.0 * np.sin(th) - 3
    assert abs(M.circle_diameter(x, z) - 24.0) < 1e-6


def test_gusts_counted():
    t = np.arange(0, 1200, 0.1)
    tws = 12.0 + 3.0 * (np.sin(2 * math.pi * t / 60.0) > 0.8)  # a 15 kn gust every 60 s
    count, span = M.gust_count(t, tws)
    assert span == 1200.0
    assert 18 <= count <= 20


def test_evaluate_marks_pass_and_fail():
    r = run(100, "standstill", {"markers": {}}, stw_kn=lambda t: t)
    targets = [{"id": "g", "ticket": 19, "scenario": "x", "metric": "grounding_events",
                "min": 0.0, "max": 0.0, "tolerance": 0.0}]
    runs = {"x": M.Run("x", r.cols, {"grounding_events": 1})}
    res = M.evaluate(targets, runs, {"x"})
    assert res[0]["passed"] is False and res[0]["value"] == 1.0
    runs["x"].info["grounding_events"] = 0
    assert M.evaluate(targets, runs, {"x"})[0]["passed"] is True
