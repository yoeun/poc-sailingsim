"""Automatic image checks for the quality loop (ticket 68).

- black or white frame: mean luminance under 0.03 or over 0.97 fails;
- horizon: the strongest vertical luminance gradient in the centre 200 columns must lie in the
  band for the camera (chase y 120-420, chase_low 250-500; other cameras: not checked). Ticket 94:
  a frame whose horizon line is occluded (a HUD panel, a dock, land or buildings over one of the
  sampled strips: under HORIZON_MIN_VISIBLE of that strip's column groups show the step) is
  skipped, not failed;
- z-fighting: a still and one more frame rendered with Clock.paused must not differ by more
  than 8/255 on over 0.5% of the pixels.
- chart atlas (ticket 20): the baked chart base layer has every depth-band colour and both land
  colours, each on at least 0.5% of its pixels; its bake time is under 500 ms.
- light points (ticket 66): a night still shows at least 4 separate bright red, green or white
  points (navigation lights), each a small blob, not a big bloom.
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
# Occlusion rule (ticket 94): each horizon strip is cut into groups of HORIZON_GROUP_COLS columns;
# a group shows the horizon line when its own step at the found row has the same sign and at
# least HORIZON_GROUP_SHARE of the strips' step. A sea horizon crosses both strips; when either
# strip has under HORIZON_MIN_VISIBLE of its groups showing it, the line is the edge of something
# in front of the horizon and the check is skipped.
HORIZON_GROUP_COLS = 20
HORIZON_GROUP_SHARE = 0.5
HORIZON_MIN_VISIBLE = 0.8  # open-sea chase frames measure 0.9-1.0; harbour lines 0.7 or less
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
LIGHT_MIN_POINTS = 4
LIGHT_BRIGHT = 0.7  # max channel of a lamp pixel
LIGHT_MAX_BLOB_PX = 600  # bigger bright areas are blooms or lit surfaces, not points
LIGHT_MIN_BLOB_PX = 6  # smaller ones are stars (a lamp keeps at least 4 px across)
LIGHT_RING_PX = 6  # the ring round a point ...
LIGHT_DARK = 0.3  # ... is darker than this (mean luminance): a point of light in the dark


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


def _horizon_strips(lum: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The two 200-column strips either side of the centre (x 340-540 and 740-940 at 1280 px)."""
    h, w = lum.shape
    off = round(w * 300 / 1280)
    cw = round(w * CENTRE_COLS / 1280)
    left = lum[:, w // 2 - off - cw // 2: w // 2 - off + cw // 2]
    right = lum[:, w // 2 + off - cw // 2: w // 2 + off + cw // 2]
    return left, right


def _step_at(prof: np.ndarray, y: int) -> float:
    """Mean of the STEP_ROWS rows above y minus the mean of the STEP_ROWS rows from y down."""
    return float(prof[y - STEP_ROWS: y].mean() - prof[y: y + STEP_ROWS].mean())


def horizon_visible(img: np.ndarray, y: int) -> float:
    """Share of the column groups that show the line at row y, in the strip that shows less of it
    (ticket 94): a group shows it when its own luminance step at y has the two strips' sign and at
    least HORIZON_GROUP_SHARE of their step's size. Near 1.0 for an open sea horizon (it crosses
    both strips); low when the line is the edge of a HUD panel, a dock or land over one strip."""
    lum = luminance(img)
    left, right = _horizon_strips(lum)
    if y - STEP_ROWS < 0 or y + STEP_ROWS > lum.shape[0]:
        return 0.0
    total = _step_at(np.median(np.concatenate([left, right], axis=1), axis=1), y)
    if abs(total) < 1e-6:
        return 0.0
    shares = []
    for strip in (left, right):
        shown, groups = 0, 0
        for x in range(0, strip.shape[1] - HORIZON_GROUP_COLS + 1, HORIZON_GROUP_COLS):
            g = _step_at(np.median(strip[:, x:x + HORIZON_GROUP_COLS], axis=1), y)
            groups += 1
            if g * np.sign(total) >= HORIZON_GROUP_SHARE * abs(total):
                shown += 1
        shares.append(shown / groups if groups else 0.0)
    return min(shares)


def horizon_row(img: np.ndarray) -> int:
    """The horizon: each row is reduced to its median over two 200-column strips either side
    of the centre (x 340-540 and 740-940 at 1280 px: the boat and the HUD's event messages sit
    in the middle 150 columns, the HUD boxes outside these strips), and the row with the
    largest luminance step between the 30 rows above and the 30 below wins. The wide window
    makes the sky / sea boundary beat short edges such as foam patches."""
    lum = luminance(img)
    h = lum.shape[0]
    left, right = _horizon_strips(lum)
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
    vis = horizon_visible(img, y)
    if vis < HORIZON_MIN_VISIBLE:
        return {"check": "horizon", "value": y, "passed": True, "skipped": True,
                "visible": round(vis, 2),
                "detail": f"skipped: horizon occluded (the line at y {y} spans {vis * 100:.0f}% "
                          f"of one strip, needs {HORIZON_MIN_VISIBLE * 100:.0f}%)"}
    ok = band[0] <= y <= band[1]
    return {"check": "horizon", "value": y, "passed": ok, "visible": round(vis, 2),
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


def _light_kind(px: np.ndarray) -> np.ndarray:
    """0 none, 1 red, 2 green, 3 white per pixel (bright pixels only)."""
    r, g, b = px[..., 0], px[..., 1], px[..., 2]
    bright = px.max(axis=2) >= LIGHT_BRIGHT
    red = bright & (r > 0.6) & (g < 0.6 * r) & (b < 0.6 * r)
    green = bright & (g > 0.6) & (r < 0.75 * g) & (b < 0.85 * g)
    white = bright & ~red & ~green & (np.minimum(np.minimum(r, g), b) > 0.75)
    out = np.zeros(px.shape[:2], dtype=np.int8)
    out[white] = 3
    out[green] = 2
    out[red] = 1
    return out


def count_light_points(img: np.ndarray) -> int:
    """Connected blobs (4-neighbour) of bright red, green or white pixels, each no larger than
    LIGHT_MAX_BLOB_PX (and no smaller than LIGHT_MIN_BLOB_PX) and with dark surroundings (a lamp at night, not a lit surface by day)."""
    kind = _light_kind(img)
    lum = luminance(img)
    seen = np.zeros(kind.shape, dtype=bool)
    h, w = kind.shape
    n = 0
    ys, xs = np.nonzero(kind)
    for y0, x0 in zip(ys, xs):
        if seen[y0, x0]:
            continue
        k = kind[y0, x0]
        stack = [(y0, x0)]
        seen[y0, x0] = True
        size = 0
        box = [y0, y0, x0, x0]
        while stack:
            y, x = stack.pop()
            size += 1
            box = [min(box[0], y), max(box[1], y), min(box[2], x), max(box[3], x)]
            for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                yy, xx = y + dy, x + dx
                if 0 <= yy < h and 0 <= xx < w and not seen[yy, xx] and kind[yy, xx] == k:
                    seen[yy, xx] = True
                    stack.append((yy, xx))
        if size > LIGHT_MAX_BLOB_PX or size < LIGHT_MIN_BLOB_PX:
            continue
        p = LIGHT_RING_PX
        ya, yb = max(box[0] - p, 0), min(box[1] + p + 1, h)
        xa, xb = max(box[2] - p, 0), min(box[3] + p + 1, w)
        patch = lum[ya:yb, xa:xb]
        ring = patch.sum() - lum[box[0]:box[1] + 1, box[2]:box[3] + 1].sum()
        ring_n = patch.size - (box[1] - box[0] + 1) * (box[3] - box[2] + 1)
        if ring_n > 0 and ring / ring_n < LIGHT_DARK:
            n += 1
    return n


def check_light_points(img: np.ndarray, min_points: int = LIGHT_MIN_POINTS) -> dict:
    """At least min_points lamps (a still's "light_min" key, ticket 95)."""
    n = count_light_points(img)
    ok = n >= min_points
    return {"check": "light_points", "value": n, "passed": ok,
            "detail": "" if ok else f"{n} bright red/green/white points (needs {min_points})"}
