"""#58's audio check: loudness and true peak of a scenario's recorded Master bus.

The scenario runner (--mode=audio) writes tests/quality/out/<id>/audio.wav; this measures its
integrated loudness (ITU-R BS.1770 through pyloudnorm) and true peak (4x oversampled), and turns
them into metric rows for the gate: -16 LUFS +- 3 and a true peak under -1 dBTP.
"""

from __future__ import annotations

import math
import os

import numpy as np

LUFS_TARGET = -16.0
LUFS_TOLERANCE = 3.0
TRUE_PEAK_MAX_DBTP = -1.0
OVERSAMPLE = 4
ISSUE = 0  # the audio check is finished work: no open issue to group its rows under


def read_wav(path: str) -> tuple[np.ndarray, int]:
    from scipy.io import wavfile

    rate, data = wavfile.read(path)
    if data.dtype == np.int16:
        x = data.astype(np.float64) / 32768.0
    elif data.dtype == np.int32:
        x = data.astype(np.float64) / 2147483648.0
    elif data.dtype == np.uint8:
        x = (data.astype(np.float64) - 128.0) / 128.0
    else:
        x = data.astype(np.float64)
    if x.ndim == 1:
        x = x[:, None]
    return x, int(rate)


def true_peak_dbtp(x: np.ndarray) -> float:
    from scipy.signal import resample_poly

    up = resample_poly(x, OVERSAMPLE, 1, axis=0)
    peak = float(np.max(np.abs(up))) if up.size else 0.0
    return 20.0 * math.log10(peak) if peak > 0 else -math.inf


def measure(path: str) -> dict:
    import pyloudnorm

    x, rate = read_wav(path)
    lufs = float(pyloudnorm.Meter(rate).integrated_loudness(x))
    return {"seconds": x.shape[0] / rate, "lufs": lufs, "true_peak_dbtp": true_peak_dbtp(x)}


def rows(scenario: str, out_dir: str) -> tuple[list, list]:
    """Metric rows (as metrics.evaluate makes them) and errors for one scenario's recording."""
    path = os.path.join(out_dir, scenario, "audio.wav")
    if not os.path.exists(path):
        return [], [f"audio check wrote no recording ({scenario}/audio.wav)"]
    try:
        m = measure(path)
    except Exception as e:  # a broken measurement fails the gate, it does not stop the run
        return [], [f"audio check failed: {type(e).__name__}: {e}"]
    lo, hi = LUFS_TARGET - LUFS_TOLERANCE, LUFS_TARGET + LUFS_TOLERANCE
    out = []
    for mid, value, vmin, vmax, unit, text in (
        ("audio_loudness", m["lufs"], lo, hi, "LUFS",
         f"integrated loudness of {m['seconds']:.0f} s of the Master bus"),
        ("audio_true_peak", m["true_peak_dbtp"], -200.0, TRUE_PEAK_MAX_DBTP, "dBTP",
         "true peak (4x oversampled) of the Master bus"),
    ):
        ok = value is not None and math.isfinite(value) and vmin <= value <= vmax
        out.append({"scenario": scenario, "issue": ISSUE, "id": mid, "metric": mid,
                    "value": value if math.isfinite(value) else None, "unit": unit,
                    "min": vmin, "max": vmax, "tolerance": 1.5, "text": text,
                    "passed": bool(ok), "error": "" if math.isfinite(value) else "silent"})
    return out, []
