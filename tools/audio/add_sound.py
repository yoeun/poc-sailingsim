#!/usr/bin/env python3
"""Adds a supplied sound (a recording, a track) to the game in one step (#30).

    tools/audio/.venv/bin/python tools/audio/add_sound.py <source> <name> (--sfx | --music)
        [--loop] --credit "<source and licence>" [--force] [--no-import]

Set up the venv once:  python3 -m venv tools/audio/.venv && tools/audio/.venv/bin/pip install -r tools/audio/requirements.txt

What it does, in order (nothing is written until the checks pass):
  1. Reads <source> (anything libsndfile reads: WAV, FLAC, AIFF, OGG) and, if it peaks at or over
     -1 dBFS, scales it to PEAK_FIX_DBFS.
  2. Encodes audio/sfx/<name>.ogg or audio/music/<name>.ogg as Ogg Vorbis at the source's rate and
     channels, in blocks (one big soundfile write of a long track segfaults). Homebrew's ffmpeg
     has no Vorbis encoder, so it is not used.
  3. With --loop, checks the decoded file loops seamlessly (synth.loop_ok); if not, deletes it and
     stops. A long track that does not loop cleanly loops in code instead (MenuMusic, a crossfade).
  4. Records the file's levels in audio/levels.json (synth.measure) and lists it in synth.RECORDED,
     so a full synth.py run keeps the entry; tests/test_audio.gd checks both.
  5. Adds a CREDITS.md line under "## Audio" (tests/test_audio.gd needs every file credited).
  6. Runs the Godot import, sets loop=true|false in the .ogg.import, imports again, and restores
     default_bus_layout.tres and project.godot if the import rewrote them (it does).
Wiring it into the game (a cue in audio/cue_table.tres, an AudioDirector layer, a player) is the
add-sound skill's job (.claude/skills/add-sound/SKILL.md).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys

import numpy as np
import soundfile as sf

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import synth  # noqa: E402  (measure, loop_ok: one definition of the numbers the tests check)

PEAK_LIMIT_DBFS = -1.0  # tests/test_audio.gd: every file peaks under this
PEAK_FIX_DBFS = -1.5
BLOCK = 4096
NAME_RE = re.compile(r"^[a-z][a-z0-9_]*$")
RESTORE = ("default_bus_layout.tres", "project.godot")
GODOT_APP = "/Applications/Godot.app/Contents/MacOS/Godot"


class AddSoundError(Exception):
    pass


def parse(argv: list[str]) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("source")
    ap.add_argument("name", help="snake_case file name without .ogg")
    kind = ap.add_mutually_exclusive_group(required=True)
    kind.add_argument("--sfx", action="store_true", help="a sound effect: audio/sfx/")
    kind.add_argument("--music", action="store_true", help="background music: audio/music/")
    ap.add_argument("--loop", action="store_true", help="the stream loops by itself (seam checked)")
    ap.add_argument("--credit", required=True, help="source and licence, for CREDITS.md")
    ap.add_argument("--force", action="store_true", help="replace an existing file of that name")
    ap.add_argument("--no-import", action="store_true", help="skip the Godot import")
    ap.add_argument("--root", default=synth.ROOT, help=argparse.SUPPRESS)  # tests
    return ap.parse_args(argv)


def peak_dbfs(x: np.ndarray) -> float:
    return float(20.0 * np.log10(np.max(np.abs(x)) + 1e-12))


def encode(src: str, dst: str, gain: float) -> None:
    info = sf.info(src)
    with sf.SoundFile(dst, "w", info.samplerate, info.channels, format="OGG", subtype="VORBIS") as out:
        for b in sf.blocks(src, blocksize=BLOCK, dtype="float32", always_2d=True):
            out.write(b * gain)


def add_recorded(synth_path: str, rel: str) -> None:
    text = open(synth_path).read()
    m = re.search(r"^RECORDED = \((.*?)\)\n", text, re.S | re.M)
    if m is None:
        raise AddSoundError(f"{synth_path}: no RECORDED = (...) tuple")
    items = set(re.findall(r'"([^"]+)"', m.group(1)))
    items.add(rel)
    body = "".join(f'    "{i}",\n' for i in sorted(items))
    text = text[: m.start()] + f"RECORDED = (\n{body})\n" + text[m.end():]
    with open(synth_path, "w") as f:
        f.write(text)


def add_credit(credits_path: str, rel: str, credit: str) -> None:
    lines = open(credits_path).read().split("\n")
    if any(f"`{rel}`" in ln for ln in lines):
        return
    start = next((i for i, ln in enumerate(lines) if ln.startswith("## Audio")), None)
    if start is None:
        raise AddSoundError(f"{credits_path}: no '## Audio' section")
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("## ")), len(lines))
    while end > start + 1 and lines[end - 1].strip() == "":
        end -= 1
    lines.insert(end, f"- `{rel}`: {credit}")
    with open(credits_path, "w") as f:
        f.write("\n".join(lines))


def record_levels(levels_path: str, rel: str, entry: dict) -> None:
    with open(levels_path) as f:
        levels = json.load(f)
    levels[rel] = entry
    with open(levels_path, "w") as f:
        json.dump(dict(sorted(levels.items())), f, indent=1)
        f.write("\n")


def set_import_loop(import_path: str, loop: bool) -> None:
    text = open(import_path).read()
    text, n = re.subn(r"^loop=(true|false)$", f"loop={'true' if loop else 'false'}", text, flags=re.M)
    if n != 1:
        raise AddSoundError(f"{import_path}: expected one loop= line, found {n}")
    with open(import_path, "w") as f:
        f.write(text)


def godot_import(root: str, rel: str, loop: bool) -> None:
    godot = os.environ.get("GODOT") or (GODOT_APP if os.path.exists(GODOT_APP) else shutil.which("godot"))
    if not godot:
        raise AddSoundError("Godot not found (set GODOT)")
    clean = {
        p: subprocess.run(["git", "-C", root, "diff", "--quiet", "--", p]).returncode == 0
        for p in RESTORE
    }
    cmd = [godot, "--headless", "--path", root, "--import"]
    subprocess.run(cmd, check=True, capture_output=True)
    set_import_loop(os.path.join(root, rel + ".import"), loop)
    subprocess.run(cmd, check=True, capture_output=True)
    for p, was_clean in clean.items():
        if was_clean and subprocess.run(["git", "-C", root, "diff", "--quiet", "--", p]).returncode:
            subprocess.run(["git", "-C", root, "checkout", "--", p], check=True)
            print(f"restored {p} (the import rewrote it)")


def add_sound(a: argparse.Namespace) -> str:
    if not NAME_RE.match(a.name):
        raise AddSoundError(f"name {a.name!r}: use snake_case (a-z, 0-9, _), no extension")
    if not os.path.isfile(a.source):
        raise AddSoundError(f"{a.source}: no such file")
    root = os.path.abspath(a.root)
    rel = f"audio/{'music' if a.music else 'sfx'}/{a.name}.ogg"
    dst = os.path.join(root, rel)
    if os.path.exists(dst) and not a.force:
        raise AddSoundError(f"{rel} exists (--force replaces it)")

    x, _sr = sf.read(a.source, dtype="float32", always_2d=True)
    if x.size == 0:
        raise AddSoundError(f"{a.source}: no audio")
    pk = peak_dbfs(x)
    gain = 1.0
    if pk >= PEAK_LIMIT_DBFS:
        gain = 10.0 ** ((PEAK_FIX_DBFS - pk) / 20.0)
        print(f"source peaks at {pk:.2f} dBFS: scaled to {PEAK_FIX_DBFS} dBFS")
    del x

    os.makedirs(os.path.dirname(dst), exist_ok=True)
    tmp = dst + ".tmp.ogg"
    encode(a.source, tmp, gain)
    entry = synth.measure(tmp, a.loop)
    if entry["peak_dbfs"] >= PEAK_LIMIT_DBFS:
        os.remove(tmp)
        raise AddSoundError(f"encoded peak {entry['peak_dbfs']} dBFS is not under {PEAK_LIMIT_DBFS}")
    if a.loop and not synth.loop_ok(entry):
        os.remove(tmp)
        raise AddSoundError(
            "not a seamless loop: edge rms %.4f / %.4f, seam step %.4f (need a difference and a step"
            " under 0.015). Trim the source at zero crossings of equal level, or drop --loop and loop"
            " it in code with a crossfade (ui/menus/menu_music.gd)."
            % (entry["edge_rms_first"], entry["edge_rms_last"], entry["seam_step"])
        )
    os.replace(tmp, dst)
    entry = synth.measure(dst, a.loop)  # the same bytes; measured at its final path

    record_levels(os.path.join(root, "audio", "levels.json"), rel, entry)
    add_recorded(os.path.join(root, "tools", "audio", "synth.py"), rel)
    add_credit(os.path.join(root, "CREDITS.md"), rel, a.credit)
    if not a.no_import:
        godot_import(root, rel, a.loop)
    print(f"{rel}: {entry['seconds']} s, peak {entry['peak_dbfs']} dBFS, loop {a.loop}")
    print("next: wire it in (the add-sound skill), then tools/check.sh --changed")
    return rel


def main(argv: list[str] | None = None) -> int:
    try:
        add_sound(parse(sys.argv[1:] if argv is None else argv))
    except AddSoundError as e:
        print(f"add_sound: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
