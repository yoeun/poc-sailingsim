# 62 Fog and sound signals (Learn)

Milestone: M12 Learn mode · Status: see README

## 1. Goal

Thick fog for lesson C12: visibility drops to about 200 m, other boats are heard before they're seen, and the player has to slow down and sound the right fog signal every two minutes (COLREGs Rule 35). This ticket also grades the short-blast manoeuvring signals of Rule 34 when a lesson asks for them. Fog is Learn only in v1; Cruise never has it.

## 2. Depends on

- 13 (`Weather`: owns the environment and its fog density; `locked`), 36 (AI boats, `spawn_encounter`, their audio and lights), 59 (the horn on the command wheel and `Events.sound_signal`; add 59 to this ticket's README dependencies), 57 (`LessonData.fog`, `SkillChecker`, `LessonRunner` `sound` events).
- Also used: 06 (`Motor` state and throttle), 04 (STW), 26 (audio buses, `synth.py`), 11 (weather pill).

## 3. Files

- `world/fog_overlay.gd` (class `FogOverlay`, Node, child of every Learn World; off until the lesson starts with `fog` or a checker turns it on, so C12 can go from day and night into fog)
- `world/weather.gd` (accept an overlay fog density that overrides the kind's)
- `world/traffic/ai_fog_signals.gd` (class `AiFogSignals`: AI boats sound Rule 35 signals in fog; next to the rest of the AI traffic, there is no `world/ai/`)
- `learn/checkers/fog_signal_checker.gd` (class `FogSignalChecker` extends `SkillChecker`)
- `learn/checkers/manoeuvre_signal_checker.gd` (class `ManoeuvreSignalChecker` extends `SkillChecker`)
- `learn/colregs_signals.gd` (class `ColregsSignals`: which signal a vessel must give)
- `ui/hud/weather_pill.gd` (fog text)
- `data/text/en.csv`
- `tests/test_fog.gd`

## 4. Interfaces

```gdscript
class_name FogOverlay extends Node
const DENSITY := 0.015                 # exponential depth fog, about 200 m visibility
const FADE_S := 5.0
var active: bool = false
func set_active(on: bool) -> void      # fades over FADE_S
func visibility_m() -> float           # 3.912 / density (2% contrast): 261 m at full fog
```

```gdscript
class_name ColregsSignals extends RefCounted
static func fog_signal_for(motor: Motor, physics: BoatPhysics) -> StringName
# &"prolonged" when power-driven and making way (engine RUNNING and throttle not neutral, or engine RUNNING and STW > 0.5 kn);
# &"two_prolonged" when power-driven, engine RUNNING, throttle neutral and STW ≤ 0.5 kn (underway, not making way: Rule 35(b));
# &"one_prolonged_two_short" when under sail (engine not RUNNING)
static func manoeuvre_signal_for(turn_deg: float, astern: bool) -> StringName   # &"short" (starboard), &"two_short" (port), &"three_short" (astern)
```

```gdscript
class_name FogSignalChecker extends SkillChecker
const INTERVAL_S := 120.0
const ON_TIME_S := 15.0            # on time between 105 and 135 s after the last
const LATE_FAIL_S := 30.0          # not given by 150 s → fail
const SPEED_LIMIT_KN := 4.0
const SPEED_FAIL_S := 30.0         # over 4 kn for 30 s continuously → fail
var signals_given: int = 0
var signals_on_time: int = 0
```

```gdscript
class_name ManoeuvreSignalChecker extends SkillChecker
const IN_SIGHT_M := 1852.0         # another vessel within 1 nm, and no fog
const TURN_DEG := 20.0             # a course change of 20° or more within 30 s counts as an alteration
const WINDOW_S := 10.0             # the signal within 10 s before or after the alteration starts
```

The horn page of ticket 59 offers `prolonged`, `one_prolonged_two_short`, `short`, `two_short`, `three_short`, `five_short`. Add `two_prolonged` ("Two prolonged": power-driven, stopped in the water) to `CrewCommands.HORN_IDS` (after `prolonged`) as part of this ticket.

## 5. Behaviour

### Fog

- On when a Learn lesson has `fog = true` at start, or when a checker calls `FogOverlay.set_active(true)` mid-lesson (C12 runs day, night, then fog). Never in Cruise (spec M6).
- Look: `Weather` uses the overlay density instead of its kind's while the overlay is active (blended over 5 s): exponential depth fog density 0.015, fog colour #b9c2c6 by day (#2a2f33 at night), `fog_sky_affect` 1.0 (the sky disappears into it), sun energy × 0.4, ambient light × 0.8. No volumetric fog (it stays off on the Deck). Rain off. Wind fixed by the lesson (C12 fog: 6 kn).
- Lights: navigation lights (ticket 30) and the lighthouse stay drawn at their normal size inside 400 m and fade out between 400 m and 600 m.
- Weather pill: "Fog · visibility 200 m".
- AI boats in fog (`ai_fog_signals.gd`): every AI boat within 2 nm of the player sounds its own Rule 35 signal every 120 s (first at a random 0–120 s offset from the seeded RNG): motorboats and the freighter `prolonged`, sloops `one_prolonged_two_short`. The horn is positional 3D audio (ticket 26's SFX bus), the freighter's at 90 Hz, others at 180 Hz, attenuated with distance (inverse distance, unit size 50 m, max distance 3,700 m). Their speed is capped at 5 kn in fog (Rule 19 safe speed).

### Fog signal checker (Rule 35; spec 34.1 C12 fog part)

- Starts timing when the fog reaches full density (or at the exercise start if the lesson starts in fog). The first signal is due within 30 s; after that, every 120 s from the last correct signal.
- A `sound` event with the kind `ColregsSignals.fog_signal_for(...)` says at that moment:
  - 105–135 s after the last (or within the first 30 s for the first): on time; `signals_on_time += 1`.
  - 135–150 s after: accepted, hint "Fog signal a little late: every 2 minutes".
  - Earlier than 105 s: ignored for the timing, hint "Too soon: one signal every 2 minutes".
- Wrong pattern (for example `prolonged` while under sail) → fail "Wrong fog signal: under sail it's one prolonged and two short" (or the matching text for power).
- No correct signal by 150 s after the last (late by over 30 s) → fail "Fog signal late".
- STW over 4 kn for 30 s continuously while in fog → fail "Too fast for the fog: keep under 4 kn". The lesson card shows a step "Keep under 4 kn" that stays ticked while within the limit, and "Fog signal: due in 1:20" counting down.
- Logbook mode: not used (no fog in Cruise).

### Manoeuvre signal checker (Rule 34; used by lessons that ask for it, ticket 64)

- Applies while the player is power-driven (engine RUNNING and in gear), not in fog, and another vessel is within 1 nm.
- An alteration (heading change ≥ 20° within 30 s) to starboard needs `short`, to port `two_short`; engaging astern while making way ahead needs `three_short`; each within 10 s before or after it starts. Missing → fail "Sound one short blast when you alter to starboard in sight of another vessel" (or the matching text). An extra signal with no alteration → hint "That signal says you're turning".
- `five_short` (doubt, Rule 34(d)) is always allowed; ticket 36's K5 stand-on rule uses it.

## 6. Steps

1. `FogOverlay` and the Weather override; lights fade; weather pill.
2. AI fog signals and speed cap; the `two_prolonged` horn option.
3. `ColregsSignals`; `FogSignalChecker`; `ManoeuvreSignalChecker`.
4. Tests and the quality still.

## 7. Tests

`tests/test_fog.gd` (Learn World, fog lesson stub with `fog = true`):
- Fog on: the environment's fog density reaches 0.015 within 5 s; a white mark at 150 m is visible (pixel contrast over 10% in a headless render), at 400 m it is not (under 3%).
- `fog_signal_for`: engine off → `one_prolonged_two_short`; engine running, throttle ahead → `prolonged`; engine running, neutral, stopped → `two_prolonged`.
- Checker: correct signals at 20 s, 140 s, 260 s → all on time; a gap to 151 s after the last → fail "Fog signal late"; a `prolonged` under sail → fail; STW 4.5 kn for 29 s → no fail, for 30 s → fail.
- AI: a motorboat 1 nm away sounds `prolonged` every 120 s ± 0.1 and holds 5 kn or less.
- Manoeuvre checker: a 30° turn to starboard under power with `short` given 4 s before → passes that check; without it → fail; under sail → not required.
- Cruise World: no fog overlay is created and `Weather` never uses a fog override.

## 8. Quality gates

Render still `learn_fog` (first person, fog on, a red nun at 120 m and an AI motorboat's lights at 250 m): rubric lines "Weather" (its new (62) clause: fog reads as thick and grey, near marks clear, far shapes gone, no banding) and "Sky" (the rubric has no "Weather and sky" line).

## 9. Out of scope

- Lesson C12's sequence and its night-lights quiz: 63/64. Radar, AIS, fog in Cruise, the lighthouse's own fog horn.

## 10. Done when

- [x] Every test above passes; the quality still passes.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#62 Fog and sound signals".

## Notes from the build (#62)

- Mark visibility test: a headless GUT run uses the dummy renderer and draws no pixels, so `tests/test_fog.gd` checks the contrast with Godot's own exponential fog formula at the Environment's density (exp(-0.015 × 150) = 10.5% at 150 m, 0.25% at 400 m); the `learn_fog` still checks the real render.
- Navigation light shader (`shaders/nav_light.gdshader`): Godot's fog added the fog colour over the whole additive glow quad (a grey square in daylight fog), so the lamp now writes its own fog: dimmed by the fog's transmittance (global shader uniform `light_fog_density`, set by Weather), or in Learn's fog drawn as normal inside 400 m and faded out by 600 m (global `light_fog_fade_m`, set by FogOverlay). Both globals are registered in `project.godot` `[shader_globals]`.
- In fog the ocean's far haze colour becomes the fog colour, the horizon haze band and the 3D clouds fade out, and AI boats and the player show their navigation lights (Rule 20(c)).
- AI boats that are sailing give one prolonged and two short; anything under power (a sloop motoring too) one prolonged. Boats in their berth or at their stop are silent (no anchor bells in v1). New sounds: `ship_horn_prolonged.ogg` (the freighter's 90 Hz horn) and the AI small-boat horns reuse ticket 59's 180 Hz `horn_prolonged` / `horn_short`; cues `fog_horn_prolonged`, `fog_horn_short`, `ship_horn_prolonged` (CueDef got `max_distance`, 3,700 m). Ticket 61's engine fire now has its own `fire_crackle.ogg` loop instead of the rain.
- `FogSignalChecker` passes after params `signals` (default 3) correct signals; the first is on time within 30 s of full fog and fails at 60 s. `ManoeuvreSignalChecker` passes after params `count` (default 1) signalled manoeuvres. Both take an `in_fog` / `in_sight` param override for lessons without a World fog or traffic.
- For ticket 64 (C12): spawn encounters in fog at 5 kn or less (Traffic caps them at 5 kn anyway, so a faster `speed_kn` is no longer a collision course). For ticket 63: the horn page now has seven signals (two_prolonged second).
- Steam Deck: the fog is the same exponential depth fog every weather already uses (no volumetric fog), so it costs nothing extra.

