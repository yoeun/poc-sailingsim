"""Smoke tests for tools/audio/add_sound.py (#30), on a temporary copy of the files it edits."""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import sys

import numpy as np
import pytest
import soundfile as sf

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import add_sound  # noqa: E402
import synth  # noqa: E402

SR = 48000


@pytest.fixture
def root(tmp_path):
    for rel in ("tools/audio/synth.py", "audio/levels.json", "CREDITS.md"):
        os.makedirs(tmp_path / os.path.dirname(rel), exist_ok=True)
        shutil.copy(os.path.join(synth.ROOT, rel), tmp_path / rel)
    return tmp_path


def wav(path, x: np.ndarray) -> str:
    sf.write(str(path), x.astype(np.float32), SR, subtype="PCM_16")
    return str(path)


def sine_loop(seconds: float = 2.0, amp: float = 0.5) -> np.ndarray:
    t = np.arange(int(SR * seconds)) / SR
    return amp * np.sin(2 * np.pi * 220.0 * t)  # 440 whole cycles: periodic


def run(root, *args: str) -> int:
    return add_sound.main([*args, "--no-import", "--root", str(root)])


def test_adds_a_looping_sfx(root, tmp_path):
    src = wav(tmp_path / "hum.wav", sine_loop())
    assert run(root, src, "test_hum", "--sfx", "--loop", "--credit", "Test tone, CC0.") == 0
    rel = "audio/sfx/test_hum.ogg"
    ogg = root / rel
    assert ogg.exists()
    assert sf.info(str(ogg)).format == "OGG"
    entry = json.load(open(root / "audio/levels.json"))[rel]
    assert entry["md5"] == hashlib.md5(ogg.read_bytes()).hexdigest()
    assert entry["loop"] is True
    assert entry["peak_dbfs"] < -1.0
    assert f'"{rel}",' in (root / "tools/audio/synth.py").read_text()
    assert "audio/music/menu_seaside_evening.ogg" in (root / "tools/audio/synth.py").read_text()
    credits = (root / "CREDITS.md").read_text()
    assert f"- `{rel}`: Test tone, CC0." in credits
    assert credits.index(rel) > credits.index("## Audio")


def test_music_goes_to_audio_music_and_a_hot_source_is_scaled(root, tmp_path):
    src = wav(tmp_path / "loud.wav", sine_loop(amp=0.999))
    assert run(root, src, "test_loud", "--music", "--credit", "Test.") == 0
    entry = json.load(open(root / "audio/levels.json"))["audio/music/test_loud.ogg"]
    assert entry["loop"] is False
    assert -2.5 < entry["peak_dbfs"] < -1.0


def test_a_seam_is_refused_and_nothing_is_written(root, tmp_path):
    x = np.linspace(0.0, 0.5, SR)  # a ramp: the end does not meet the start
    src = wav(tmp_path / "ramp.wav", x)
    levels = (root / "audio/levels.json").read_text()
    assert run(root, src, "test_ramp", "--sfx", "--loop", "--credit", "Test.") == 1
    assert not (root / "audio/sfx/test_ramp.ogg").exists()
    assert not (root / "audio/sfx/test_ramp.ogg.tmp.ogg").exists()
    assert (root / "audio/levels.json").read_text() == levels


def test_existing_file_and_bad_name_are_refused(root, tmp_path):
    src = wav(tmp_path / "hum.wav", sine_loop())
    assert run(root, src, "Bad-Name", "--sfx", "--credit", "Test.") == 1
    assert run(root, src, "test_hum", "--sfx", "--credit", "Test.") == 0
    assert run(root, src, "test_hum", "--sfx", "--credit", "Test.") == 1
    assert run(root, src, "test_hum", "--sfx", "--credit", "Test.", "--force") == 0
    assert (root / "CREDITS.md").read_text().count("`audio/sfx/test_hum.ogg`") == 1


def test_set_import_loop(tmp_path):
    p = tmp_path / "x.ogg.import"
    p.write_text("[params]\n\nloop=false\nloop_offset=0\n")
    add_sound.set_import_loop(str(p), True)
    assert "loop=true\nloop_offset=0" in p.read_text()
