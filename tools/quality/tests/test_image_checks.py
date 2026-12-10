"""Image checks on synthetic images (ticket 68 section 7)."""

import numpy as np

import image_checks as I


def sky_sea(horizon_y: int) -> np.ndarray:
    img = np.zeros((800, 1280, 3), dtype=np.float32)
    rows = np.arange(800)[:, None]
    sky = 0.75 - 0.2 * rows / 800.0
    img[..., 0] = np.where(rows < horizon_y, sky * 0.8, 0.1)
    img[..., 1] = np.where(rows < horizon_y, sky * 0.9, 0.3)
    img[..., 2] = np.where(rows < horizon_y, sky, 0.5)
    return img


def test_black_frame_fails():
    assert not I.check_exposure(np.zeros((800, 1280, 3), dtype=np.float32))["passed"]


def test_white_frame_fails():
    assert not I.check_exposure(np.ones((800, 1280, 3), dtype=np.float32))["passed"]


def test_gradient_sky_horizon_300_passes_chase():
    img = sky_sea(300)
    r = I.check_horizon(img, "chase")
    assert r["passed"] and abs(r["value"] - 300) <= 3
    assert I.check_exposure(img)["passed"]


def test_horizon_outside_band_fails():
    r = I.check_horizon(sky_sea(600), "chase")
    assert not r["passed"] and not r.get("skipped")
    assert I.check_horizon(sky_sea(600), "top_down") is None


def test_open_horizon_is_fully_visible():
    # ticket 94: a sea horizon crosses both strips, so the occlusion rule never skips it
    img = sky_sea(300)
    assert I.horizon_visible(img, I.horizon_row(img)) == 1.0
    r = I.check_horizon(img, "chase")
    assert r["passed"] and not r.get("skipped") and r["visible"] == 1.0


def test_hud_panel_over_a_strip_skips_the_horizon_check():
    # ticket 94 (boat systems, 60): a dark 480 px panel top left at (24, 90) whose top edge is
    # the strongest step in the left strip; the right strip shows the sea horizon instead
    img = sky_sea(250)
    img[90:710, 24:540] = 0.08
    r = I.check_horizon(img, "chase")
    assert r["passed"] and r["skipped"] and r["visible"] < I.HORIZON_MIN_VISIBLE
    assert "occluded" in r["detail"]


def test_land_over_one_strip_skips_the_check():
    # ticket 94 (docking): a bright beach and a dark dock shadow cover the left strip, so the
    # line the check finds is not seen across both strips: skipped, whatever row it is
    img = sky_sea(250)
    img[250:450, 300:560] = (0.9, 0.85, 0.7)
    img[450:700, 300:560] = (0.02, 0.05, 0.08)
    r = I.check_horizon(img, "chase")
    assert r["passed"] and r["skipped"]


def test_partly_hidden_horizon_is_still_checked():
    # a mast or a buoy over a few columns of one strip does not hide the horizon
    img = sky_sea(300)
    img[:, 400:420] = 0.05
    r = I.check_horizon(img, "chase")
    assert r["passed"] and not r.get("skipped") and abs(r["value"] - 300) <= 3


def test_zfight():
    a = sky_sea(300)
    b = a.copy()
    assert I.check_zfight(a, b)["passed"]
    b[100:200, 100:300] += 0.2  # 2% of the pixels change
    assert not I.check_zfight(a, b)["passed"]


def test_chart_atlas_colours():
    # seven equal stripes, one per chart colour (ticket 20): all present
    cols = list(I.CHART_COLOURS.values())
    img = np.zeros((70, 10, 3), dtype=np.float32)
    for i, h in enumerate(cols):
        img[i * 10:(i + 1) * 10] = [int(h[j:j + 2], 16) / 255.0 for j in (1, 3, 5)]
    assert all(c["passed"] for c in I.check_chart_atlas(img))
    # vegetation missing (painted over with sand): that check fails
    img[60:70] = img[50]
    bad = [c for c in I.check_chart_atlas(img) if not c["passed"]]
    assert [c["check"] for c in bad] == ["colour_land_vegetation"]


def test_bake_time():
    assert I.check_bake_ms(320.0)["passed"]
    assert not I.check_bake_ms(640.0)["passed"]


def test_light_points():
    img = np.full((800, 1280, 3), 0.05, dtype=np.float32)
    assert not I.check_light_points(img)["passed"]
    for k, col in enumerate([(1.0, 0.2, 0.15), (0.2, 1.0, 0.35), (1.0, 0.97, 0.85), (1.0, 0.2, 0.15)]):
        img[300:304, 200 + k * 100:204 + k * 100] = col
    r = I.check_light_points(img)
    assert r["passed"] and r["value"] == 4
    assert not I.check_light_points(img, 5)["passed"]  # a still's own light_min (ticket 95)
    img[0:400, 0:1280] = 1.0  # a big bright bloom does not count
    assert I.count_light_points(img) == 0
    day = np.full((800, 1280, 3), 0.6, dtype=np.float32)  # a bright patch by day is no lamp
    day[300:304, 200:204] = (1.0, 0.2, 0.15)
    assert I.count_light_points(day) == 0
    stars = np.full((800, 1280, 3), 0.05, dtype=np.float32)  # single-pixel stars are no lamps
    stars[100, 100:1200:50] = 1.0
    assert I.count_light_points(stars) == 0
