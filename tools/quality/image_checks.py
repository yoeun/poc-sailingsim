"""Automatic image checks for the quality loop (ticket 68).

- black or white frame: mean luminance under 0.03 or over 0.97 fails;
- horizon: the strongest vertical luminance gradient in the centre 200 columns must lie in the
  band for the camera (chase y 120-420, chase_low 250-500; other cameras: not checked);
- z-fighting: a still and one more frame rendered with Clock.paused must not differ by more
  than 8/255 on over 0.5% of the pixels.
- chart atlas (ticket 20): the baked chart base layer has every depth-band colour and both land
  colours, each on at least 0.5% of its pixels; its bake time is under 500 ms.
"""

from __future__ import annotations

import numpy as np
from PIL import Image

DARK = 0.03
BRIGHT = 0.97
CENTRE_COLS = 200
HORIZON_BANDS = {"chase": (120, 420), "chase_low": (250, 500)}
# Rows searched for the horizon: below the HUD's top strip, above its bottom boxes.
HORIZON_SEARCH = (60, 700)
STEP_ROWS = 30
ZFIGHT_DELTA = 8.0 / 255.0
ZFIGHT_SHARE = 0.005
# ui/chart/chart_style.gd: depth bands (under 2, 2-5, 5-10, 10-20, over 20 m), sand, vegetation.
CHART_COLOURS = {
    "band_0_2m": "#8cc6dc", "band_2_5m": "#a1d1e3", "band_5_10m": "#b5dbe8",
    "band_10_20m": "#c2e0eb", "band_20m": "#cfe6ee", "land_sand": "#f1e2b8",
    "land_vegetation": "#7fb27a",
}
CHART_COLOUR_TOL = 6.0 / 255.0  # the atlas is BC1 compressed in the game
CHART_MIN_SHARE = 0.005
CHART_BAKE_MAX_MS = 500.0


def load(path: str) -> np.ndarray:
    """RGB float array in 0..1, shape (h, w, 3)."""
    with Image.open(path) as im:
        return np.asarray(im.convert("RGB"), dtype=np.float32) / 255.0


def luminance(img: np.ndarray) -> np.ndarray:
    return 0.2126 * img[..., 0] + 0.7152 * img[..., 1] + 0.0722 * img[..., 2]


def check_exposure(img: np.ndarray) -> dict:
    mean = float(luminance(img).mean())
    ok = DARK <= mean <= BRIGHT
    return {"check": "exposure", "value": round(mean, 4), "passed": ok,
            "detail": "" if ok else ("black frame" if mean < DARK else "white frame")}


def horizon_row(img: np.ndarray) -> int:
    """The horizon: each row is reduced to its median over two 200-column strips either side
    of the centre (x 340-540 and 740-940 at 1280 px: the boat and the HUD's event messages sit
    in the middle 150 columns, the HUD boxes outside these strips), and the row with the
    largest luminance step between the 30 rows above and the 30 below wins. The wide window
    makes the sky / sea boundary beat short edges such as foam patches."""
    lum = luminance(img)
    h, w = lum.shape
    off = round(w * 300 / 1280)
    cw = round(w * CENTRE_COLS / 1280)
    left = lum[:, w // 2 - off - cw // 2: w // 2 - off + cw // 2]
    right = lum[:, w // 2 + off - cw // 2: w // 2 + off + cw // 2]
    prof = np.median(np.concatenate([left, right], axis=1), axis=1)
    c = np.concatenate([[0.0], np.cumsum(prof)])
    lo, hi = HORIZON_SEARCH
    # Both windows stay inside the search rows (clear of the HUD's top strip and bottom boxes).
    rows = np.arange(lo + STEP_ROWS, min(hi, h) - STEP_ROWS)
    above = (c[rows] - c[rows - STEP_ROWS]) / STEP_ROWS
    below = (c[rows + STEP_ROWS] - c[rows]) / STEP_ROWS
    return int(rows[np.argmax(np.abs(above - below))])


def check_horizon(img: np.ndarray, camera: str) -> dict | None:
    band = HORIZON_BANDS.get(camera)
    if band is None:
        return None
    y = horizon_row(img)
    ok = band[0] <= y <= band[1]
    return {"check": "horizon", "value": y, "passed": ok,
            "detail": "" if ok else f"horizon at y {y}, outside {band[0]}-{band[1]} for {camera}"}


def check_zfight(img: np.ndarray, paused: np.ndarray) -> dict:
    if img.shape != paused.shape:
        return {"check": "zfight", "value": 1.0, "passed": False, "detail": "size mismatch"}
    diff = np.abs(img - paused).max(axis=2)
    share = float((diff > ZFIGHT_DELTA).mean())
    ok = share <= ZFIGHT_SHARE
    return {"check": "zfight", "value": round(share, 5), "passed": ok,
            "detail": "" if ok else f"{share * 100:.2f}% of pixels flicker between two frames"}


def check_image(path: str, camera: str, paused_path: str | None = None) -> list:
    img = load(path)
    out = [check_exposure(img)]
    hz = check_horizon(img, camera)
    if hz is not None:
        out.append(hz)
    if paused_path is not None:
        out.append(check_zfight(img, load(paused_path)))
    return out


def check_chart_atlas(img: np.ndarray) -> list:
    """Each chart colour on at least CHART_MIN_SHARE of the atlas pixels."""
    out = []
    for name, hexc in CHART_COLOURS.items():
        want = np.array([int(hexc[i:i + 2], 16) for i in (1, 3, 5)], dtype=np.float32) / 255.0
        share = float((np.abs(img - want).max(axis=2) <= CHART_COLOUR_TOL).mean())
        ok = share >= CHART_MIN_SHARE
        out.append({"check": "colour_" + name, "value": round(share, 4), "passed": ok,
                    "detail": "" if ok else f"{hexc} on {share * 100:.2f}% of pixels "
                                            f"(needs {CHART_MIN_SHARE * 100:g}%)"})
    return out


def check_bake_ms(ms: float) -> dict:
    ok = 0.0 < ms < CHART_BAKE_MAX_MS
    return {"check": "bake_ms", "value": round(ms, 1), "passed": ok,
            "detail": "" if ok else f"chart base bake took {ms:.0f} ms "
                                    f"(budget {CHART_BAKE_MAX_MS:g} ms)"}
