"""Ticket 26: the audio check's loudness and true peak rows."""

import os

import numpy as np
from scipy.io import wavfile

import audio_check

SR = 44100


def _write(tmp_path, sid: str, x: np.ndarray) -> str:
    d = tmp_path / sid
    os.makedirs(d, exist_ok=True)
    pcm = np.clip(x * 32767.0, -32768, 32767).astype(np.int16)
    wavfile.write(str(d / "audio.wav"), SR, np.stack([pcm, pcm], axis=1))
    return str(tmp_path)


def _sine(amp: float, seconds: float = 10.0, freq: float = 997.0) -> np.ndarray:
    t = np.arange(int(seconds * SR)) / SR
    return amp * np.sin(2 * np.pi * freq * t)


def test_a_sine_in_range_passes(tmp_path):
    # A stereo 997 Hz sine peaking at -16 dBFS: -16 - 3 dB per channel, +3 dB for two = -16 LUFS.
    out = _write(tmp_path, "s", _sine(10 ** (-16.0 / 20.0)))
    rows, errs = audio_check.rows("s", out)
    assert errs == []
    by = {r["id"]: r for r in rows}
    assert abs(by["audio_loudness"]["value"] - (-16.0)) < 1.0
    assert by["audio_loudness"]["passed"]
    assert by["audio_true_peak"]["passed"]
    assert by["audio_true_peak"]["ticket"] == 26


def test_too_quiet_and_too_hot_fail(tmp_path):
    rows, _ = audio_check.rows("q", _write(tmp_path, "q", _sine(10 ** (-30.0 / 20.0))))
    assert not {r["id"]: r for r in rows}["audio_loudness"]["passed"]
    rows, _ = audio_check.rows("h", _write(tmp_path, "h", _sine(0.99)))
    assert not {r["id"]: r for r in rows}["audio_true_peak"]["passed"]


def test_inter_sample_peak_counts(tmp_path):
    # A sine at SR/4 sampled at 45 degrees: samples peak at 0.707, the wave at 1.0 (3 dB more).
    t = np.arange(SR * 5)
    x = 0.5 * np.sin(2 * np.pi * t / 4 + np.pi / 4)
    rows, _ = audio_check.rows("i", _write(tmp_path, "i", x))
    tp = {r["id"]: r for r in rows}["audio_true_peak"]["value"]
    assert tp > 20 * np.log10(0.5 * 0.707) + 2.0


def test_missing_recording_is_an_error(tmp_path):
    rows, errs = audio_check.rows("none", str(tmp_path))
    assert rows == [] and errs
