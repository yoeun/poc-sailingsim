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
    assert not I.check_horizon(sky_sea(600), "chase")["passed"]
    assert I.check_horizon(sky_sea(600), "top_down") is None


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
