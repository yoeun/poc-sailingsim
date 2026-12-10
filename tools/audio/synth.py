#!/usr/bin/env python3
"""Generates every v1 sound effect and the two placeholder music pads procedurally (ticket 26).

    tools/audio/.venv/bin/python tools/audio/synth.py         # writes audio/sfx/*.ogg, audio/music/*.ogg
    tools/audio/.venv/bin/python tools/audio/synth.py --measure audio/music/x.ogg  # a supplied file
    tools/audio/.venv/bin/python tools/audio/synth.py --only whale_blow,marine_splash
                                                    # just these (keeps the other files as they are)

Set up the venv once:  python3 -m venv tools/audio/.venv && tools/audio/.venv/bin/pip install -r tools/audio/requirements.txt

Everything is synthesised here from a fixed seed (no recordings): filtered noise for wind, water
and rain; a harmonic engine tone with firing pulses; impulse-based clicks, bangs and splashes;
sine-pair alarm tones; additive pads for the music. Output is 44.1 kHz mono Ogg Vorbis.

Loops are built periodic (noise shaped in the frequency domain is circular, every modulation
and tone completes whole cycles over the loop, events wrap around), so they repeat without a
seam. After writing, each file is decoded again and measured; audio/levels.json records, per
file, its md5, peak (dBFS), whether it loops, the RMS of its first and last 10 ms and the step
at the loop seam. tests/test_audio.gd checks those numbers against the files' md5s.
"""

from __future__ import annotations

import hashlib
import json
import os
import sys

import numpy as np
import soundfile as sf

SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SFX = os.path.join(ROOT, "audio", "sfx")
MUSIC = os.path.join(ROOT, "audio", "music")
LEVELS = os.path.join(ROOT, "audio", "levels.json")
## Supplied recordings (not generated here; #29): tools/audio/add_sound.py (or `synth.py --measure
## <path>`) records their levels and lists them here, and a full run keeps their entries.
RECORDED = (
    "audio/music/menu_seaside_evening.ogg",
)
PEAK_DBFS = -3.0  # every file is normalised to this peak (the mix sets the levels)
EDGE_MS = 10.0

rng = np.random.default_rng(26)


# --- helpers -------------------------------------------------------------------------------


def t_axis(n: int) -> np.ndarray:
    return np.arange(n) / SR


def shaped_noise(n: int, gain) -> np.ndarray:
    """White noise shaped by gain(freqs) in the frequency domain: circular, so it loops."""
    x = rng.standard_normal(n)
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    spec *= gain(np.maximum(f, 1e-3))
    y = np.fft.irfft(spec, n)
    return y / (np.max(np.abs(y)) + 1e-12)


def filt(x: np.ndarray, gain) -> np.ndarray:
    """Filters a one-shot (zero padded so it does not wrap)."""
    n = len(x)
    m = 1 << int(np.ceil(np.log2(n * 2)))
    spec = np.fft.rfft(x, m)
    f = np.fft.rfftfreq(m, 1.0 / SR)
    spec *= gain(np.maximum(f, 1e-3))
    return np.fft.irfft(spec, m)[:n]


def lowpass(fc: float, order: float = 2.0):
    return lambda f: 1.0 / np.sqrt(1.0 + (f / fc) ** (2 * order))


def highpass(fc: float, order: float = 2.0):
    return lambda f: 1.0 / np.sqrt(1.0 + (fc / f) ** (2 * order))


def bandpass(lo: float, hi: float, order: float = 2.0):
    lp, hp = lowpass(hi, order), highpass(lo, order)
    return lambda f: lp(f) * hp(f)


def pink(f):
    return 1.0 / np.sqrt(f)


def brown(f):
    return 1.0 / f


def mul(*gs):
    def g(f):
        out = np.ones_like(f)
        for x in gs:
            out = out * x(f)
        return out

    return g


def slow_env(n: int, hz: float, lo: float, hi: float) -> np.ndarray:
    """A smooth periodic random envelope between lo and hi (changes at about hz)."""
    e = shaped_noise(n, lowpass(hz, 3.0))
    e = (e - e.min()) / (e.max() - e.min() + 1e-12)
    return lo + (hi - lo) * e


def cyc(freq: float, n: int) -> float:
    """The nearest frequency that completes whole cycles over n samples (loops)."""
    cycles = max(1, round(freq * n / SR))
    return cycles * SR / n


def decay(n: int, tau_s: float, attack_s: float = 0.002) -> np.ndarray:
    t = t_axis(n)
    a = np.clip(t / max(attack_s, 1e-6), 0.0, 1.0)
    return a * np.exp(-t / tau_s)


def burst(n: int, at: int, length: int, x: np.ndarray, wrap: bool) -> np.ndarray:
    out = np.zeros(n)
    idx = np.arange(length) + at
    if wrap:
        idx %= n
        np.add.at(out, idx, x[:length])
    else:
        keep = idx < n
        out[idx[keep]] += x[:length][keep]
    return out


def events(n: int, rate_hz: float, make, wrap: bool = True) -> np.ndarray:
    """Poisson events over n samples; make() returns one event's samples."""
    out = np.zeros(n)
    count = rng.poisson(rate_hz * n / SR)
    for _ in range(count):
        e = make()
        out += burst(n, int(rng.integers(0, n)), len(e), e, wrap)
    return out


def norm(x: np.ndarray, peak_db: float = PEAK_DBFS) -> np.ndarray:
    return x / (np.max(np.abs(x)) + 1e-12) * 10 ** (peak_db / 20.0)


def fade_edges(x: np.ndarray, in_s: float = 0.002, out_s: float = 0.02) -> np.ndarray:
    n = len(x)
    a, b = max(1, int(in_s * SR)), max(1, int(out_s * SR))
    w = np.ones(n)
    w[:a] = np.linspace(0, 1, a)
    w[-b:] *= np.linspace(1, 0, b)
    return x * w


def tone(freq, n: int, harmonics=((1, 1.0),), phase: float = 0.0) -> np.ndarray:
    t = t_axis(n)
    f = np.broadcast_to(np.asarray(freq, dtype=float), (n,))
    ph = 2 * np.pi * np.cumsum(f) / SR + phase
    return sum(a * np.sin(k * ph) for k, a in harmonics)


# --- loops ---------------------------------------------------------------------------------


def wind_light(n: int) -> np.ndarray:
    base = shaped_noise(n, mul(pink, bandpass(120, 900, 1.5)))
    whoosh = shaped_noise(n, mul(pink, bandpass(400, 1600, 2)))
    return base * slow_env(n, 0.25, 0.45, 1.0) + 0.35 * whoosh * slow_env(n, 0.4, 0.0, 1.0)


def wind_strong(n: int) -> np.ndarray:
    roar = shaped_noise(n, mul(pink, bandpass(80, 2500, 1.5)))
    hiss = shaped_noise(n, bandpass(1500, 6000, 2))
    howl = shaped_noise(n, lambda f: np.exp(-(((f - 520) / 60) ** 2)) + 0.6 * np.exp(-(((f - 780) / 50) ** 2)))
    return (roar * slow_env(n, 0.5, 0.55, 1.0) + 0.35 * hiss * slow_env(n, 0.8, 0.3, 1.0)
            + 0.25 * howl * slow_env(n, 0.3, 0.0, 1.0))


def rigging_whistle(n: int) -> np.ndarray:
    g = lambda f: sum(np.exp(-(((f - c) / 12.0) ** 2)) * a for c, a in ((930, 1.0), (1410, 0.7), (1870, 0.4)))
    return shaped_noise(n, g) * slow_env(n, 0.35, 0.2, 1.0)


def bow_wave(n: int) -> np.ndarray:
    wash = shaped_noise(n, mul(pink, bandpass(250, 2500, 1.5)))
    return wash * slow_env(n, 0.6, 0.35, 1.0)


def hull_rush(n: int) -> np.ndarray:
    return shaped_noise(n, mul(pink, bandpass(90, 900, 2))) * slow_env(n, 0.3, 0.6, 1.0)


def water_slap(n: int) -> np.ndarray:
    def one():
        m = int(rng.uniform(0.08, 0.22) * SR)
        x = filt(rng.standard_normal(m), bandpass(150, 1400, 2)) * decay(m, rng.uniform(0.03, 0.07), 0.004)
        return x * rng.uniform(0.4, 1.0)

    bed = 0.15 * shaped_noise(n, mul(pink, bandpass(100, 800, 2)))
    return events(n, 2.2, one) + bed


def wake_fizz(n: int) -> np.ndarray:
    hiss = shaped_noise(n, bandpass(2500, 9000, 2))
    crackle = events(n, 260.0, lambda: rng.standard_normal(12) * decay(12, 0.0003, 0.0))
    return hiss * slow_env(n, 1.0, 0.4, 1.0) + 0.6 * filt(crackle, highpass(2000))


def surf(n: int) -> np.ndarray:
    rumble = shaped_noise(n, mul(brown, bandpass(30, 500, 1.5)))
    t = t_axis(n)
    period = n / SR / round(n / SR / 6.5)  # about one breaker per 6.5 s, whole number per loop
    phase = (t / period) % 1.0
    swell = np.clip(np.sin(np.pi * phase) ** 4, 0, 1)
    crash = shaped_noise(n, mul(pink, bandpass(200, 4000, 1.5)))
    return 0.6 * rumble + crash * swell


def sail_luff(n: int) -> np.ndarray:
    t = t_axis(n)
    cloth = shaped_noise(n, mul(pink, bandpass(150, 3000, 1.5)))
    f1 = cyc(13.0, n)
    f2 = cyc(17.0, n)
    flap = 0.5 + 0.5 * np.sin(2 * np.pi * f1 * t) * np.sin(2 * np.pi * f2 * t + 1.0)
    return cloth * (0.25 + 0.75 * flap ** 2) * slow_env(n, 0.8, 0.5, 1.0)


def engine(n: int) -> np.ndarray:
    """A small 3-cylinder diesel at about 1000 rpm: firing at 25 Hz with harmonics and knocks."""
    t = t_axis(n)
    fire = cyc(25.0, n)
    hum = tone(fire, n, ((1, 1.0), (2, 0.6), (3, 0.45), (4, 0.3), (6, 0.15), (8, 0.08)))
    ph = (t * fire) % 1.0
    knock = np.exp(-ph / 0.06) * filt(rng.standard_normal(n), bandpass(300, 2500, 2))
    exhaust = shaped_noise(n, bandpass(60, 400, 2)) * (0.6 + 0.4 * np.exp(-ph / 0.15))
    return 0.6 * hum / np.max(np.abs(hum)) + 0.35 * knock + 0.3 * exhaust


def rain_deck(n: int) -> np.ndarray:
    def drop():
        m = int(0.012 * SR)
        f0 = rng.uniform(1800, 5000)
        return np.sin(2 * np.pi * f0 * t_axis(m)) * decay(m, 0.002, 0.0003) * rng.uniform(0.2, 1.0)

    ticks = events(n, 420.0, drop)
    patter = shaped_noise(n, bandpass(800, 8000, 1.5))
    return ticks + 0.35 * patter


def rain_sea(n: int) -> np.ndarray:
    return shaped_noise(n, mul(pink, bandpass(400, 10000, 1.2))) * slow_env(n, 0.5, 0.75, 1.0)


def chain_run(n: int) -> np.ndarray:
    period = int(SR / 14.0)
    out = np.zeros(n)
    for k in range(n // period):
        m = int(0.05 * SR)
        f0 = rng.uniform(1700, 2600)
        x = (np.sin(2 * np.pi * f0 * t_axis(m)) + 0.5 * np.sin(2 * np.pi * f0 * 2.7 * t_axis(m)))
        x = x * decay(m, 0.012, 0.0005) * rng.uniform(0.5, 1.0)
        out += burst(n, k * period + int(rng.integers(0, period // 4)), m, x, True)
    rattle = shaped_noise(n, bandpass(1000, 5000, 2))
    return out + 0.2 * rattle


def windlass(n: int) -> np.ndarray:
    t = t_axis(n)
    whine = tone(cyc(310.0, n), n, ((1, 1.0), (2, 0.4), (3, 0.2)))
    gear = tone(cyc(93.0, n), n, ((1, 1.0), (3, 0.3)))
    clank = chain_run(n) * 0.5
    return 0.35 * whine + 0.3 * gear + clank + 0.15 * shaped_noise(n, bandpass(100, 1200, 2))


# --- one-shots -----------------------------------------------------------------------------


def boom_bang() -> np.ndarray:
    n = int(1.4 * SR)
    t = t_axis(n)
    thump = np.sin(2 * np.pi * 70 * t) * decay(n, 0.12, 0.001)
    crack = filt(rng.standard_normal(n), bandpass(300, 3500, 2)) * decay(n, 0.04, 0.0005)
    ring = (np.sin(2 * np.pi * 410 * t) + 0.6 * np.sin(2 * np.pi * 1130 * t)) * decay(n, 0.35, 0.002)
    return thump + 1.2 * crack + 0.25 * ring


def winch_click() -> np.ndarray:
    n = int(0.06 * SR)
    t = t_axis(n)
    click = filt(rng.standard_normal(n), highpass(2500)) * decay(n, 0.002, 0.0001)
    ring = np.sin(2 * np.pi * 3300 * t) * decay(n, 0.012, 0.0002)
    return click + 0.5 * ring


def furler_run() -> np.ndarray:
    n = int(1.2 * SR)
    t = t_axis(n)
    rope = filt(rng.standard_normal(n), bandpass(500, 4000, 2))
    ratchet = (0.5 + 0.5 * np.sign(np.sin(2 * np.pi * 22 * t))) * 0.6 + 0.4
    env = np.clip(t / 0.08, 0, 1) * np.clip((1.2 - t) / 0.25, 0, 1)
    return rope * ratchet * env


def engine_start() -> np.ndarray:
    n = int(2.4 * SR)
    t = t_axis(n)
    crank_end = 0.9
    crank_f = 9.0 + 3.0 * np.clip(t / crank_end, 0, 1)
    starter = tone(180 + 60 * np.clip(t / crank_end, 0, 1), n, ((1, 1.0), (2, 0.5))) * 0.25
    cph = np.cumsum(crank_f) / SR % 1.0
    crank = np.exp(-cph / 0.1) * filt(rng.standard_normal(n), bandpass(80, 900, 2))
    crank_env = np.clip((crank_end - t) / 0.1, 0, 1)
    fire_f = 25.0 + 10.0 * np.exp(-np.clip(t - crank_end, 0, None) / 0.5)
    fire_env = np.clip((t - crank_end + 0.05) / 0.1, 0, 1) * np.clip((2.4 - t) / 0.4, 0, 1)
    fire = tone(fire_f, n, ((1, 1.0), (2, 0.6), (3, 0.45), (4, 0.3)))
    return (starter + crank) * crank_env + 0.7 * fire * fire_env


def engine_stop() -> np.ndarray:
    n = int(1.6 * SR)
    t = t_axis(n)
    f = 25.0 * np.exp(-t / 0.7) + 4.0
    pulses = tone(f, n, ((1, 1.0), (2, 0.5), (3, 0.3)))
    return pulses * np.exp(-t / 0.45)


def anchor_splash() -> np.ndarray:
    n = int(1.5 * SR)
    t = t_axis(n)
    plunge = filt(rng.standard_normal(n), bandpass(150, 3000, 1.5)) * decay(n, 0.18, 0.003)
    bubbles = sum(
        np.sin(2 * np.pi * rng.uniform(400, 1200) * (1 + 0.6 * np.clip(t - s, 0, None)) * t)
        * decay(n, 0.04, 0.0)[np.clip(((t - s) * SR).astype(int), 0, n - 1)] * (t >= s)
        for s in rng.uniform(0.05, 0.9, 14)
    )
    return plunge + 0.15 * bubbles


def thunder(seconds: float, crack: float) -> np.ndarray:
    n = int(seconds * SR)
    t = t_axis(n)
    rumble = filt(rng.standard_normal(n), mul(brown, bandpass(25, 300, 1.5)))
    rumble /= np.max(np.abs(rumble))
    roll = slow_env(n, 2.5, 0.2, 1.0)
    env = np.clip(t / 0.15, 0, 1) * np.exp(-t / (seconds * 0.3))
    snap = filt(rng.standard_normal(n), bandpass(400, 5000, 1.5)) * decay(n, 0.08, 0.002)
    return rumble * roll * env + crack * snap


def hull_bump(hard: bool) -> np.ndarray:
    n = int(0.7 * SR)
    t = t_axis(n)
    thud = np.sin(2 * np.pi * 55 * t) * decay(n, 0.09, 0.003)
    body = filt(rng.standard_normal(n), bandpass(80, 600, 2)) * decay(n, 0.05, 0.002)
    out = thud + 0.6 * body
    if hard:
        out += 0.8 * filt(rng.standard_normal(n), bandpass(600, 4000, 2)) * decay(n, 0.03, 0.0005)
        out += 0.2 * np.sin(2 * np.pi * 230 * t) * decay(n, 0.25)
    return out


def ground_scrape() -> np.ndarray:
    n = int(1.8 * SR)
    t = t_axis(n)
    grit = filt(rng.standard_normal(n), bandpass(150, 2500, 1.5))
    grain = 0.6 + 0.4 * np.abs(filt(rng.standard_normal(n), lowpass(30, 2)) * 20).clip(0, 1)
    env = np.clip(t / 0.1, 0, 1) * np.exp(-t / 0.8)
    thud = np.zeros(n)
    bump = hull_bump(False)
    thud[: len(bump)] = bump
    return grit * grain * env + 0.5 * thud


def ground_crunch() -> np.ndarray:
    n = int(1.4 * SR)
    t = t_axis(n)
    hits = np.zeros(n)
    for s in np.sort(rng.uniform(0.0, 0.6, 16)):
        m = int(0.03 * SR)
        x = filt(rng.standard_normal(m), bandpass(500, 5000, 2)) * decay(m, 0.006, 0.0002)
        hits += burst(n, int(s * SR), m, x * rng.uniform(0.4, 1.0) * np.exp(-s / 0.4), False)
    thud = np.sin(2 * np.pi * 50 * t) * decay(n, 0.15, 0.002)
    grind = filt(rng.standard_normal(n), bandpass(100, 1200, 2)) * np.clip(t / 0.05, 0, 1) * np.exp(-t / 0.5)
    return hits * 1.4 + thud + 0.4 * grind


def ui_click(freq: float) -> np.ndarray:
    n = int(0.05 * SR)
    t = t_axis(n)
    return np.sin(2 * np.pi * freq * t) * decay(n, 0.008, 0.0005)


def coin() -> np.ndarray:
    n = int(0.9 * SR)
    t = t_axis(n)
    a = np.sin(2 * np.pi * 1568 * t) * decay(n, 0.12, 0.001) * (t < 0.12)
    b2 = np.where(t >= 0.09, 1.0, 0.0)
    tb = np.clip(t - 0.09, 0, None)
    b = (np.sin(2 * np.pi * 2093 * tb) + 0.3 * np.sin(2 * np.pi * 4186 * tb)) * np.exp(-tb / 0.25) * b2
    return a + b


def quiz_right() -> np.ndarray:
    """Soft two-note chime (ticket 63): a rising fourth, bell-like partials, gentle decay."""
    n = int(0.75 * SR)
    t = t_axis(n)
    out = np.zeros(n)
    for at, f0 in ((0.0, 1046.5), (0.11, 1396.9)):
        tb = np.clip(t - at, 0, None)
        on = np.where(t >= at, 1.0, 0.0)
        env = np.exp(-tb / 0.22) * np.clip(tb / 0.004, 0, 1)
        out += on * env * (np.sin(2 * np.pi * f0 * tb) + 0.25 * np.sin(2 * np.pi * 2 * f0 * tb))
    return out


def quiz_wrong() -> np.ndarray:
    """Low soft blip (ticket 63): a short falling tone, rounded edges."""
    n = int(0.28 * SR)
    t = t_axis(n)
    f = 220.0 - 60.0 * t / t[-1]
    phase = 2 * np.pi * np.cumsum(f) / SR
    tone_ = np.sin(phase) + 0.3 * np.sin(2 * phase) + 0.12 * np.sin(3 * phase)
    return tone_ * np.exp(-t / 0.09) * np.clip(t / 0.006, 0, 1)


def beep(freq: float, length_s: float) -> np.ndarray:
    n = int(length_s * SR)
    return fade_edges(tone(freq, n, ((1, 1.0), (3, 0.12))), 0.004, 0.008)


def silence(s: float) -> np.ndarray:
    return np.zeros(int(s * SR))


def alarm_shallow() -> np.ndarray:
    hi, lo = beep(1320, 0.16), beep(990, 0.16)
    gap = silence(0.04)
    return np.concatenate([hi, gap, lo, gap, hi, gap, lo, silence(0.05)])


def alarm_drag() -> np.ndarray:
    b, gap = beep(1760, 0.1), silence(0.07)
    return np.concatenate([b, gap, b, gap, b, silence(0.05)])


def alarm_grounding() -> np.ndarray:
    n = int(0.9 * SR)
    odd = tuple((k, 1.0 / k) for k in (1, 3, 5, 7, 9, 11))
    return fade_edges(tone(110.0, n, odd), 0.01, 0.06)


def squall_bell() -> np.ndarray:
    n = int(2.2 * SR)
    t = t_axis(n)
    f0 = 660.0
    parts = ((1.0, 1.0, 1.2), (2.76, 0.5, 0.6), (5.4, 0.25, 0.3), (0.5, 0.3, 1.6))
    return sum(a * np.sin(2 * np.pi * f0 * r * t) * decay(n, tau, 0.003) for r, a, tau in parts)


def sail_flog() -> np.ndarray:
    n = int(0.18 * SR)
    crack = filt(rng.standard_normal(n), bandpass(400, 5000, 1.5)) * decay(n, 0.018, 0.0008)
    snap = np.sin(2 * np.pi * 140 * t_axis(n)) * decay(n, 0.03, 0.001)
    return crack + 0.4 * snap


def gull(calls: int) -> np.ndarray:
    parts = []
    for _ in range(calls):
        m = int(rng.uniform(0.28, 0.42) * SR)
        t = t_axis(m)
        u = t / t[-1]
        f0 = rng.uniform(1500, 1900)
        f = f0 * (1.0 + 0.25 * np.sin(np.pi * u)) * (1.0 - 0.35 * u) * (1 + 0.015 * np.sin(2 * np.pi * 28 * t))
        x = tone(f, m, ((1, 1.0), (2, 0.5), (3, 0.3), (4, 0.15)))
        x *= np.sin(np.pi * u) ** 0.7
        parts += [x, silence(rng.uniform(0.08, 0.2))]
    return np.concatenate(parts)


def whale_blow() -> np.ndarray:
    """Ticket 29: a humpback's blow heard from a distance: a breathy roar of air and spray with a
    hollow low resonance, quick to start, fading over about two seconds. Own random stream, so
    adding it changes no other sound."""
    r = np.random.default_rng(2901)
    n = int(2.6 * SR)
    t = t_axis(n)
    env = np.clip(t / 0.08, 0, 1) * np.exp(-np.clip(t - 0.25, 0, None) / 0.7)
    air = filt(r.standard_normal(n), mul(pink, bandpass(150, 2500, 1.5))) * env
    air /= np.max(np.abs(air))
    body = filt(r.standard_normal(n), bandpass(70, 220, 2.0)) * env
    body /= np.max(np.abs(body))
    hiss = filt(r.standard_normal(n), bandpass(2500, 7000, 1.5)) * np.exp(-t / 0.35)
    hiss /= np.max(np.abs(hiss))
    return air + 0.6 * body + 0.15 * hiss


def marine_splash() -> np.ndarray:
    """Ticket 29: a leaping dolphin, manta or whale falling back in: a slap, a plunge of noise
    and a few bubbles. Own random stream."""
    r = np.random.default_rng(2902)
    n = int(1.3 * SR)
    t = t_axis(n)
    slap = filt(r.standard_normal(n), bandpass(300, 5000, 1.5)) * decay(n, 0.05, 0.001)
    plunge = filt(r.standard_normal(n), bandpass(120, 2500, 1.5)) * decay(n, 0.25, 0.01)
    bubbles = sum(
        np.sin(2 * np.pi * r.uniform(500, 1400) * (1 + 0.5 * np.clip(t - s, 0, None)) * t)
        * decay(n, 0.03, 0.0)[np.clip(((t - s) * SR).astype(int), 0, n - 1)] * (t >= s)
        for s in r.uniform(0.08, 0.8, 10)
    )
    return slap + 0.8 * plunge + 0.12 * bubbles


def horn(seconds: float, f0: float = 180.0) -> np.ndarray:
    """Ticket 59: a boat's air horn: a 180 Hz and a 360 Hz sawtooth (band-limited, 1/k harmonics)
    mixed, with a 0.05 s attack and a 0.15 s release. horn_prolonged is 5 s, horn_short 1 s.
    Ticket 62: the freighter's fog horn is the same at f0 = 90 Hz (ship_horn_prolonged)."""
    n = int(seconds * SR)
    saw = lambda f: tuple((k, 1.0 / k) for k in range(1, int(8000 / f) + 1))
    x = tone(f0, n, saw(f0)) + 0.6 * tone(2.0 * f0, n, saw(2.0 * f0), 0.7)
    return fade_edges(x, 0.05, 0.15)


def ship_horn(seconds: float) -> np.ndarray:
    """Ticket 62: a ship's deep fog horn: horn() at 90 Hz with a slower 0.3 s swell and release
    and a little low rumble under it."""
    n = int(seconds * SR)
    x = horn(seconds, 90.0) + 0.25 * shaped_noise(n, bandpass(50, 200, 2))
    return fade_edges(x, 0.3, 0.4)


def fire_crackle(n: int) -> np.ndarray:
    """Ticket 62 (for ticket 61's engine fire): a burning compartment: a low roar (band-limited
    noise breathing slowly) under dense wood-and-plastic crackles (short bright noise bursts) and
    a few louder pops."""
    roar = shaped_noise(n, mul(brown, bandpass(60, 900, 1.5))) * slow_env(n, 0.75, 0.6, 1.0)

    def crack():
        m = int(rng.uniform(0.002, 0.012) * SR)
        x = filt(rng.standard_normal(m), bandpass(1500, 9000, 1.5))
        return x * decay(m, rng.uniform(0.001, 0.004), 0.0002) * rng.uniform(0.15, 0.7)

    def pop():
        m = int(0.04 * SR)
        x = filt(rng.standard_normal(m), bandpass(300, 4000, 1.5))
        return x * decay(m, 0.01, 0.0005) * rng.uniform(0.6, 1.0)

    return 0.55 * roar / np.max(np.abs(roar)) + events(n, 60.0, crack) + events(n, 1.5, pop)


def crew_call() -> np.ndarray:
    """Ticket 59: the soft two-note chime of a crew call (0.3 s): two sine notes, a fourth apart."""
    n = int(0.3 * SR)
    t = t_axis(n)
    a = np.sin(2 * np.pi * 784 * t) * decay(n, 0.08, 0.012) * (t < 0.15)
    tb = np.clip(t - 0.12, 0, None)
    b = np.sin(2 * np.pi * 1047 * tb) * np.exp(-tb / 0.07) * np.clip(tb / 0.012, 0, 1) * (t >= 0.12)
    return a + 0.9 * b


def vhf_squelch() -> np.ndarray:
    """Ticket 60: the VHF's squelch tail (0.2 s): white noise band-passed to a radio's 300 Hz to
    3 kHz voice band, with a fast attack and a short decay."""
    n = int(0.2 * SR)
    r = np.random.default_rng(60)
    hiss = filt(r.standard_normal(n), bandpass(300, 3000, 2.0))
    t = t_axis(n)
    env = np.clip(t / 0.004, 0, 1) * np.exp(-np.clip(t - 0.12, 0, None) / 0.03)
    return hiss * env


# --- music ---------------------------------------------------------------------------------

NOTE = {"C": 0, "C#": 1, "Db": 1, "D": 2, "Eb": 3, "E": 4, "F": 5, "F#": 6, "G": 7, "G#": 8,
        "Ab": 8, "A": 9, "Bb": 10, "B": 11}


def midi(name: str, octave: int) -> float:
    return 440.0 * 2 ** ((NOTE[name] + 12 * (octave + 1) - 69) / 12.0)


def pad(chords: list, seconds: float, bright: float, pulse_hz: float = 0.0) -> np.ndarray:
    """Soft additive pad: each chord sustains for seconds / len(chords) with raised-cosine
    crossfades that wrap around, every partial rounded to whole cycles over the loop."""
    n = int(seconds * SR)
    t = t_axis(n)
    seg = n // len(chords)
    xf = int(3.0 * SR)
    out = np.zeros(n)
    for i, notes in enumerate(chords):
        idx = (np.arange(seg + xf) + i * seg - xf // 2) % n
        w = np.ones(seg + xf)
        ramp = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, xf))
        w[:xf] = ramp
        w[-xf:] = ramp[::-1]
        env = np.zeros(n)
        np.add.at(env, idx, w)
        voice = np.zeros(n)
        for name, octave in notes:
            for detune in (-0.0025, 0.0025):
                f = midi(name, octave) * (1 + detune)
                for k, a in ((1, 1.0), (2, 0.35 * bright), (3, 0.18 * bright), (4, 0.08 * bright)):
                    fk = cyc(f * k, n)
                    voice += a * np.sin(2 * np.pi * fk * t + rng.uniform(0, 2 * np.pi))
        out += voice * env
    shimmer = slow_env(n, 0.1, 0.8, 1.0)
    out *= shimmer
    if pulse_hz > 0:
        p = cyc(pulse_hz, n)
        out *= 0.75 + 0.25 * np.sin(2 * np.pi * p * t) ** 2
    return out


def music_calm() -> np.ndarray:
    chords = [
        [("D", 3), ("A", 3), ("F#", 4), ("A", 4)],  # D
        [("B", 2), ("F#", 3), ("D", 4), ("B", 4)],  # Bm
        [("G", 2), ("D", 3), ("B", 3), ("G", 4)],  # G
        [("A", 2), ("E", 3), ("C#", 4), ("A", 4)],  # A
        [("D", 3), ("A", 3), ("F#", 4), ("D", 5)],  # D
        [("E", 3), ("B", 3), ("G", 4), ("B", 4)],  # Em
        [("G", 2), ("D", 3), ("B", 3), ("D", 5)],  # G
        [("A", 2), ("E", 3), ("C#", 4), ("E", 4)],  # A
    ]
    return pad(chords, 90.0, 0.6)


def music_tense() -> np.ndarray:
    chords = [
        [("D", 2), ("A", 2), ("F", 3), ("D", 4)],  # Dm
        [("Bb", 1), ("F", 2), ("D", 3), ("F", 4)],  # Bb
        [("G", 2), ("D", 3), ("Bb", 3), ("G", 4)],  # Gm
        [("A", 1), ("E", 2), ("C#", 3), ("A", 3)],  # A
        [("D", 2), ("A", 2), ("F", 3), ("A", 4)],  # Dm
        [("C", 2), ("G", 2), ("E", 3), ("G", 4)],  # C
        [("Bb", 1), ("F", 2), ("D", 3), ("Bb", 3)],  # Bb
        [("A", 1), ("E", 2), ("C#", 3), ("E", 4)],  # A
    ]
    return pad(chords, 90.0, 1.0, pulse_hz=1.5)


# --- output --------------------------------------------------------------------------------

LOOPS = {
    "wind_light": (wind_light, 12.0),
    "wind_strong": (wind_strong, 12.0),
    "rigging_whistle": (rigging_whistle, 10.0),
    "bow_wave": (bow_wave, 8.0),
    "hull_rush": (hull_rush, 8.0),
    "water_slap": (water_slap, 9.0),
    "wake_fizz": (wake_fizz, 6.0),
    "surf": (surf, 13.0),
    "sail_luff": (sail_luff, 6.0),
    "engine": (engine, 4.0),
    "rain_deck": (rain_deck, 8.0),
    "rain_sea": (rain_sea, 8.0),
    "chain_run": (chain_run, 4.0),
    "windlass": (windlass, 4.0),
    "fire_crackle": (fire_crackle, 6.0),
}

ONE_SHOTS = {
    "boom_bang": boom_bang,
    "winch_click": winch_click,
    "furler_run": furler_run,
    "engine_start": engine_start,
    "engine_stop": engine_stop,
    "anchor_splash": anchor_splash,
    "thunder_near": lambda: thunder(6.0, 0.8),
    "thunder_far": lambda: thunder(7.0, 0.0),
    "hull_bump_soft": lambda: hull_bump(False),
    "hull_bump_hard": lambda: hull_bump(True),
    "ground_scrape": ground_scrape,
    "ground_crunch": ground_crunch,
    "ui_click": lambda: ui_click(2200.0),
    "ui_back": lambda: ui_click(1300.0),
    "coin": coin,
    "quiz_right": quiz_right,
    "quiz_wrong": quiz_wrong,
    "alarm_shallow": alarm_shallow,
    "alarm_drag": alarm_drag,
    "alarm_grounding": alarm_grounding,
    "squall_bell": squall_bell,
    "sail_flog_1": sail_flog,
    "sail_flog_2": sail_flog,
    "sail_flog_3": sail_flog,
    "gull_1": lambda: gull(2),
    "gull_2": lambda: gull(3),
    "gull_3": lambda: gull(1),
    "whale_blow": whale_blow,
    "marine_splash": marine_splash,
    "horn_prolonged": lambda: horn(5.0),
    "horn_short": lambda: horn(1.0),
    "ship_horn_prolonged": lambda: ship_horn(5.0),
    "crew_call": crew_call,
    "vhf_squelch": vhf_squelch,
}

MUSIC_TRACKS = {"music_calm": music_calm, "music_tense": music_tense}


def measure(path: str, loop: bool) -> dict:
    x, sr = sf.read(path, dtype="float64")
    if x.ndim > 1:
        x = x.mean(axis=1)
    e = int(EDGE_MS / 1000.0 * sr)
    rms = lambda a: float(np.sqrt(np.mean(a * a)))
    steps = np.abs(np.diff(x))
    with open(path, "rb") as f:
        md5 = hashlib.md5(f.read()).hexdigest()
    return {
        "md5": md5,
        "loop": loop,
        "seconds": round(len(x) / sr, 3),
        "peak_dbfs": round(20 * np.log10(np.max(np.abs(x)) + 1e-12), 2),
        "edge_rms_first": round(rms(x[:e]), 4),
        "edge_rms_last": round(rms(x[-e:]), 4),
        "seam_step": round(float(abs(x[0] - x[-1])), 4),
        "p99_step": round(float(np.percentile(steps, 99)), 4),
    }


def loop_starts(x: np.ndarray, count: int = 12) -> list:
    """Candidate rotations of a periodic loop (each still seamless), best first: where the 10 ms
    before and after the seam have the closest level and the seam step is smallest."""
    n, e = len(x), int(EDGE_MS / 1000.0 * SR)
    ext = np.concatenate([x, x[:e]])
    c = np.concatenate([[0.0], np.cumsum(ext * ext)])
    rms = np.sqrt((c[e:e + n] - c[:n]) / e)  # rms[k]: the window starting at k
    after, before = rms, np.roll(rms, e)  # before[k]: the window ending at k
    step = np.abs(x - np.roll(x, 1))
    order = np.argsort(np.abs(after - before) + 2.0 * step)
    picks: list = []
    for k in order:  # well apart, so a bad encode at one does not repeat at the next
        if all(abs(int(k) - p) > SR // 20 for p in picks):
            picks.append(int(k))
        if len(picks) >= count:
            break
    return [np.roll(x, -k) for k in picks]


def loop_ok(m: dict) -> bool:
    edge = abs(m["edge_rms_first"] - m["edge_rms_last"])
    return edge < 0.015 and m["seam_step"] < 0.015 and m["peak_dbfs"] < -1.5


def write(folder: str, name: str, x: np.ndarray, loop: bool, levels: dict) -> None:
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, name + ".ogg")
    rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
    for y in loop_starts(norm(x)) if loop else [x]:
        sf.write(path, norm(y).astype(np.float32), SR, format="OGG", subtype="VORBIS")
        levels[rel] = measure(path, loop)
        if not loop or loop_ok(levels[rel]):
            break
    else:
        raise SystemExit(f"{rel}: no rotation encodes seamlessly: {levels[rel]}")
    print(f"{rel}: {levels[rel]['seconds']} s, peak {levels[rel]['peak_dbfs']} dBFS")


def main() -> int:
    only = None
    if len(sys.argv) > 2 and sys.argv[1] == "--measure":
        with open(LEVELS) as f:
            levels = json.load(f)
        for path in sys.argv[2:]:
            rel = os.path.relpath(os.path.abspath(path), ROOT).replace(os.sep, "/")
            levels[rel] = measure(os.path.join(ROOT, rel), False)
            print(f"{rel}: {levels[rel]['seconds']} s, peak {levels[rel]['peak_dbfs']} dBFS")
        with open(LEVELS, "w") as f:
            json.dump(dict(sorted(levels.items())), f, indent=1)
            f.write("\n")
        return 0
    if len(sys.argv) > 2 and sys.argv[1] == "--only":
        only = set(sys.argv[2].split(","))
    levels: dict = {}
    with open(LEVELS) as f:
        old = json.load(f)
    if only is not None:
        levels = old
    else:
        levels = {k: v for k, v in old.items() if k in RECORDED}
    want = lambda name: only is None or name in only
    for name, (fn, seconds) in LOOPS.items():
        if want(name):
            write(SFX, name, fn(int(seconds * SR)), True, levels)
    for name, fn in ONE_SHOTS.items():
        if want(name):
            write(SFX, name, fade_edges(fn(), 0.0005, 0.02), False, levels)
    for name, fn in MUSIC_TRACKS.items():
        if want(name):
            write(MUSIC, name, fn(), True, levels)
    with open(LEVELS, "w") as f:
        json.dump(dict(sorted(levels.items())), f, indent=1)
        f.write("\n")
    print(f"wrote {len(levels)} files and {os.path.relpath(LEVELS, ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
