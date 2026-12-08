# 26 Audio: boat, water, wind, weather, alarms and music

Milestone: M5 Feel and wildlife · Status: see README

## 1. Goal

The game sounds like being on a small sailboat: wind that rises with the apparent wind, water rushing along the hull, sails fluttering when they luff and cracking when they flog, the engine, the anchor chain, rain on deck, thunder, gulls, and clear alarm tones, mixed so nothing clips and the alarms always cut through. Every cue is driven by simulation values, so it works the same under auto-sail, hand sailing and in tests.

## 2. Depends on

- 04 (STW, AWS, heel, `world_velocity`), 05 (luff factor per sail, flogging, crash jibe event, trimming), 06 (engine state, throttle, start/stop), 07 (anchor drop, chain, windlass), 13 (weather kind, rain amount), 16 (lightning strikes with distance), 02 (`sea_scale`), 66 (reef surf band positions), 28 (birds near the boat), 19 / 65 / 20 / 07 (`Events.grounded`, `hull_contact`, shallow alarms, anchor dragging), 24 (payment), 55 (`Passage.started/stopped`), 21/50 (chart and menus open), 52 (bus volumes, captions setting).

## 3. Files

- `default_bus_layout.tres` (if 52 made it, extend it): Master → Music, Ambience, Boat, UI, Alarms
- `audio/audio_director.gd` (class `AudioDirector`, Node in World): all continuous layers and the mix rules
- `audio/cues.gd` (class `Cues`, autoload `Cues`): one-shot cues by name, voice limit, captions
- `audio/cue_table.tres` (cue name → stream(s), bus, volume dB, pitch range, 3D or not, caption key)
- `audio/sfx/*.ogg` (all sounds), `audio/music/*.ogg`
- `tools/audio/synth.py` (+ `requirements.txt`: numpy, soundfile): generates the first version of every effect procedurally (see Behaviour)
- `CREDITS.md` (every audio file with source and licence)
- `ui/hud/captions.gd` (caption line bottom centre above the engine pill)
- `tests/test_audio.gd`

## 4. Interfaces

```gdscript
# autoload Cues
func play(name: StringName, at: Vector3 = Vector3.INF) -> void   # INF = 2D
func set_caption_enabled(on: bool) -> void
const MAX_VOICES := 32
signal played(name: StringName)        # tests listen to this
```

```gdscript
class_name AudioDirector extends Node
func layer_volume_db(layer: StringName) -> float   # tests read the target volume of each continuous layer
```

## 5. Behaviour

**Buses and mix** (spec I33): Master with Music, Ambience, Boat, UI, Alarms. A compressor/limiter on Master (threshold −6 dB, ratio 4, ceiling −1 dB). Alarms duck Music −12 dB and Ambience −6 dB for as long as an alarm plays (+0.3 s release). Passage mode plays only Ambience at −10 dB (Boat and Music muted). The chart and menus lower Ambience 6 dB. No reverb anywhere in v1 (the cabin view, later, may add one). At most 32 voices: when full, the quietest one-shot is dropped. Loudness target −16 LUFS integrated with peaks under −1 dBTP (check with the quality report below).

**Continuous layers** (`AudioDirector`, each an `AudioStreamPlayer`/`AudioStreamPlayer3D` with a looping stream; volumes follow targets with a 0.3 s smoothing):
- Wind (Ambience): two loops, light and strong, crossfaded by apparent wind 0–40 kn (light full at 5 kn, strong full at 30 kn); rigging whistle loop above 25 kn AWS, fading in to 35 kn. Pitch +0–10% with AWS.
- Water (Boat, 3D at the bow and the stern): bow wave loop by STW (silent under 0.5 kn, full at 7 kn); hull rush loop by STW; slap loop by `sea_scale` and heel; wake fizz above 5 kn; surf loop (Ambience, 3D) placed at the nearest point of any reef surf band within 600 m.
- Sails (Boat, 3D at each sail): luffing flutter by each sail's luff factor; flogging cracks (random one-shots every 0.2–0.6 s) when luffing in AWS over 15 kn.
- Engine (Boat, 3D at the stern): idle-to-full loop, pitch 0.8–1.4 by RPM, volume by throttle.
- Rain (Ambience): on-deck and on-sea loops by rain amount.
- Gulls (Ambience, 3D): calls from birds within 80 m of the camera, at most one every 4 s.
- Music (Music): a calm loop in Sunny/Partly cloudy/Cloudy/Rain and a tense layer added in Stormy and Hurricane (crossfade 8 s); a 20 s fade between tracks; silent during passage mode.

**One-shots** (`Cues.play`): boom bang (crash jibe), winch clicks (while a sheet is trimmed in, one click per 0.15 s), furler line run, engine start and stop, anchor splash, chain run (loop while paying out), windlass motor (loop while raising), thunder (delayed by `distance / 343` s after the flash, volume by distance), hull bump (soft and hard from `hull_contact`), grounding crunch (sand: soft scrape; coral/rock: hard crunch), UI click and back, coin (payment received), alarm tones: shallow (two-tone beep), anchor dragging (triple beep), grounding (low buzz), squall warning (soft bell). Each listens to its event; this ticket wires them all.

**Captions** (spec I27, on by default; Settings accessibility `captions`): alarms, horn (later), thunder and sail flogging show a caption "[Thunder]", "[Sails flogging]", "[Shallow alarm]" at the bottom centre above the engine pill, 16 px, 2.5 s, max 2 lines.

**Assets.** v1 sounds start as procedurally generated files from `tools/audio/synth.py` so every cue exists and can be tuned (filtered noise for wind, water and rain; a harmonic engine tone with firing pulses; impulse-based clicks, bangs and splashes; sine-pair alarm tones). Write each as 44.1 kHz mono OGG, loops seamless (crossfaded ends, verified by the test). Any recorded replacement must be CC0 or explicitly licensed and listed in `CREDITS.md` with its source and licence; no other sounds may be added. Music: two placeholder tracks generated as soft pads (calm in D major, tense in D minor, 90 s loops) until Yoeun picks licensed music; the music system must not care which files it plays.

## 6. Steps

1. Bus layout, limiter, `Cues` with the voice limit and the cue table.
2. `synth.py` and the generated files; `CREDITS.md`.
3. `AudioDirector` layers driven by simulation values; ducking and passage/chart rules.
4. One-shots wired to events; captions.
5. Tests; quality report section.

## 7. Tests

`tests/test_audio.gd` (spec I29: a scripted test checks that each cue fires on its event):
- Each event (crash jibe, engine start/stop, anchor drop, `hull_contact` hard and soft, `grounded` sand and coral, shallow alarm, drag alarm, lightning, payment, squall warning) → `Cues.played` with the right name.
- Layer targets: AWS 5 kn → wind light near full, strong near 0; 30 kn → the reverse; STW 0 → bow wave silent; 7 kn → full; engine off → engine layer −80 dB.
- An alarm lowers the Music bus by 12 dB and Ambience by 6 dB, restored after it ends; passage mode mutes Boat and Music.
- Muting a bus mutes only that bus (spec acceptance).
- Every looping file's first and last 10 ms differ by less than 0.02 in amplitude; no file peaks above −1 dBFS.

## 8. Quality gates

Add to `tools/quality.sh` an audio check for the `triangle_18` scenario: record the Master bus output for 60 s (headless, `AudioServer` capture via an `AudioEffectRecord` on Master) and report integrated loudness (−16 LUFS ± 3) and true peak (< −1 dBTP) using `pyloudnorm` (add to requirements). No vision rubric.

## 9. Out of scope

- Horn and fog signals: 62. Cabin reverb: not in v1. Licensed music selection: Yoeun, later.

## 10. Done when

- [x] Tests and the audio check pass.
- [x] In the game: wind and water rise with speed, sails flutter when eased too far, the engine, anchor and alarms sound right, and nothing clips in a stormy squall.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#26 Audio".

## Build notes (2026-12-07)

- Every sound is generated by `tools/audio/synth.py` (no recordings; listed in `CREDITS.md`). Loops are periodic by construction (noise shaped in the frequency domain, whole-cycle tones, wrapped events) and rotated to the quietest seam; `audio/levels.json` holds each decoded file's md5, peak and seam numbers, which `test_audio.gd` checks against the files (GDScript cannot decode Ogg samples). Loop files are imported with `loop=true` in their `.import`.
- Levels and tunables per sound are in `audio/cue_table.tres` (continuous layers are entries there too, at their full level); the mix rules and thresholds of section 5 are constants in `AudioDirector`.
- Ducking and passage muting use an `AudioEffectAmplify` ("MixGain") as effect 0 on Music, Ambience and Boat, so the bus faders stay free for ticket 52's volume settings.
- Events added: `Events.hull_contact` (65 emits it), `Events.payment` (24 emits it), `Squalls.warned`, `Grounding.contact_kind` (bottom of the last first contact). Not built yet, hooks ready: passage (55 calls `World.audio.set_passage`), reef surf bands (66 sets `World.audio.surf_source`), payment (24), hull contact (65).
- Audio check: `ScenarioRunner --mode=audio` (headless, Dummy driver, which mixes in real time) fast-forwards `triangle_18` to 240 s, then records the Master bus for 60 s; `tools/quality/audio_check.py` measures it (pyloudnorm, 4x oversampled true peak). First result: -17.2 LUFS, true peak -6.0 dBTP. A manual 90 s run through the squall in `squall_pass` (`--audio-s=90 --audio-start=150`): -16.1 LUFS, -5.8 dBTP, no clipped samples. The new audio metrics have no baseline yet (no `--accept` run; they show without a baseline delta).
- "Sounds right" is checked by numbers only (targets, levels, loudness); nobody has listened to the generated placeholders yet.
