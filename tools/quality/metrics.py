"""Behaviour metrics for the quality loop (#93).

Each metric reads the telemetry CSV (10 Hz, tests/helpers/telemetry.gd columns) and the JSON
summary a scenario run wrote into tests/quality/out/, and returns one number (or None when the
data needed is missing). evaluate() checks every target of quality_targets.tres.
"""

from __future__ import annotations

import csv
import json
import math
import os
from dataclasses import dataclass, field

import numpy as np

KN = 0.514444
BOAT_LENGTH_M = 9.75


@dataclass
class Run:
    """One scenario's telemetry: columns as float arrays (blank cells are NaN) and the JSON."""

    id: str
    cols: dict = field(default_factory=dict)
    info: dict = field(default_factory=dict)

    def __getitem__(self, name: str) -> np.ndarray:
        return self.cols[name]

    def has(self, name: str) -> bool:
        return name in self.cols and np.isfinite(self.cols[name]).any()

    @property
    def t(self) -> np.ndarray:
        return self.cols["t"]

    def marker(self, name: str) -> float | None:
        m = self.info.get("markers", {})
        return float(m[name]) if name in m else None

    def window(self, t0: float, t1: float) -> np.ndarray:
        return (self.t >= t0) & (self.t < t1)


def read_csv(path: str) -> dict:
    cols: dict[str, list] = {}
    with open(path, newline="") as f:
        reader = csv.DictReader(f)
        for name in reader.fieldnames or []:
            cols[name] = []
        for row in reader:
            for k, v in row.items():
                try:
                    cols[k].append(float(v))
                except (TypeError, ValueError):
                    cols[k].append(math.nan)
    return {k: np.asarray(v, dtype=float) for k, v in cols.items()}


def load_run(out_dir: str, scenario: str) -> Run | None:
    csv_path = os.path.join(out_dir, scenario + ".csv")
    json_path = os.path.join(out_dir, scenario + ".json")
    if not os.path.exists(csv_path):
        return None
    info = {}
    if os.path.exists(json_path):
        with open(json_path) as f:
            info = json.load(f)
    return Run(scenario, read_csv(csv_path), info)


# --- signal helpers ---


def rolling_mean(x: np.ndarray, n: int) -> np.ndarray:
    """Trailing mean over n samples (the first n - 1 use what there is)."""
    if n <= 1 or len(x) == 0:
        return x.copy()
    c = np.cumsum(np.insert(x, 0, 0.0))
    out = np.empty_like(x)
    for i in range(len(x)):
        lo = max(0, i + 1 - n)
        out[i] = (c[i + 1] - c[lo]) / (i + 1 - lo)
    return out


def zero_crossing_period(t: np.ndarray, x: np.ndarray, max_crossings: int = 6) -> float | None:
    """Period from the first zero crossings of x (linear interpolation): 2 x mean half-period."""
    s = np.sign(x)
    times = []
    for i in range(1, len(x)):
        if s[i - 1] != 0 and s[i] != 0 and s[i] != s[i - 1]:
            f = x[i - 1] / (x[i - 1] - x[i])
            times.append(t[i - 1] + f * (t[i] - t[i - 1]))
            if len(times) >= max_crossings:
                break
    if len(times) < 3:
        return None
    return float(2.0 * np.mean(np.diff(times)))


def unwrap_deg(a: np.ndarray) -> np.ndarray:
    return np.degrees(np.unwrap(np.radians(a)))


def circle_diameter(x: np.ndarray, z: np.ndarray) -> float | None:
    """Least-squares (Kasa) circle fit; the diameter in metres."""
    if len(x) < 10:
        return None
    a = np.column_stack([x, z, np.ones_like(x)])
    b = x * x + z * z
    sol, *_ = np.linalg.lstsq(a, b, rcond=None)
    cx, cz = sol[0] / 2.0, sol[1] / 2.0
    r = math.sqrt(max(sol[2] + cx * cx + cz * cz, 0.0))
    return 2.0 * r


def close_hauled_mask(r: Run, full_sail: bool = True) -> np.ndarray:
    """Steady close-hauled rows: |TWA| 30-55, not turning, no reef change, sails set."""
    twa = np.abs(r["twa_deg"])
    m = (twa > 30.0) & (twa < 55.0) & (np.abs(r["yaw_rate_dps"]) < 1.5) & (r["stw_kn"] > 1.0)
    if full_sail:
        m &= (r["reef"] == 0) & (r["furl"] >= 0.98)
    # Not within 30 s after a tack (still accelerating, heel overshoots).
    for tt in tack_times(r):
        m &= ~((r.t >= tt - 2.0) & (r.t < tt + 30.0))
    return m


def tack_times(r: Run) -> list[float]:
    if "tack_t" in r.info:
        return [float(x) for x in r.info["tack_t"]]
    return [float(e["t"]) for e in r.info.get("tack_events", [])]


# --- metrics: name -> fn(runs, scenario) ---


def m_gust_factor(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None:
        return None
    tws = r["tws_kn"]
    s3 = rolling_mean(tws, 30)
    ratios = []
    for t0 in np.arange(r.t[0], r.t[-1] - 599.0, 600.0):
        w = r.window(t0, t0 + 600.0)
        if w.sum() < 5000:
            continue
        ratios.append(float(s3[w].max() / tws[w].mean()))
    return float(np.mean(ratios)) if ratios else None


def gust_count(t: np.ndarray, tws: np.ndarray) -> tuple[int, float]:
    s3 = rolling_mean(tws, 30)
    count, span = 0, 0.0
    for t0 in np.arange(t[0], t[-1] - 599.0, 600.0):
        w = (t >= t0) & (t < t0 + 600.0)
        mean = tws[w].mean()
        on = False
        for v in s3[w]:
            if not on and v > 1.12 * mean:
                on = True
                count += 1
            elif on and v < 1.05 * mean:
                on = False
        span += 600.0
    return count, span


def m_gust_interval(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None:
        return None
    count, span = gust_count(r.t, r["tws_kn"])
    if span <= 0.0:
        return None
    return span / count if count > 0 else float("inf")


def m_wind_shift(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or not r.has("wind_from_deg"):
        return None
    d60 = rolling_mean(unwrap_deg(r["wind_from_deg"]), 600)
    swings = []
    for t0 in np.arange(r.t[0] + 60.0, r.t[-1] - 179.0, 60.0):
        w = r.window(t0, t0 + 180.0)
        if w.sum() > 100:
            swings.append(float(d60[w].max() - d60[w].min()))
    return float(np.mean(swings)) if swings else None


def m_polar_match(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None:
        return None
    legs = r.info.get("legs", [])
    if not legs:
        return None
    worst = 0.0
    for leg in legs:
        polar = float(leg["polar_kn"])
        if polar <= 0:
            continue
        dev = 100.0 * (float(leg["mean_stw_kn"]) / polar - 1.0)
        if abs(dev) > abs(worst):
            worst = dev
    return worst


def _heel_point(rs: list) -> tuple[float, float] | None:
    """(mean TWS kn, mean |heel| deg) over the steady close-hauled full-sail rows of the runs."""
    tws, heel = [], []
    for r in rs:
        if r is None:
            continue
        m = close_hauled_mask(r)
        if r.id == "triangle_18":
            first_reef = np.argmax(r["reef"] > 0) if (r["reef"] > 0).any() else len(r.t)
            m &= np.arange(len(r.t)) < first_reef
        tws.extend(r["tws_kn"][m])
        heel.extend(np.abs(r["heel_deg"][m]))
    if len(tws) < 50:
        return None
    return float(np.mean(tws)), float(np.mean(heel))


def _interp(p0: tuple, p1: tuple, x: float) -> float | None:
    if p0 is None or p1 is None or abs(p1[0] - p0[0]) < 0.5:
        return None
    return p0[1] + (p1[1] - p0[1]) * (x - p0[0]) / (p1[0] - p0[0])


def m_heel_upwind_10(runs: dict, sc: str) -> float | None:
    p6 = _heel_point([runs.get("triangle_06")])
    p12 = _heel_point([runs.get("triangle_12"), runs.get("tack_jibe")])
    return _interp(p6, p12, 10.0)


def m_heel_upwind_16(runs: dict, sc: str) -> float | None:
    """Close-hauled full-sail heel at 16 kn. Auto-sail reefs the 18 kn run 6 s in (reef1_kn
    16), before any steady close-hauled sailing, so the rows come from every full-sail
    close-hauled stretch (triangle_12 and tack_jibe, whose gusts reach 16-17 kn, plus any
    pre-reef triangle_18 rows): heel fitted as a + b x TWS^2 (heeling moment ~ wind^2) and
    read at 16 kn. None when the fit has no samples above 15 kn."""
    tws, heel = [], []
    for s in ("triangle_12", "tack_jibe", "triangle_18"):
        r = runs.get(s)
        if r is None:
            continue
        m = close_hauled_mask(r)
        if s == "triangle_18":
            first_reef = np.argmax(r["reef"] > 0) if (r["reef"] > 0).any() else len(r.t)
            m &= np.arange(len(r.t)) < first_reef
        # 3 s means: the heel answers a gust within a roll period.
        tws.extend(rolling_mean(r["tws_kn"], 30)[m])
        heel.extend(np.abs(r["heel_deg"])[m])
    tws, heel = np.asarray(tws), np.asarray(heel)
    if len(tws) < 200 or (tws > 15.0).sum() < 20:
        return None
    b, a = np.polyfit(tws * tws, heel, 1)
    return float(a + b * 16.0 * 16.0)


def m_heel_max(runs: dict, sc: str) -> float | None:
    vals = []
    for s in ("triangle_12", "triangle_18", "triangle_23"):
        r = runs.get(s)
        if r is not None:
            vals.append(float(np.nanmax(np.abs(r["heel_deg"]))))
    return max(vals) if vals else None


def m_accel(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or "polar" not in runs:
        return None
    w = r.window(60.0, 120.0)
    tws = float(r["tws_kn"][w].mean())
    target = 0.9 * polar_speed(runs["polar"], tws, float(r.info.get("twa_deg", 90.0)))
    hit = np.nonzero(r["stw_kn"] >= target)[0]
    return float(r.t[hit[0]] - r.t[0]) if len(hit) else None


def polar_speed(polar: dict, tws: float, twa: float) -> float:
    """Polar boat speed (kn), bilinear in the describe table (TWS rows, TWA every 2 deg)."""
    keys = sorted(polar, key=float)
    xs = [float(k) for k in keys]
    vals = [float(np.interp(abs(twa), polar[k]["twa"], polar[k]["kn"])) for k in keys]
    return float(np.interp(tws, xs, vals))


def _tack(r: Run) -> dict | None:
    """#36's tack measures (tests/test_boat_physics.gd test_tack): bow through the wind =
    helm over to TWA changing sign; loss = lowest SOG vs the 10 s before; back to 90% of that
    SOG counted from the end of the turn (heading within 5 deg of the new course); heading
    change between steady close-hauled before and 20-40 s after the turn."""
    t0 = r.marker("tack_start")
    t_end = r.marker("turn_end")
    if t0 is None or t_end is None:
        return None
    before = r.window(t0 - 10.0, t0)
    v0 = float(r["sog_kn"][before].mean())
    after = r.window(t0, t0 + 40.0)
    sign0 = np.sign(np.mean(r["twa_deg"][before]))
    flip = np.nonzero(after & (np.sign(r["twa_deg"]) != sign0))[0]
    turn = float(r.t[flip[0]] - t0) if len(flip) else None
    low = float(r["sog_kn"][after].min())
    back_rows = np.nonzero((r.t >= t_end) & (r["sog_kn"] >= 0.9 * v0))[0]
    recover = float(r.t[back_rows[0]] - t_end) if len(back_rows) else None
    hd = unwrap_deg(r["heading_deg"])
    steady = r.window(t_end + 20.0, t_end + 40.0)
    heading = abs(float(np.mean(hd[steady])) - float(np.mean(hd[before]))) if steady.any() else None
    return {"turn": turn, "loss": 100.0 * (1.0 - low / v0), "recover": recover, "heading": heading}


def m_tack_turn(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    k = _tack(r) if r else None
    return k["turn"] if k else None


def m_tack_loss(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    k = _tack(r) if r else None
    return k["loss"] if k else None


def m_tack_recover(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    k = _tack(r) if r else None
    return k["recover"] if k else None


def m_tack_heading(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    k = _tack(r) if r else None
    return k["heading"] if k else None


def m_coast(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or r.marker("coast_start") is None:
        return None
    w = r.t >= r.marker("coast_start")
    t, v = r.t[w], r["stw_kn"][w]
    start = np.nonzero(v <= 6.0)[0]
    if not len(start):
        return None
    end = np.nonzero(v[start[0] :] < 2.0)[0]
    if not len(end):
        return None
    return float(t[start[0] + end[0]] - t[start[0]])


def m_leeway(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None:
        return None
    m = close_hauled_mask(r, full_sail=False)
    return float(np.mean(np.abs(r["leeway_deg"][m]))) if m.sum() > 50 else None


def m_helm(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None:
        return None
    heel = np.abs(r["heel_deg"])
    m = close_hauled_mask(r, full_sail=False) & (heel >= 12.0) & (heel <= 18.0)
    return float(np.mean(np.abs(r["rudder_deg"][m]))) if m.sum() > 50 else None


def _phase_speed(r: Run, t0: float, t1: float) -> float:
    return float(r["stw_kn"][r.window(t1 - 20.0, t1)].mean())


def _trim_loss(r: Run, phase: str) -> float | None:
    a, b, c = r.marker("trimmed"), r.marker("over"), r.marker("under")
    if None in (a, b, c):
        return None
    ps = float(r.info.get("phase_s", 60.0))
    v_trim = _phase_speed(r, a, b)
    v = _phase_speed(r, b, c) if phase == "over" else _phase_speed(r, c, c + ps)
    return 100.0 * (1.0 - v / v_trim)


def m_trim_loss_over(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    return _trim_loss(r, "over") if r else None


def m_trim_loss_under(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    return _trim_loss(r, "under") if r else None


def m_flog(runs: dict, sc: str) -> float | None:
    """Worst delay from a sail's AoA going under 4 deg to its luffing flag (10 Hz rows)."""
    r = runs.get(sc)
    if r is None:
        return None
    worst, seen = 0.0, False
    for aoa_col, luff_col in (("main_aoa_deg", "main_luff"), ("jib_aoa_deg", "jib_luff")):
        aoa, luff, t = np.abs(r[aoa_col]), r[luff_col], r.t
        under = aoa < 4.0
        for i in range(1, len(t)):
            if under[i] and not under[i - 1]:
                seen = True
                j = i
                while j < len(t) and luff[j] < 0.5 and under[j]:
                    j += 1
                if j < len(t) and luff[j] >= 0.5:
                    worst = max(worst, float(t[j] - t[i]))
                elif j < len(t):
                    pass  # AoA rose again before the flag: no luff to show
                else:
                    worst = max(worst, float(t[-1] - t[i]))
    return worst if seen else None


def m_motor_speed(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or r.marker("turn_start") is None:
        return None
    t = r.marker("turn_start")
    return float(r["sog_kn"][r.window(t - 10.0, t)].mean())


def m_turn_circle(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or r.marker("turn_start") is None or r.marker("turn_end") is None:
        return None
    w = r.window(r.marker("turn_start") + 20.0, r.marker("turn_end"))
    return circle_diameter(r["x"][w], r["z"][w])


def m_motor_stop(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or r.marker("astern_start") is None or r.marker("stopped") is None:
        return None
    w = r.window(r.marker("astern_start"), r.marker("stopped") + 0.05)
    x, z = r["x"][w], r["z"][w]
    return float(np.sum(np.hypot(np.diff(x), np.diff(z))))


def m_roll_period(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or r.marker("heel_release") is None:
        return None
    t0 = r.marker("heel_release")
    end = r.marker("pitch_impulse") or (t0 + 30.0)
    w = r.window(t0, end)
    return zero_crossing_period(r.t[w], r["heel_deg"][w])


def m_pitch_period(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or r.marker("pitch_impulse") is None or not r.has("pitch_deg"):
        return None
    t0 = r.marker("pitch_impulse")
    w = r.window(t0, t0 + 20.0)
    p = r["pitch_deg"][w]
    base = float(np.mean(r["pitch_deg"][r.window(t0 - 5.0, t0)]))
    return zero_crossing_period(r.t[w], p - base)


def m_bobbing(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or not r.has("heave_m"):
        return None
    return float(np.nanmax(np.abs(r["heave_m"])))


def m_grounding_events(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or "grounding_events" not in r.info:
        return None
    return float(r.info["grounding_events"])


def m_tour_stops_missed(runs: dict, sc: str) -> float | None:
    """#74: named stops of a scripted tour the boat never reached (script result)."""
    r = runs.get(sc)
    if r is None or "stops_missed" not in r.info:
        return None
    return float(r.info["stops_missed"])


# --- weather_cycle (#45): water targets (#34) and the weather ramp ---

WATER_TABLE_KN = [6.0, 12.0, 18.0, 23.0]
WATER_HS_M = [0.2, 0.6, 1.2, 2.0]
WATER_TP_LO_S = [2.0, 3.0, 4.0, 5.0]  # band lo .. lo + 1 s
SEA_WINDOW_S = 300.0  # each kind's last 5 min
JUMP_SHARE = 0.05  # no change between samples over 5% of the full scale
SKY_SCALE = 1.0  # sky brightness (luminance) and light: 0..1
RAIN_SCALE = 1.0
FOG_SCALE = 0.012  # the densest kind's fog (hurricane)
SEA_REACH_TOL = 0.15  # sea_scale within 15% of what the wind asks for
VIS_TOL = 0.005  # blended visuals at the kind's value (fog: relative)


def weather_segments(r: Run) -> list[dict]:
    """Each kind of the weather_cycle run with its start and end time (sim s)."""
    kinds = r.info.get("kinds", [])
    kind_s = float(r.info.get("kind_s", 600.0))
    out = []
    for k in kinds:
        d = dict(k)
        d["t0"] = float(k["t"])
        d["t1"] = float(k["t"]) + kind_s
        out.append(d)
    return out


def _sea_rows(r: Run, seg: dict) -> tuple[np.ndarray, float] | None:
    """The water height at the boat over the kind's last 5 min and the mean TWS there (the
    weather_cycle boat is held on a mooring, so there is no Doppler shift).

    None when the kind's wind is outside the 6-23 kn table (stormy, hurricane: no target) or
    when the sea is still catching up with the wind in that window (mean sea_scale more than
    SEA_REACH_TOL off what the wind asks for: the sunny after the hurricane; the weather_ramp
    metric checks the catching up)."""
    m = r.window(seg["t1"] - SEA_WINDOW_S, seg["t1"])
    if m.sum() < 100 or not r.has("water_h_m"):
        return None
    tws = float(np.nanmean(r["tws_kn"][m]))
    if tws < WATER_TABLE_KN[0] or tws > WATER_TABLE_KN[-1]:
        return None
    if r.has("wx_sea_scale"):
        want = _sea_target(r, r["tws_kn"][m])
        if abs(float(np.mean(r["wx_sea_scale"][m])) / want - 1.0) > SEA_REACH_TOL:
            return None
    return r["water_h_m"][m], tws


def _sea_target(r: Run, tws_kn: np.ndarray) -> float:
    """Mean sea_scale the wind at the boat asks for (#34's law) over these rows."""
    ref = float(r.info.get("sea_ref_wind_mps", 7.0))
    ex = float(r.info.get("sea_wind_exponent", 2.0))
    lo = float(r.info.get("sea_scale_min", 0.15))
    hi = float(r.info.get("sea_scale_max", 7.0))
    return float(np.mean(np.clip((tws_kn * KN / ref) ** ex, lo, hi)))


def m_water_hs(runs: dict, sc: str) -> float | None:
    """Worst kind: significant wave height (4 x std of the height at the boat) vs the table,
    interpolated by the kind's mean TWS, in percent."""
    r = runs.get(sc)
    if r is None:
        return None
    worst = None
    for seg in weather_segments(r):
        rows = _sea_rows(r, seg)
        if rows is None:
            continue
        h, tws = rows
        hs = 4.0 * float(np.nanstd(h))
        want = float(np.interp(tws, WATER_TABLE_KN, WATER_HS_M))
        err = (hs / want - 1.0) * 100.0
        if worst is None or abs(err) > abs(worst):
            worst = err
    return worst


def peak_period(h: np.ndarray, dt: float = 0.1) -> float | None:
    """Peak period (s) of a height series: the largest bin of its Hann-windowed spectrum in
    0.05-1 Hz."""
    x = np.asarray(h, dtype=float)
    x = x[np.isfinite(x)]
    if len(x) < 64:
        return None
    x = (x - x.mean()) * np.hanning(len(x))
    p = np.abs(np.fft.rfft(x)) ** 2
    f = np.fft.rfftfreq(len(x), dt)
    band = (f >= 0.05) & (f <= 1.0)
    if not band.any():
        return None
    return float(1.0 / f[band][np.argmax(p[band])])


def m_water_tp(runs: dict, sc: str) -> float | None:
    """Worst kind: distance (s) of the peak period outside its band (negative below, positive
    above, 0 inside), the band interpolated by the kind's mean TWS."""
    r = runs.get(sc)
    if r is None:
        return None
    worst = None
    for seg in weather_segments(r):
        rows = _sea_rows(r, seg)
        if rows is None:
            continue
        h, tws = rows
        tp = peak_period(h)
        if tp is None:
            continue
        lo = float(np.interp(tws, WATER_TABLE_KN, WATER_TP_LO_S))
        d = tp - (lo + 1.0) if tp > lo + 1.0 else (tp - lo if tp < lo else 0.0)
        if worst is None or abs(d) > abs(worst):
            worst = d
    return worst


def _first_reach(t: np.ndarray, ok: np.ndarray) -> float | None:
    """First time from which ok holds to the end."""
    if len(ok) == 0 or not ok[-1]:
        return None
    bad = np.where(~ok)[0]
    return float(t[0]) if len(bad) == 0 else float(t[min(bad[-1] + 1, len(t) - 1)])


def weather_ramp_failures(r: Run) -> list[str]:
    """Each kind: the base wind at its speed within the wind ramp; the blended rain, darkness,
    cloud, overcast, fog and light at the kind's values within the blend time (1 / blend rate);
    the sea at what the wind at the boat asks for within the wind ramp + 3 sea time constants
    (within 15% of it, or of the change when that is larger).
    Whole run: no sample-to-sample change over 5% of full scale in sky brightness, light, fog
    density or rain. Returns one line per failure."""
    fails = []
    segs = weather_segments(r)
    if not segs or not r.has("wx_rain"):
        return ["no weather telemetry"]
    ramp = float(r.info.get("wind_ramp_s", 90.0))
    blend_s = 1.0 / float(r.info.get("blend_per_s", 0.03))
    tau = float(r.info.get("sea_tau_s", 120.0))
    for seg in segs:
        m = r.window(seg["t0"], seg["t1"])
        t = r.t[m]
        name = seg["id"] + "@" + str(int(seg["t0"]))
        wind_ok = np.abs(r["wx_base_kn"][m] - seg["wind_kn"]) <= 0.1
        tw = _first_reach(t, wind_ok)
        if tw is None or tw - seg["t0"] > ramp + 0.5:
            fails.append(f"{name}: wind not at {seg['wind_kn']} kn by {ramp:.0f} s")
        for col, key in (("wx_rain", "rain"), ("wx_dark", "dark"), ("wx_cloud", "cloud"),
                         ("wx_overcast", "overcast"), ("wx_light", "light"), ("wx_fog", "fog")):
            tol = VIS_TOL * (seg[key] if col == "wx_fog" else 1.0)
            tv = _first_reach(t, np.abs(r[col][m] - seg[key]) <= tol + 1e-9)
            if tv is None or tv - seg["t0"] > blend_s + 0.5:
                fails.append(f"{name}: {key} not at {seg[key]} by {blend_s:.1f} s")
        target = _sea_target(r, r["tws_kn"][m][t >= seg["t1"] - SEA_WINDOW_S])
        sea_at = seg["t0"] + ramp + 3.0 * tau
        k = np.searchsorted(t, sea_at)
        if k >= len(t) or k == 0:
            fails.append(f"{name}: run too short for the sea check")
        else:
            sea = r["wx_sea_scale"][m]
            # Within 15% of the target, or of the change after a big one (3 time constants
            # cover 95% of it: 7 -> 0.7 after the hurricane is still 0.33 off at 450 s).
            scale = max(target, abs(float(sea[0]) - target))
            dev = float(np.max(np.abs(sea[k:] - target)) / scale)
            if dev > SEA_REACH_TOL:
                fails.append(f"{name}: sea_scale {dev:.0%} off {target:.2f} after {sea_at - seg['t0']:.0f} s")
    for col, scale in (("wx_sky", SKY_SCALE), ("wx_light", SKY_SCALE), ("wx_fog", FOG_SCALE),
                       ("wx_rain", RAIN_SCALE)):
        d = np.abs(np.diff(r[col]))
        if len(d) and float(np.nanmax(d)) > JUMP_SHARE * scale:
            fails.append(f"{col}: jump {float(np.nanmax(d)):.4f} between samples")
    return fails


def m_weather_ramp(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or not r.info.get("kinds"):
        return None
    return float(len(weather_ramp_failures(r)))



# --- day_24h (#46): sunrise and sunset, the light curve ---

RISE_ZENITH_DEG = 90.833
LIGHT_JUMP = 0.05  # no change between samples over 5% of full scale


def solar_event_hour(doy: int, kind: str, lat: float, lon: float, tz: float) -> float:
    """Local hour of sunrise or sunset (NOAA general solar position, written here apart from
    SunCalc): the declination and equation of time are taken at the event's own hour."""
    h = 12.0
    for _ in range(2):
        g = 2.0 * math.pi / 365.0 * (doy - 1 + (h - tz - 12.0) / 24.0)
        eqt = 229.18 * (0.000075 + 0.001868 * math.cos(g) - 0.032077 * math.sin(g)
                        - 0.014615 * math.cos(2 * g) - 0.040849 * math.sin(2 * g))
        decl = (0.006918 - 0.399912 * math.cos(g) + 0.070257 * math.sin(g)
                - 0.006758 * math.cos(2 * g) + 0.000907 * math.sin(2 * g)
                - 0.002697 * math.cos(3 * g) + 0.00148 * math.sin(3 * g))
        la = math.radians(lat)
        x = (math.cos(math.radians(RISE_ZENITH_DEG)) / (math.cos(la) * math.cos(decl))
             - math.tan(la) * math.tan(decl))
        ha = math.degrees(math.acos(max(-1.0, min(1.0, x))))
        sign = 1.0 if kind == "sunrise" else -1.0
        h = (720.0 - 4.0 * (lon + sign * ha) - eqt + 60.0 * tz) / 60.0
    return h


def sun_crossings(r: Run) -> list[tuple[str, float]]:
    """(kind, game time s) where the simulated sun elevation crosses -0.833 deg, interpolated."""
    if not r.has("sun_elev_deg") or not r.has("game_time_s"):
        return []
    e = r["sun_elev_deg"] + (RISE_ZENITH_DEG - 90.0)
    gt = r["game_time_s"]
    out = []
    for i in np.where(np.sign(e[:-1]) != np.sign(e[1:]))[0]:
        if not (np.isfinite(e[i]) and np.isfinite(e[i + 1])) or e[i] == e[i + 1]:
            continue
        f = e[i] / (e[i] - e[i + 1])
        out.append(("sunrise" if e[i + 1] > e[i] else "sunset", float(gt[i] + f * (gt[i + 1] - gt[i]))))
    return out


def sun_time_errors(r: Run) -> list[float]:
    """Game minutes between each simulated sunrise / sunset and the latitude formula's."""
    info = r.info
    lat, lon = float(info.get("lat_deg", 15.0)), float(info.get("lon_deg", -61.0))
    tz = float(info.get("tz_h", round(lon / 15.0)))
    start = int(info.get("start_day_of_year", 60))
    errs = []
    for kind, t in sun_crossings(r):
        day = int(t // 86400.0) + 1
        doy = (start + day - 2) % 365 + 1
        want = (day - 1) * 86400.0 + solar_event_hour(doy, kind, lat, lon, tz) * 3600.0
        errs.append((t - want) / 60.0)
    return errs


def m_sun_times(runs: dict, sc: str) -> float | None:
    """Worst |error| (game minutes) of sunrise and sunset; None unless both were seen."""
    r = runs.get(sc)
    if r is None:
        return None
    kinds = {k for k, _ in sun_crossings(r)}
    if kinds != {"sunrise", "sunset"}:
        return None
    return float(max(abs(e) for e in sun_time_errors(r)))


def light_curve_failures(r: Run) -> list[str]:
    """The day/night light level ("light", SunCalc.light_level): never under the night floor
    (never fully black) and no sample-to-sample jump over 5% of full scale."""
    if not r.has("light"):
        return ["no light telemetry"]
    light = r["light"][np.isfinite(r["light"])]
    floor = float(r.info.get("night_floor", 0.04))
    fails = []
    if float(light.min()) < floor - 1e-4:
        fails.append(f"light {float(light.min()):.4f} under the floor {floor}")
    d = np.abs(np.diff(light))
    if len(d) and float(d.max()) > LIGHT_JUMP:
        fails.append(f"light: jump {float(d.max()):.4f} between samples")
    return fails


def m_light_curve(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None:
        return None
    return float(len(light_curve_failures(r)))


# #47: the mean luminance (0..1) of the top third of a day_24h still (the sky). The
# sunset still is the golden hour one, 17:30, with the sun low and the sky warm.
SKY_STILLS = {"sky_luma_noon": "h1200", "sky_luma_sunset": "h1815", "sky_luma_night": "h2100"}
STILL_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "tests",
                         "quality", "out")


def sky_luma(path: str) -> float | None:
    """Mean luminance of the top third of the image at path; None when it does not exist."""
    if not os.path.exists(path):
        return None
    import image_checks

    lum = image_checks.luminance(image_checks.load(path))
    return float(lum[: lum.shape[0] // 3].mean())


def _sky_metric(name: str):
    def fn(runs: dict, sc: str) -> float | None:
        return sky_luma(os.path.join(STILL_DIR, sc, SKY_STILLS[name] + ".png"))

    return fn


# --- squall_pass (#49): the front's wind jump, its veer, the reef before it ---

SQUALL_RISE_KN = (8.0, 15.0)
SQUALL_VEER_DEG = (10.0, 30.0)
SQUALL_PRE_S = 30.0  # the wind before the front: this many seconds up to the "front" marker
SQUALL_JUMP_S = (22.0, 30.0)  # the wind after it: the jump is complete, still within 30 s


def _circ_mean_deg(a: np.ndarray) -> float:
    r = np.deg2rad(a)
    return float(np.rad2deg(np.arctan2(np.mean(np.sin(r)), np.mean(np.cos(r)))))


def squall_front_failures(r: Run) -> list[str]:
    """The squall front at the boat (marker "front" = the first speed jump reaching it): the TWS
    rises 8-15 kn and the wind veers (clockwise) 10-30 deg, mean of the 30 s before against the
    mean of 22-30 s after; and the reef is in by the front when the wind it brings (TWS x
    (1 + the cell's boost), from the run's JSON) is over a reef line. One line per failure."""
    tf = r.marker("front")
    if tf is None:
        return ["the front never reached the boat"]
    pre = r.window(tf - SQUALL_PRE_S, tf)
    post = r.window(tf + SQUALL_JUMP_S[0], tf + SQUALL_JUMP_S[1])
    if not pre.any() or not post.any():
        return ["run too short around the front"]
    fails = []
    tws0 = float(np.mean(r["tws_kn"][pre]))
    rise = float(np.mean(r["tws_kn"][post])) - tws0
    if not SQUALL_RISE_KN[0] <= rise <= SQUALL_RISE_KN[1]:
        fails.append(f"TWS rose {rise:.1f} kn (want {SQUALL_RISE_KN[0]:.0f}-{SQUALL_RISE_KN[1]:.0f})")
    d0 = _circ_mean_deg(r["wind_from_deg"][pre])
    veer = (_circ_mean_deg(r["wind_from_deg"][post]) - d0 + 180.0) % 360.0 - 180.0
    if not SQUALL_VEER_DEG[0] <= veer <= SQUALL_VEER_DEG[1]:
        fails.append(f"wind veered {veer:.1f} deg (want {SQUALL_VEER_DEG[0]:.0f}-{SQUALL_VEER_DEG[1]:.0f})")
    peak = tws0 * (1.0 + float(r.info.get("boost", 0.0)))
    need = 2 if peak >= float(r.info.get("reef2_kn", 21.0)) else (
        1 if peak >= float(r.info.get("reef1_kn", 16.0)) else 0)
    k = int(np.searchsorted(r.t, tf))
    reef = int(r["reef"][min(k, len(r.t) - 1)])
    if reef < need:
        fails.append(f"reef {reef} at the front, want {need} (the squall brings {peak:.0f} kn)")
    return fails


def m_squall_front(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    if r is None or not r.has("tws_kn"):
        return None
    return float(len(squall_front_failures(r)))


# --- lee_sail (#54): wind shadow of Mount Ashby ---


def lee_ratio(r: Run, col: str) -> float | None:
    """Mean of col in the lee leg (lee_in..lee_out) / its mean in the open leg (open_in..open_out)."""
    o0, o1 = r.marker("open_in"), r.marker("open_out")
    l0, l1 = r.marker("lee_in"), r.marker("lee_out")
    if None in (o0, o1, l0) or not r.has(col):
        return None
    if l1 is None:
        l1 = float(r.t[-1]) + 1.0
    open_ = r[col][r.window(o0, o1)]
    lee = r[col][r.window(l0, l1)]
    if len(open_) == 0 or len(lee) == 0 or np.nanmean(open_) <= 0.0:
        return None
    return float(np.nanmean(lee) / np.nanmean(open_))


def m_lee_tws(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    return None if r is None else lee_ratio(r, "tws_kn")


def m_lee_stw(runs: dict, sc: str) -> float | None:
    r = runs.get(sc)
    return None if r is None else lee_ratio(r, "stw_kn")


def m_wildlife_ms(runs: dict, sc: str) -> float | None:
    """#61: the marine life cost of one frame (sim step + fish schools, ms) the scenario script
    measured (wall clock, headless): the 99.9th percentile, so a busy machine's single slow
    frames do not count (#115)."""
    r = runs.get(sc)
    if r is None or "wildlife_ms_p999" not in r.info:
        return None
    return float(r.info["wildlife_ms_p999"])


def _info_metric(key: str):
    """A number the scenario script put in its JSON result (#55: dock_smoke)."""
    def fn(runs: dict, sc: str) -> float | None:
        r = runs.get(sc)
        if r is None or key not in r.info or r.info[key] is None:
            return None
        v = float(r.info[key])
        return None if v < 0 else v
    return fn


SAVE_LOAD_MARKERS = ("gate_calder", "docked_calder", "paid", "cast_off_calder")


def m_save_load_gap(runs: dict, sc: str) -> float | None:
    """#57: dock_smoke_save saves and loads right after the Palm Cay cast off; the largest
    difference (s) between its later markers and the same markers of the unbroken dock_smoke run
    (both must run in the same quality call). inf when a marker is missing in one run only."""
    r, base = runs.get(sc), runs.get("dock_smoke")
    if r is None or base is None or r.marker("save_load") is None:
        return None
    gap = abs(r.marker("cast_off_palm") - base.marker("cast_off_palm"))
    for name in SAVE_LOAD_MARKERS:
        a, b = r.marker(name), base.marker(name)
        if a is None and b is None:
            continue
        if a is None or b is None:
            return math.inf
        gap = max(gap, abs(a - b))
    return gap


def m_not_yet(runs: dict, sc: str) -> float | None:
    """Metrics whose scenario needs a later ticket: that ticket implements them."""
    return None


METRICS = {
    "gust_factor": m_gust_factor,
    "gust_interval": m_gust_interval,
    "wind_shift": m_wind_shift,
    "polar_match": m_polar_match,
    "heel_upwind_10": m_heel_upwind_10,
    "heel_upwind_16": m_heel_upwind_16,
    "heel_max": m_heel_max,
    "accel": m_accel,
    "tack_turn": m_tack_turn,
    "tack_loss": m_tack_loss,
    "tack_recover": m_tack_recover,
    "tack_heading": m_tack_heading,
    "coast": m_coast,
    "leeway": m_leeway,
    "helm": m_helm,
    "trim_loss_over": m_trim_loss_over,
    "trim_loss_under": m_trim_loss_under,
    "flog": m_flog,
    "motor_speed": m_motor_speed,
    "turn_circle": m_turn_circle,
    "motor_stop": m_motor_stop,
    "roll_period": m_roll_period,
    "pitch_period": m_pitch_period,
    "bobbing": m_bobbing,
    "grounding_events": m_grounding_events,
    "tour_stops_missed": m_tour_stops_missed,
    "water_hs": m_water_hs,
    "water_tp": m_water_tp,
    "weather_ramp": m_weather_ramp,
    "sun_times": m_sun_times,
    "light_curve": m_light_curve,
    "squall_front": m_squall_front,
    "lee_tws": m_lee_tws,
    "lee_stw": m_lee_stw,
    "wildlife_ms": m_wildlife_ms,
    "docks_completed": _info_metric("docks_completed"),
    "dock_time": _info_metric("dock_time_s"),
    "marina_dock_time": _info_metric("marina_dock_time_s"),
    "hull_contact_events": _info_metric("hull_contact_events"),
    "contract_delivered": _info_metric("contract_delivered"),
    "contract_pay_gap": _info_metric("contract_pay_gap"),
    "save_load_gap": m_save_load_gap,
    "passage_completed": _info_metric("passage_completed"),
    "route_arrived": _info_metric("route_arrived"),  # #120
    "passage_wall_s": _info_metric("passage_wall_s"),
    "passage_end_diff": _info_metric("end_state_diff"),
    "warp_end_diff": _info_metric("warp_end_diff"),
    "warp_wall_s": _info_metric("warp_wall_s"),
    "warp_drop_squall": _info_metric("warp_drop_squall"),
    "boost_ground_ratio": _info_metric("boost_ground_ratio"),  # #135
    "ice_handover": _info_metric("ice_handover"),
    "ice_handover_dist_m": _info_metric("ice_handover_dist_m"),
    "ice_contacts_auto": _info_metric("ice_contacts_auto"),
    "ice_passage_stop": _info_metric("ice_passage_stop"),
    "ice_step_ms": _info_metric("ice_step_ms"),
    "ice_visual_ms": _info_metric("ice_visual_ms"),
    "storm_set": _info_metric("storm_set_s"),
    "storm_heel_under_30": _info_metric("heel_under_30"),
    "storm_knockdowns": _info_metric("knockdowns"),
    "heave_to_stw": _info_metric("heave_to_stw_kn"),
    "heave_to_twa": _info_metric("heave_to_twa_deg"),
    "heave_to_heading": _info_metric("heave_to_heading_dev_deg"),
    "heave_to_share": _info_metric("heave_to_share"),
    "traffic_ai_contacts": _info_metric("ai_contacts"),
    "traffic_ai_groundings": _info_metric("ai_groundings"),
    "traffic_roles_wrong": _info_metric("encounters_wrong"),
    "traffic_trips": _info_metric("trips"),
    "ferry_late_s": _info_metric("ferry_late_s"),
    "channel_marks_wrong": _info_metric("channel_wrong"),
    "enc_count": _info_metric("enc_count"),
    "enc_gap_min_s": _info_metric("enc_gap_min_s"),
    "enc_repeats": _info_metric("enc_repeats"),
    "enc_in_quiet": _info_metric("enc_in_quiet"),
    "enc_boat_cpa_min_m": _info_metric("enc_boat_cpa_min_m"),
    "enc_contacts": _info_metric("enc_contacts"),
    **{k: _sky_metric(k) for k in SKY_STILLS},
}


def evaluate(targets: list, runs: dict, scenarios: set) -> list:
    """One result per target whose scenario ran: value, pass, and the target's fields."""
    out = []
    for tg in targets:
        if tg["scenario"] not in scenarios:
            continue
        fn = METRICS.get(tg["metric"])
        value = None
        error = ""
        if fn is None:
            error = "unknown metric"
        else:
            try:
                value = fn(runs, tg["scenario"])
            except Exception as e:  # a broken metric fails its target, it does not stop the run
                error = f"{type(e).__name__}: {e}"
        ok = value is not None and math.isfinite(value) and tg["min"] <= value <= tg["max"]
        res = dict(tg)
        res.update(value=value, passed=bool(ok), error=error or ("no data" if value is None else ""))
        out.append(res)
    return out
