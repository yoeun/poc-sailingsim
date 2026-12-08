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


def weather_run(jump: bool = False) -> M.Run:
    """Two kinds, 600 s each: sunny 11 kn then rain 18 kn, ideal ramps (ticket 13)."""
    n = 12000
    t = np.arange(n) * 0.1
    kinds = [
        {"id": "sunny", "t": 0.0, "wind_kn": 11.0, "cloud": 0.05, "overcast": 0.0, "dark": 0.0,
         "rain": 0.0, "fog": 0.0018, "light": 1.0},
        {"id": "rain", "t": 600.0, "wind_kn": 18.0, "cloud": 1.0, "overcast": 0.85,
         "dark": 0.35, "rain": 0.6, "fog": 0.005, "light": 0.79},
    ]
    b = np.clip((t - 600.0) * 0.03, 0.0, 1.0)
    w = np.clip((t - 600.0) / 90.0, 0.0, 1.0)

    def lerp(key):
        return kinds[0][key] + (kinds[1][key] - kinds[0][key]) * b

    base = 11.0 + 7.0 * w
    sea_target = np.clip((base * M.KN / 7.0) ** 2, 0.15, 7.0)
    sea = np.empty(n)
    s = sea_target[0]
    for i in range(n):
        s += (sea_target[i] - s) * (1.0 - math.exp(-0.1 / 120.0))
        sea[i] = s
    # 4 s waves, Hs 0.6 m at 12 kn, 1.2 m at 18 kn (4 x std of a sine = 2.83 x amplitude).
    amp = np.where(t < 600.0, 0.55, 1.2) / (4.0 / math.sqrt(2.0))
    period = np.where(t < 600.0, 3.5, 4.5)
    h = amp * np.sin(2 * math.pi * t / period)
    rain = lerp("rain")
    if jump:
        rain[7000:] = np.minimum(rain[7000:] + 0.1, 1.0)
    cols = {"t": t, "tws_kn": base, "wx_base_kn": base, "wx_sea_scale": sea, "water_h_m": h,
            "wx_rain": rain, "wx_dark": lerp("dark"), "wx_cloud": lerp("cloud"),
            "wx_overcast": lerp("overcast"), "wx_fog": lerp("fog"), "wx_light": lerp("light"),
            "wx_sky": 0.7 - 0.3 * lerp("overcast")}
    info = {"kinds": kinds, "kind_s": 600.0, "wind_ramp_s": 90.0, "blend_per_s": 0.03,
            "sea_tau_s": 120.0, "sea_ref_wind_mps": 7.0, "sea_wind_exponent": 2.0,
            "sea_scale_min": 0.15, "sea_scale_max": 7.0}
    return M.Run("weather_cycle", cols, info)


def test_water_hs_and_tp():
    r = weather_run()
    hs = M.m_water_hs({"weather_cycle": r}, "weather_cycle")
    # Sunny: 0.55 m at 11 kn vs 0.533 interpolated (+3%); rain 1.2 m at 18 kn (0%).
    assert abs(hs - 3.1) < 1.0
    tp = M.m_water_tp({"weather_cycle": r}, "weather_cycle")
    assert abs(tp) < 1e-9  # 3.5 s in 2.83-3.83, 4.5 s in 4-5
    assert abs(M.peak_period(np.sin(2 * math.pi * np.arange(3000) * 0.1 / 4.0)) - 4.0) < 0.1


def test_weather_ramp_clean_and_with_a_jump():
    assert M.weather_ramp_failures(weather_run()) == []
    fails = M.weather_ramp_failures(weather_run(jump=True))
    assert any("wx_rain: jump" in f for f in fails)
    assert M.m_weather_ramp({"weather_cycle": weather_run()}, "weather_cycle") == 0.0


def day_run(shift_min: float = 0.0, dip: bool = False) -> M.Run:
    """24 game hours at day rate 12 from 00:00 on day 60: a sun elevation that crosses the
    rise/set altitude at the formula's sunrise and sunset (shifted by shift_min), a light curve."""
    info = {"lat_deg": 15.0, "lon_deg": -61.0, "tz_h": -4.0, "start_day_of_year": 60,
            "night_floor": 0.04}
    n = 72000
    gt = np.arange(n) * 0.1 * 12.0
    rise = M.solar_event_hour(60, "sunrise", 15.0, -61.0, -4.0) * 3600.0 + shift_min * 60.0
    sset = M.solar_event_hour(60, "sunset", 15.0, -61.0, -4.0) * 3600.0 + shift_min * 60.0
    mid = 0.5 * (rise + sset)
    half = 0.5 * (sset - rise)
    elev = -0.833 + 60.0 * np.cos((gt - mid) / half * (math.pi / 2.0)).clip(-1, 1)
    elev = np.where(np.abs(gt - mid) <= 2 * half, elev, -60.0)
    light = np.clip(elev / 30.0, 0.0, 1.0) + 0.04
    if dip:
        light[40000] = 0.0
    return run(n, "day_24h", info, game_time_s=gt, sun_elev_deg=elev, light=light)


def test_sun_times_match_the_formula():
    # Day 60 at 15 N, -61 E (UTC-4): sunrise about 06:22, sunset about 18:11.
    assert abs(M.solar_event_hour(60, "sunrise", 15.0, -61.0, -4.0) - 6.37) < 0.1
    assert abs(M.solar_event_hour(60, "sunset", 15.0, -61.0, -4.0) - 18.19) < 0.1
    assert M.m_sun_times({"day_24h": day_run()}, "day_24h") < 0.1
    assert abs(M.m_sun_times({"day_24h": day_run(3.0)}, "day_24h") - 3.0) < 0.1


def test_light_curve_floor_and_jumps():
    assert M.m_light_curve({"day_24h": day_run()}, "day_24h") == 0.0
    fails = M.light_curve_failures(day_run(dip=True))
    assert len(fails) == 2


def test_sky_luma_is_the_top_third_mean(tmp_path):
    from PIL import Image

    img = np.zeros((90, 40, 3), dtype=np.uint8)
    img[:30] = 255  # a white top third, a black rest
    path = tmp_path / "s.png"
    Image.fromarray(img).save(path)
    assert abs(M.sky_luma(str(path)) - 1.0) < 1e-6
    assert M.sky_luma(str(tmp_path / "none.png")) is None


def squall_run(rise: float = 11.0, veer: float = 25.0, reef_before: int = 2) -> M.Run:
    """18 kn Rain, the squall front at 120 s: the TWS and the wind direction step up over 20 s."""
    n = 2400
    ramp = lambda t: np.clip((t - 120.0) / 20.0, 0.0, 1.0)  # noqa: E731
    return run(
        n, "squall_pass", {"markers": {"front": 120.0}, "boost": 0.6},
        tws_kn=lambda t: 17.0 + rise * ramp(t), wind_from_deg=lambda t: 359.0 + veer * ramp(t),
        reef=lambda t: np.where(t >= 60.0, reef_before, 1),
    )


def test_squall_front_passes_and_fails():
    assert M.squall_front_failures(squall_run()) == []
    assert M.m_squall_front({"squall_pass": squall_run()}, "squall_pass") == 0.0
    assert len(M.squall_front_failures(squall_run(rise=5.0))) == 1
    assert len(M.squall_front_failures(squall_run(rise=18.0))) == 1
    assert len(M.squall_front_failures(squall_run(veer=5.0))) == 1
    assert len(M.squall_front_failures(squall_run(veer=-25.0))) == 1  # backing, not veering
    late = M.squall_front_failures(squall_run(reef_before=1))
    assert len(late) == 1 and "reef 1" in late[0]
    r = squall_run()
    r.info["markers"] = {}
    assert M.squall_front_failures(r) == ["the front never reached the boat"]


def test_lee_ratio_means_over_the_marked_legs():
    marks = {"open_in": 10.0, "open_out": 20.0, "lee_in": 30.0, "lee_out": 40.0}
    r = run(500, "lee_sail", {"markers": marks},
            tws_kn=lambda t: np.where((t >= 30.0) & (t < 40.0), 9.0, 15.0),
            stw_kn=lambda t: np.where((t >= 30.0) & (t < 40.0), 4.0, 6.0))
    assert abs(M.m_lee_tws({"lee_sail": r}, "lee_sail") - 0.6) < 1e-9
    assert abs(M.m_lee_stw({"lee_sail": r}, "lee_sail") - 4.0 / 6.0) < 1e-9
    r.info["markers"] = {"open_in": 10.0, "open_out": 20.0}
    assert M.m_lee_tws({"lee_sail": r}, "lee_sail") is None
