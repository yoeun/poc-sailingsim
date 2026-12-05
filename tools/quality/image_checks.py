"""Automatic image checks for the quality loop (ticket 68).

- black or white frame: mean luminance under 0.03 or over 0.97 fails;
- horizon: the strongest vertical luminance gradient in the centre 200 columns must lie in the
  band for the camera (chase y 120-420, chase_low 250-500; other cameras: not checked);
- z-fighting: a still and one more frame rendered with Clock.paused must not differ by more
  than 8/255 on over 0.5% of the pixels.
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
