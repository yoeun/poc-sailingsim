# 59 Crew command wheel and horn (Learn)

Milestone: M12 Learn mode · Status: see README

## 1. Goal

Real crews call their manoeuvres out loud: "Ready about", "Hard alee", "Let go". In Learn mode the player gives these calls from a radial command wheel on L3, and the lesson checkers require the right call before each manoeuvre. The wheel also holds the horn, with the sound signals of the collision rules. There are no crew characters: a call shows as a caption and a short sound.

## 2. Depends on

- 57 (`Events.crew_command`, `Events.sound_signal`, `LessonRunner` forwarding them to checkers as `command` and `sound` events).
- 10 (`InputRouter` contexts; COMMAND_WHEEL is already in the priority list), 07 (`Anchor.cmd_tap()` for "Let go"), 26 (audio bus and `tools/audio/synth.py`), 11 (HUD theme), 33 (first-person look uses the right stick; the wheel takes it while open).

## 3. Files

- `ui/hud/command_wheel.tscn/.gd` (class `CommandWheel`, Control)
- `ui/hud/command_caption.tscn/.gd` (the spoken-call caption)
- `learn/crew_commands.gd` (class `CrewCommands`, static table of commands)
- `autoload/input_router.gd` (COMMAND_WHEEL behaviour changes below; keyboard keys)
- `data/input_map.gd` (new actions `command_wheel`, `command_1` … `command_12`)
- `tools/audio/synth.py` (add `horn_prolonged.wav`, `horn_short.wav`, `call.wav`) and `audio/sfx/`
- `data/text/en.csv`
- `tests/test_command_wheel.gd`

## 4. Interfaces

```gdscript
class_name CrewCommands extends RefCounted
# slot order, clockwise from the top (slot 0 at 12 o'clock, 30° each)
const IDS: Array[StringName] = [&"ready_about", &"hard_alee", &"ready_to_jibe", &"jibe_ho", &"heading_up", &"bearing_away", &"prepare_to_anchor", &"let_go", &"man_overboard", &"rig_emergency_tiller", &"use_extinguisher", &"horn"]
const HORN_IDS: Array[StringName] = [&"prolonged", &"one_prolonged_two_short", &"short", &"two_short", &"three_short", &"five_short"]
static func label_key(id: StringName) -> String
static func caption_key(id: StringName) -> String
```

```gdscript
class_name CommandWheel extends Control
signal given(id: StringName)              # after Events.crew_command / Events.sound_signal were emitted
var open: bool = false
var page: StringName = &"main"            # &"main", &"horn", &"extinguisher"
var highlighted: int = -1
func give(id: StringName) -> void         # the same path as a wheel pick or a number key (tests use it)
```

## 5. Behaviour

### Availability

Learn mode only. In Cruise, L3 keeps its auto-sail meaning and nothing here exists.

### Opening and picking

- **Pad:** pressing L3 opens the wheel at once (request COMMAND_WHEEL); releasing L3 gives the highlighted command and closes it. The right stick highlights the wedge it points at when deflected past 0.5; under 0.5 nothing is highlighted and releasing L3 gives nothing. 
- **Keyboard and mouse:** hold Z to open, move the mouse to highlight (direction from the screen centre, 40 px dead radius), release Z to give. Direct keys with no wheel: 1–9 give slots 0–8, 0 gives slot 9, − gives slot 10 (Use extinguisher), = opens the horn page (slot 11). (The spec named Q for the wheel, but Q is already the jib ease key, so the wheel uses Z.)
- **While open** (spec I3): the left stick keeps steering, the triggers and bumpers keep trimming, time runs normally, the camera and first-person look hold still. Face buttons and the D-pad do nothing. Change ticket 10's COMMAND_WHEEL row accordingly: `boat_input_active()` stays true in COMMAND_WHEEL; the router suppresses face-button and D-pad commands and sends the right stick to the wheel instead of the camera.
- **Sub-pages:** releasing on Horn or Use extinguisher does not close the wheel; it shows that page in place (same position) and the player picks again with the stick and confirms with A, or with L3 pressed and released again; B goes back to the main page; on keyboard the page's options are 1–6 / 1–2 or a mouse click. Leaving the stick in the centre and pressing B twice closes it with nothing given.
  - Horn page (COLREGs Rules 34 and 35): "One prolonged" (4–6 s: power-driven, making way, in fog), "One prolonged, two short" (sailing in fog), "One short" (I am altering to starboard), "Two short" (I am altering to port), "Three short" (I am operating astern propulsion), "Five short" (I doubt your intentions). Each option shows its pattern as bars (▬ ● ●).
  - Extinguisher page: "Cabin: dry chemical, class B" and "Companionway: dry chemical, class A/B/C". Gives `extinguisher_b` or `extinguisher_abc` as the command id (ticket 60 uses it).

### Look

A ring 360 px across, centred on the screen, dark panel #10202ccc, 12 wedges with 1 px gaps; labels in 16 px on the wedges; the highlighted wedge in gold #e2b33c with dark text; the centre circle (120 px) shows the highlighted command's full name, or "Release to cancel" when none. Opens and closes with a 0.1 s scale and fade. The keyboard number shows small in each wedge when the last device is the keyboard.

### Giving a command

- `Events.crew_command(id)` for the main commands and extinguisher choices; `Events.sound_signal(kind)` for horn patterns. Ticket 57's runner forwards them to the checker with the current `Clock.sim_time`, so `had_command(id, 10)` works.
- **Caption:** bottom centre, 120 px above the bottom edge (above the engine pill), italic 20 px white with a dark shadow, in quotes: "“Ready about!”", "“Hard alee!”", "“Ready to jibe!”", "“Jibe ho!”", "“Heading up!”", "“Bearing away!”", "“Prepare to anchor!”", "“Let go!”", "“Man overboard!”", "“Rig the emergency tiller!”", "“Fire extinguisher!”". Shown for 2 s, the newest replaces the last. Sound: `call.wav` (a soft two-note chime, 0.3 s) at −12 dB.
- **Horn:** plays the pattern on the SFX bus: prolonged = 5 s tone, short = 1 s tone, 1 s gaps (`horn_prolonged.wav`, `horn_short.wav`: 180 Hz + 360 Hz sawtooth mix with a 0.05 s attack and 0.15 s release, generated by `synth.py`). Caption shows the pattern: "Horn: ▬ ● ●". `Events.sound_signal` is emitted once, when the pattern starts.
- **Commands with an effect** (all others are calls only):
  - `let_go`: if the anchor is UP, also `Anchor.cmd_tap()` (the same as D-pad left: drops if the drop rules allow; otherwise ticket 07's refusal message shows).
  - `rig_emergency_tiller`: if `BoatSystems` (ticket 60) exists, calls its `rig_emergency_tiller()`; otherwise caption only.
  - `extinguisher_b` / `extinguisher_abc`: if `BoatSystems` exists, calls `use_extinguisher(kind)`; otherwise caption only.
- A command can be given again at any time; there is no cooldown.

## 6. Steps

1. `CrewCommands` table and text keys; input actions (Z, number keys).
2. InputRouter COMMAND_WHEEL changes (steering and trimming stay live; stick to the wheel; face buttons and D-pad suppressed).
3. `CommandWheel` UI with sub-pages, mouse and keyboard.
4. Captions, sounds, horn patterns; effects for let go, tiller, extinguisher.
5. Tests.

## 7. Tests

`tests/test_command_wheel.gd` (Learn World):
- Simulated L3 press, right stick at 0° (up), release → `crew_command(&"ready_about")` once; stick at 30° → `hard_alee`; stick at 0.3 deflection → nothing given.
- While open: `steer()` still follows the left stick and the rudder moves; A and D-pad presses emit nothing; `Clock.sim_time` keeps advancing.
- Release on Horn → horn page; pick "One prolonged, two short" → `sound_signal(&"one_prolonged_two_short")` once, the audio player runs 5 + 1 + 1 + 1 + 1 = 9 s.
- Keyboard: key 2 → `hard_alee` with no wheel; − then 1 → `extinguisher_b`.
- `let_go` with the anchor UP, stopped in 6 m → anchor state DROPPING.
- With ticket 57's runner: a test checker that requires `had_command(&"ready_about")` at a tack passes when the command was given 5 s before and fails 12 s before.
- Cruise World: L3 still toggles auto-sail and no wheel opens.

## 8. Quality gates

Render still `learn_command_wheel` (first person, wheel open, "Hard alee" highlighted) and `learn_horn_page`: rubric "HUD" (labels readable at 1280 × 800, wheel centred, the boat's bow and the jib still visible around it).

## 9. Out of scope

- Which commands each lesson requires and when: 64. Fog and the Rule 35 timing check: 62. Extinguisher and tiller behaviour: 60/61. Voices and crew characters (none in v1).

## 10. Done when

- [x] Every test above passes; the quality stills pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#59 Crew command wheel".

## Build notes (ticket 59)

- Sounds follow synth.py's format: `audio/sfx/horn_prolonged.ogg`, `horn_short.ogg` and `crew_call.ogg` (Ogg Vorbis, not `.wav`; "call" renamed `crew_call`). The chime is the `crew_call` cue (UI bus, −12 dB). The mix has no SFX bus, so the horn (`learn/horn_player.gd`, class `HornPlayer`, a World child) plays on the Boat bus.
- Key glyphs added for Z, 0-9, minus and equal (`ui/glyphs/key_*.svg`, text converted to paths).
- Router: `InputRouter.wheel_enabled` (the CommandWheel sets it while in the tree) makes `command_wheel` (L3 / Z) and `command_1`..`command_12` route in the boat contexts; in Learn an L3 event no longer reaches `auto_mode` (P still does). `wheel_open` on press, `wheel_release` on release; in COMMAND_WHEEL A routes to `wheel_accept` and B to `wheel_back` (used only on the horn and extinguisher pages, and on the main page once it is no longer held), every other face button, D-pad, View and R3 is ignored. `wheel_stick()` gives the right stick to the wheel; `look_stick()`/`look_stick_raw()` return zero there. `boat_input_active()` is now true in COMMAND_WHEEL (ticket 10's row changed as this ticket says).
- Pausing (MENUS) while the wheel is open closes it with nothing given.
- For later tickets: lesson recordings (64) should give calls with the direct keys (the `command_N` router commands are recorded and replayed; the stick's highlight is not). Ticket 60: expose `World.boat_systems` with `rig_emergency_tiller()` and `use_extinguisher(kind: StringName)`; the wheel calls them when the property exists. Ticket 62: the horn emits `Events.sound_signal(kind)` once at the pattern's start; `CrewCommands.pattern_seconds(kind)` gives its length.
