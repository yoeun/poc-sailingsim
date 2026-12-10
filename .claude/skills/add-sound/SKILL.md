---
name: add-sound
description: Use when adding, replacing or wiring a sound effect, ambience loop or music track in the sailing sim (a WAV/FLAC/OGG the user supplies, or a new cue or layer for an existing file).
---

# Add a sound

The mechanical part (convert, peak, loop seam, levels.json, synth.py RECORDED, CREDITS.md, Godot
import, loop flag) is one command: `tools/audio/add_sound.py`. This skill covers the choices
around it and the wiring. Work in the issue's worktree, as for any change (never in main).

## 1. Ask: background music or a sound effect?

Ask the user unless they already said. Then decide the rest from what the sound is for; ask only
what you cannot tell:

| | Music | Sound effect |
|---|---|---|
| folder, flag | `audio/music/`, `--music` | `audio/sfx/`, `--sfx` |
| bus | `Music` (Music volume) | `Ambience` (Ambience volume) for surroundings; `Boat` (Effects volume) for the boat and its gear; `UI` (Effects volume) for menus and clicks; `Alarms` (Master only, never ducked) for alarms |
| plays as | a player of its own (menu, scene), or an AudioDirector music layer in the World | a one-shot cue (`Cues.play`) or a continuous AudioDirector layer |

Loop or not:
- `--loop` only for a file that loops seamlessly by itself (synth-style loops, ambience beds).
  Every AudioDirector layer must be a looping stream (`test_every_cue_and_layer_has_a_playable_stream`).
- A long track with an intro or a fade-out tail: no `--loop`; loop it in code with a crossfade.
  The pattern is `MenuMusic` (`ui/menus/menu_music.gd`): two players, the next pass starts
  `XFADE_S` before the end, equal-power gains.

Also ask for the credit (source and licence) if it is not known. A supplied file must be CC0,
explicitly licensed, or supplied by Yoeun; say which.

## 2. Run the script

```sh
# once per worktree (the venv is git-ignored):
python3 -m venv tools/audio/.venv && tools/audio/.venv/bin/pip install -r tools/audio/requirements.txt
tools/audio/.venv/bin/python tools/audio/add_sound.py "<source>" <snake_name> --sfx|--music [--loop] \
    --credit "<what it is>, <source>, <licence> (#<issue>)"
```

It refuses (writing nothing) a bad name, an existing file (`--force` replaces), or `--loop` on a
file that does not loop seamlessly. Read its output: a hot source is scaled to -1.5 dBFS peak.
Check `git status`: expect the `.ogg`, its `.ogg.import`, `audio/levels.json`,
`tools/audio/synth.py` and `CREDITS.md`, nothing else.

## 3. Wire it

- **One-shot cue.** Add to `audio/cue_table.tres`: an `[ext_resource type="AudioStream"
  uid="<uid from the .ogg.import>" path="res://audio/sfx/<name>.ogg" id="<n>_<name>"]`, a
  `[sub_resource type="Resource" id="Cue_<name>"]` (`script = ExtResource("1_cue")`, `name`,
  `streams`, `bus`, `volume_db`, and as needed `pitch_min`/`pitch_max`, `positional`,
  `unit_size`, `max_distance`, `caption_key`), and `SubResource("Cue_<name>")` in the `cues`
  array at the end. Several takes of one sound go in one cue's `streams` (one is picked per
  play). Play it with `Cues.play(&"<name>")` (or `Cues.play(&"<name>", world_pos)` when
  positional) from the event that causes it.
- **Continuous layer (World).** The cue as above, plus an entry in `AudioDirector.LAYERS`
  (`audio/audio_director.gd`: `&"2d"` or a point on the boat) and a rule in `update_targets`
  that sets its 0..1 target from simulation values. Mind the mix rules there (alarms duck Music
  and Ambience, passage mode, `ambience_only` in the menu).
- **Music or a sound of one screen.** An `AudioStreamPlayer` (or `MenuMusic`-style node) owned by
  that screen, on the right bus, freed with it.
- **Caption.** A `caption_key` needs the key in `data/text/en.csv`.

## 4. Test and check

- Add or extend a GUT test: the cue exists and plays on its event, or the player is on the right
  bus with the right stream. The existing `tests/test_audio.gd` already checks levels, credits
  and cue streams for every file.
- `tools/check.sh --changed`, then the full `tools/check.sh` before the merge.
- If anything in this skill or the script turned out wrong or missing, fix it in the same branch
  and note it in the issue.

## Gotchas (all hit for real)

- Homebrew `ffmpeg` has no `libvorbis`; don't convert with it. The script uses soundfile, in
  blocks: one big `sf.write` of a 3 min track segfaults.
- The loop flag lives in the `.ogg.import` (`loop=`), not in code or the stream.
- A worktree's first `godot --import` (docs/building.md build step 3) rewrites `default_bus_layout.tres`
  (drops settings); later imports leave it. Restore it with `git checkout -- default_bus_layout.tres`
  before committing. The script restores it (and `project.godot`) only if it was clean before.
- A fresh worktree's first `godot --import` can leave audio unimported: tests then fail with
  `Could not preload resource file "res://audio/...ogg"`. Run the import again before blaming
  the change.
- Encoding is not byte-for-byte repeatable (Ogg stream serial numbers), so a re-encode always
  needs a new `levels.json` entry; the script measures after every encode. Never hand-edit md5s.
- A file in `audio/` without a `levels.json` entry or a `CREDITS.md` mention fails
  `tests/test_audio.gd`, only in the full check (or `--changed` on audio paths). A full
  `synth.py` run keeps supplied files' entries only because they are in `RECORDED`.
- Name tickets by issue number `#N` only (no T-numbers), in comments, credits and commits.
