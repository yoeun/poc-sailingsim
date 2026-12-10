# 102 Icebergs: calving ice in Glacier Inlet that can hole the boat

Milestone: M9 Other locations · Status: see README

## 1. Goal

Decided by Yoeun (2026-12-09): the Northern Sound gets icebergs that can damage the boat, "since it forces you to actively sail". On most legs auto-sail can take the boat. Ice is one place where it can't, and the player has to slow down, keep a lookout and steer.

The glacier at the head of Glacier Inlet calves ice over time. The ebb tide and the inlet's meltwater outflow carry it down the inlet and out of the mouth onto the Harlow–Ice Bay leg. The ice is thick near the glacier face and scattered past the mouth. How far out it reaches depends on the tide, the wind and how long ago the glacier last calved. There are two sizes that matter:

- **Bergy bits:** car to house size, easy to see, and they do real damage.
- **Growlers:** nearly awash, hard to see in waves, rain or at night, and they do less damage.

Brash (small chunks, visual only) fills the water near the face. It replaces the decorative ice 44 put there, so there is one ice system.

The ice field is charted as a zone. When the boat reaches its edge, auto-sail switches off with an alarm and hands the helm to the player. Passage mode stops before that. The tropics never have ice. Whether a region has ice is region data, not code.

## 2. Depends on

- **100 (Closer islands): Glacier Inlet moves to its new centre (about (2100, 2100)) with the mouth near (1040, 1040), about 1.5 km from Port Harlow. Everything here uses 100's layout. Read 100's Northern Sound plan and its notes first.**
- 44: `IslandShapes.FjordShape` in `world/island/shapes.gd` (`face_t()`, `along()`, `centre_x(t)`, `half_width(t)`, `length()`, `ICE_FIELD_M`, `MOUTH_CHANNEL_M`, the 30 m sill and 22 m moraine), `world/island/fjord_builder.gd` (`_add_ice`, `ICE_*`, `Island.add_floating`). Read 44's build notes: the inlet runs on `rotation_deg` 135° from its mouth, the Ice Bay village is `VILLAGE_FROM_HEAD_M` (650 m) from the head and the face is `FACE_FROM_HEAD_M` (250 m) from it. **So the Ice Bay dock lies about 400 m from the face, inside the thick ice** (see section 5, "Harbour pockets").
- 39: `Waves.current(p)` (tidal, `field(p) × Tide.norm_rate(game_time)`, −1 = peak ebb). In the Sound the flood sets toward 135° (into the inlet), so the ebb sets out. The Inlet Narrows jet runs at 2.06 m/s at peak. Inside the inlet the field is only 0.1 m/s, faded near the walls. `Seabed.depth` includes the tide.
- 65: `ContactWorld.moving` (objects with `pos`, `heading`, `vel`, `outline`, `mass`, optional `yaw_rate`, `add_contact_force(force, at)`), `HullContact` (`_boat`, episodes, `_report`, `HARD_MPS`, `DAMAGE_MPS`), and `Events.hull_contact`. Read 65's build notes on moving boats.
- 56: `physics.hull_damage` drives `HullState` (leaks above 20 %, "Taking on water fast" and the tow offer above 70 %). `Tow` and its time skip.
- 08 / 85 / 41 / 36: `Autopilot` (`enabled`, `toggle()`, `destination`, `via.point()`, `paused_by_sequence`, `phase`). `boat/autopilot.gd` is at 1199 of 1200 lines, so new behaviour goes in a separate file, the way `AutoClear` (85), `AutoHeavy` (41) and `AutoTraffic` (36, ticked by `Traffic`) do.
- 55: `Passage` (`check_step()`, `_stop_message`, `shoal_in_corridor()`, the corridor cache, start refusals). 99 (not built) may have moved these into `StopReasons` by then (see Notes).
- 20 / 21: `ChartView.overlays`, `ChartStyle`, the round depth chart (`ui/hud/depth_chart.gd`), `FullChart` (`current_arrows` is the pattern for an overlay).
- 40: `ForecastBoard` (`hurricane_line`, `alert_height`): the ice line goes the same way.
- 36: `Traffic`, `AiBoat.speed_cap`, `Traffic.speed_cap_mps` (62's fog cap). 92 (Northern Sound fleet) is not built: until it is, the only AI boats in the Sound are lesson and encounter boats.
- 62: `FogOverlay` (Learn only in v1; the quality still forces it on).
- 14: skip time (`World.start_skip`, `Clock.skip_game_seconds`). 25 / 53: `SaveGame.register`, exact continuation. 26: `AudioDirector` cues (`thunder`, `ground_crunch`, `marine_splash`). 29: `MarineFx` splashes. 43: the rule that no code names a region. 57: `LessonData`, `Game.mode`. 67: `DebugMenu.register` (F2) and `PerfPanel` (F3, read-only). 68: the quality loop. 02: `Waves.height`, `Waves.normal`. 03: `Wind.main.speed_from_at(p)`.
- All done except 100.

## 3. Files

- New `world/ice/ice_config.gd` (`class_name IceConfig`, Resource) and `data/ice_config.tres`. Every number in section 4's config lives there.
- New `world/ice/ice_piece.gd` (`class_name IcePiece`, RefCounted): one bergy bit, growler or brash chunk. Contact pieces are the objects 65's `ContactWorld.moving` takes.
- New `world/ice/ice_field.gd` (`class_name IceField`, Node3D, child of World): sources, calving, drift, melt, harbour pockets, the contact set, warm start, time jumps, save, debug.
- New `world/ice/ice_zone.gd` (`class_name IceZone`, RefCounted): the charted zone grid and its queries.
- New `world/ice/ice_visuals.gd` (`class_name IceVisuals`, Node3D) and `world/ice/ice_meshes.gd` (`class_name IceMeshes`, static mesh building, low-poly like `LowPoly`).
- New `boat/auto_ice.gd` (`class_name AutoIce`, RefCounted): auto-sail's warning and handover. `IceField` ticks it, so `boat/autopilot.gd` does not grow. If a hook in `autopilot.gd` turns out to be unavoidable, first move at least as many lines out of it.
- New `ui/chart/ice_layer.gd` (`class_name IceLayer`): the chart overlay for both charts. `ui/chart/chart_style.gd`: the ice colours.
- `world/island/fjord_builder.gd`: remove `_add_ice` and the `ICE_*` constants (IceField's brash replaces them). Keep `FjordShape.ICE_FIELD_M` only if IceConfig reads it as a default, otherwise remove it too.
- `world/region/island_data.gd`: `@export var calving: float = 0.0` (0 = no ice; 1.0 = IceConfig's base rate). `data/regions/northwest.tres`: the glacier island gets `calving = 1.0`. That is not a baked field, so no re-bake is needed. Check that the PNGs and EXRs are untouched.
- `world/world.gd`: a short `_add_ice_field()` and `var ice: bool = false`, set for the player's Cruise game as `_add_traffic` does. The ice step goes in `_inner_step` after `traffic.tick(dt)` and before `_boat.sim_step(dt)`. world.gd is at 1072 lines; keep the logic in the new files.
- `sim/hull_contact.gd`: the ice damage path in `_report` (section 5). `autoload/events.gd`: `signal ice_contact(kind: StringName, speed_mps: float, damage_pct: float)`. `audio/audio_director.gd`: plays the ice hit and calving cues.
- `world/passage.gd` (or `world/stop_reasons.gd` if 99 is built first): the `ice` stop reason and its start refusal.
- `world/traffic/traffic.gd` / `ai_boat.gd`: the speed cap in ice and pushing pieces aside.
- `ui/forecast/forecast_board.gd`: the ice line.
- `ui/hud/depth_chart.gd`, `ui/chart/full_chart.gd`: add `IceLayer` to `overlays`.
- `learn/lesson_data.gd`: `@export var ice: bool = false`.
- `autoload/game.gd`: `RNG_ICE` (1010), appended.
- `ui/debug/perf_panel.gd`: the F3 line. The F2 items are registered from `IceField` with `DebugMenu.register`.
- `data/text/en.csv`: the new strings (section 5).
- `tests/quality/rubric.md`: the new Ice section, and change 44's knob line from `FjordBuilder ICE_CHUNKS` to `IceConfig`.
- Tests: new `tests/test_ice_drift.gd`, `tests/test_ice_field.gd`, `tests/test_ice_contact.gd`, `tests/test_ice_autosail.gd` and `tests/test_ice_perf.gd` (wall clock: solo shard). Add each to a shard list in `tools/check.sh`, with rules in `tools/check_map.txt` (ice files → these tests, plus `test_passage`, `test_hull_contact`, `test_northwest`, `test_auto_clear_north`).
- Quality: new scenarios `icebergs` (render) and `ice_autosail` (behaviour), their scripts in `tests/quality/scripts/`, and new targets in `quality_targets.tres`.

## 4. Interfaces

```gdscript
class_name IceConfig extends Resource
# Calving (sim seconds; the tide is the only game-time input, see section 5)
@export var calving_gap_s := Vector2(900.0, 2700.0)   # uniform, divided by the source's `calving`
@export var calving_bergy := Vector2i(1, 3)           # bergy bits per calving
@export var calving_growlers := Vector2i(3, 8)
@export var calving_brash := Vector2i(30, 60)
@export var face_spawn_m := Vector2(10.0, 120.0)      # off the face, across 85% of the inlet width
# Sizes: waterline diameter, freeboard; draft = freeboard × draft_ratio; mass = 900 kg/m³ × ellipsoid
@export var bergy_diam_m := Vector2(5.0, 15.0)
@export var bergy_freeboard_m := Vector2(1.0, 5.0)
@export var growler_diam_m := Vector2(1.5, 5.0)
@export var growler_freeboard_m := Vector2(0.1, 0.8)
@export var brash_diam_m := Vector2(0.4, 1.5)
@export var draft_ratio: float = 4.0
# Drift
@export var outflow_mps: float = 0.12                 # meltwater outflow, seaward along the inlet axis
@export var outflow_fade_m: float = 400.0             # past the mouth it fades to 0 over this
@export var windage: Dictionary = {"bergy": 0.02, "growler": 0.01, "brash": 0.015}  # × the 10 m wind
@export var drag_tau_s: Dictionary = {"bergy": 25.0, "growler": 10.0, "brash": 4.0}
@export var added_mass: float = 0.5                   # effective mass = mass × (1 + added_mass)
@export var yaw_rate_deg_s := Vector2(-0.6, 0.6)
@export var harbour_clear_m: float = 150.0            # ice-free pocket round every dock (section 5)
@export var clear_push_mps: float = 0.3
# Melt: life in sim seconds; a bergy bit under growler size becomes a growler
@export var life_s: Dictionary = {"bergy": Vector2(18000, 36000), "growler": Vector2(5400, 14400), "brash": Vector2(1800, 5400)}
@export var melt_outside_factor: float = 1.5          # melts this much faster outside the inlet
@export var max_pieces: int = 300                     # bergy bits and growlers; the smallest growler goes first
@export var max_brash: int = 600
# Stepping
@export var near_m: float = 400.0                     # pieces this close to the player step every inner step
@export var coarse_dt_s: float = 1.0                  # the others, every this many sim seconds
@export var contact_m: float = 60.0                   # pieces this close join ContactWorld.moving
@export var warm_start_s: float = 43200.0             # a new field first runs this long (coarse)
@export var warm_dt_s: float = 60.0
@export var jump_min_s: float = 60.0                  # a game-time jump bigger than this is advanced (section 5)
# Damage (impact speed, the closing speed at first contact, as 65)
@export var damage_from_mps: Dictionary = {"bergy": 0.3, "growler": 0.4}
@export var damage_pct_per_mps: Dictionary = {"bergy": 25.0, "growler": 12.0}
# The charted zone
@export var grid_m: float = 50.0
@export var zone_pad_m: float = 150.0                 # every bergy bit and growler is at least this far inside the zone
@export var zone_close_m: float = 250.0               # gaps narrower than this are closed
@export var thick_count: int = 6                      # contact pieces within 200 m: "thick"
@export var zone_every_s: float = 2.0
# Auto-sail, passage and warp
@export var warn_m: float = 500.0                     # warning, passage stop, warp drop
@export var handover_m: float = 200.0                 # auto-sail hands over
@export var piece_ahead_m: float = 80.0               # ... or a contact piece this close, within ±30° of the heading
# Rendering
@export var lod_near_m: float = 250.0
@export var cull_m: Dictionary = {"bergy": 3000.0, "growler": 900.0, "brash": 600.0}
@export var bob_far_every: int = 8                    # beyond lod_near_m, a piece's bob updates every Nth frame
# AI traffic
@export var ai_ice_kn: float = 3.0
@export var ai_shove_m: float = 4.0
```

```gdscript
class_name IcePiece extends RefCounted
enum Kind { BERGY, GROWLER, BRASH }
var kind: Kind
var ice_kind: StringName                 # &"bergy", &"growler", &"brash" (HullContact checks for this property)
var pos: Vector2; var vel: Vector2; var heading: float; var yaw_rate: float
var diam_m: float; var freeboard_m: float; var draft_m: float; var mass: float
var outline: PackedVector2Array          # 8-point convex outline, x forward, y starboard (65's frame)
var age_s: float; var life_s: float; var variant: int; var grounded: bool
var damage_from_mps: float; var damage_pct_per_mps: float
func add_contact_force(force: Vector2, at: Vector2) -> void   # 65's moving-object hook
func to_array() -> PackedFloat32Array; static func from_array(a: PackedFloat32Array) -> IcePiece
```

```gdscript
class_name IceField extends Node3D
signal calved(source_id: StringName, bergy: int, growlers: int)
var config: IceConfig
var contact_on: bool                     # bergy bits, growlers, zone, stops; false = brash only (section 5)
var zone: IceZone
var pieces: Array[IcePiece]              # bergy bits and growlers
var brash: Array[IcePiece]
# Sources (set by World; tests inject their own):
var boat: BoatPhysics; var autopilot: Autopilot
static func sources(region: RegionData) -> Array[IslandData]   # FJORD islands with calving > 0
func step(dt: float) -> void             # once per _inner_step
func calve_now(source: int = 0) -> void  # debug and tests
func spawn_field() -> void               # debug and tests: clear, then a warm start
func clear() -> void
func advance(sim_s: float) -> void       # coarse: warm start and time jumps
func next_calving_s() -> float
func count(kind: IcePiece.Kind) -> int
func to_dict() -> Dictionary; func from_dict(d: Dictionary) -> void
```

```gdscript
class_name IceZone extends RefCounted
func contains(p: Vector2) -> bool
func thick(p: Vector2) -> bool
func first_on_line(p: Vector2, dir: Vector2, length_m: float, half_w_m: float = 0.0) -> float   # INF when clear
func area_km2() -> float
func beyond(shape_mouth_t: float) -> bool  # any zone cell seaward of a source's inlet mouth (forecast)
var version: int                          # bumps when the grid changes (the chart rebuilds its texture)
```

```gdscript
class_name AutoIce extends RefCounted
var warned: bool
func tick(ap: Autopilot, physics: BoatPhysics, field: IceField) -> void   # every 0.5 s sim
static func course_dir(ap: Autopilot, physics: BoatPhysics) -> Vector2    # toward via.point(destination), else the heading
```

## 5. Behaviour

**Where there is ice.** `IceField.sources(region)` lists the FJORD islands whose `calving` is above 0. A `calving` value on a non-FJORD island is ignored with a `push_warning`. With no source, World makes no IceField at all: the tropics, and any region without a calving glacier, are bit for bit as today. No code names a region or an island (43).

**Two modes.**
- `contact_on` is true in the player's Cruise game (`World.ice`, default false; the Cruise game sets it, as 36 does with `ai_traffic`), in a Learn lesson with `LessonData.ice` (none sets it today), and in worlds that ask for it (tests, the new quality scenarios).
- Otherwise the field runs brash only: the small visual chunks near the face, with no contact, no zone and no stops. The menu background, test Worlds and the existing quality scenarios (`northwest_tour`, its low and high variants, `leg_encounters_nw`) still show ice at the glacier as before, and their boat runs stay bit-identical.

**Time base.** All ice motion, calving and melt run in sim seconds, the same seconds as the boat, so a piece next to the boat drifts with the same current the boat feels. The only game-time input is the tide phase through `Waves.current`.
- This was chosen over a game-time model. At day rate 12 or 24, a game-time model would move the edge of the field several knots in real time.
- In real time, ice needs a few tidal cycles to come down the 3 km inlet. A new field is therefore warm-started into a steady state (below), and at any moment there is a stream from the face to the mouth. The tide moves its tip out on the ebb and back on the flood.

**Calving.** Each source calves after a gap drawn from `calving_gap_s / calving`. The RNG is `Game.rng_seed(Game.RNG_ICE)` plus the source index. A calving puts `calving_bergy` bergy bits, `calving_growlers` growlers and `calving_brash` brash chunks at random points `face_spawn_m` off the face, across 85 % of the inlet width (the face is `FjordShape.face_t()`), in water deeper than each piece's draft. Sizes, freeboards, mesh variants and starting yaw rates are drawn from the config.

If the player is within 3 km of the face, there is a `MarineFx` splash (bigger pool size, at the face) and the `thunder` cue at low volume, pitched down if `AudioDirector` can pitch a cue (otherwise plain). Contact pieces over `max_pieces` remove the smallest growler first; brash over `max_brash` removes the oldest.

**Drift** (every piece, every step it takes):
- The drift velocity is `Waves.current(p)` + outflow + windage × the 10 m wind at `p` (`Wind.main.speed_from_at`, converted to a velocity toward).
- Outflow is `outflow_mps` along the source inlet's axis, pointing seaward. It applies from the face to the mouth and fades to 0 over `outflow_fade_m` past the mouth. Use `FjordShape.along()` and the axis from the island's `rotation_deg`.
- The velocity relaxes toward the drift velocity with `drag_tau_s` and takes contact forces through `add_contact_force` with the effective mass (mass × (1 + `added_mass`)). A force applied off the centre adds yaw (I = m d² / 8).
- The yaw rate relaxes back to the piece's own drawn rate.
- **Grounding:** a step that would put a piece where `Seabed.depth` is under its draft, or on land, stops it there (`grounded`, zero velocity) until the tide gives it water again. Ice therefore grounds on the moraine and the bay shoals and lifts off on the flood, and never sits on land.

So on the ebb the current and the outflow add up, and the Inlet Narrows jet shoots ice out past the mouth. On the flood they partly cancel. The prevailing NW wind (315°) blows up the inlet and holds ice back, so the most ice reaches the Sound on an ebb with a light or easterly wind. That is intended; the forecast line hints at it.

**Melt.** Age grows by dt, and 1.5 times as fast (`melt_outside_factor`) seaward of the mouth. The size scales with `(1 − age/life)^(1/3)`. A bergy bit whose diameter falls under `growler_diam_m.y` and whose freeboard falls under `growler_freeboard_m.y` becomes a growler, keeping its age fraction, with the growler's damage numbers. A piece at the end of its life is removed. Visible pieces sink 0.5 m and fade over their last 30 s.

**Harbour pockets.** Within `harbour_clear_m` of every `DockData.position` in the region, pieces are pushed radially outward at `clear_push_mps`. Ice Bay's crew keeps its dock clear; this is a planning default, Yoeun chose hand-steering instead. The dock zone and the automatic docking (23) therefore work at Ice Bay in any ice.

Anchorages get no pocket: anchoring in ice is the player's choice. A boat at anchor is bumped by drifting ice at drift speed, which is under 65's hard threshold, so it gets soft bumps and no damage.

**Stepping cost.**
- Pieces within `near_m` of the player step every inner step.
- The others step every `coarse_dt_s` of sim time. The steps are counted in inner steps, so this never depends on the warp or passage factor, and ×4 stays bit-identical to ×1 (99).
- Brash always steps coarse.
- Each inner step, the contact pieces within `contact_m` of the player go into `ContactWorld.moving` and the rest leave it. A 32 m spatial hash, rebuilt on each coarse step, finds them.
- `HullContact` therefore sees at most a handful of ice objects per sub-step. Never put all the pieces in `moving`.

**Warm start and time jumps.**
- A field that starts with no saved state (a new game, a save from before this ticket, F2 "dense field") first runs `advance(warm_start_s)` at `warm_dt_s`, with the tide phase taken from the matching earlier game time (`game_time − (warm_start_s − s) × Clock.day_rate`). This runs behind the loading screen; budget below.
- Each inner step, the field compares `Clock.game_time` with the time it expected. A jump bigger than `jump_min_s` (skip time, a tow, a quality script setting `game_time_h`) is advanced by `jump / day_rate` sim seconds, capped at `warm_start_s`, at `warm_dt_s`.
- During `advance`, nothing touches the boat or makes sounds.

**Save and load.** `SaveGame.register(&"ice", field, true)`. `to_dict()` stores each piece as a float array (the brash too, without its visuals), each source's next calving time and the RNG state. Loading restores it exactly, so 25's exact-continuation case holds with ice near the boat. A save without the key warm-starts. The ice adds about 15 kB at 300 pieces.

**The zone** (`IceZone`):
- Every `zone_every_s` the field rebuilds a `grid_m` grid over the bounding box of all contact pieces.
- A cell is in the zone when it lies within `zone_pad_m` of a bergy bit or growler. The grid is then closed: dilate by `zone_close_m / 2`, then erode by the same, so scattered pieces make one field instead of specks.
- A cell is `thick` with at least `thick_count` contact pieces within 200 m.
- Every contact piece is at least `zone_pad_m` inside the zone. Pieces that drift faster than the 2 s rebuild only move a metre, so the zone stays a safe line to stop at.
- Brash is not part of the zone. With `contact_on` false the zone stays empty.

**Damage** (`HullContact`, 65's moving-object path):
- An episode whose object has an `ice_kind` property is an ice episode. It emits `Events.ice_contact(kind, speed, dmg)` and not `Events.boat_contact`, and 36's Learn boat-contact fail rule does not see it.
- Under `HARD_MPS` it is a soft touch, as 65 has it: `hull_contact(speed, false, 0)` and a soft sound.
- Above that: `dmg = max(speed − damage_from_mps, 0) × damage_pct_per_mps` of the piece, added to `hull_damage` (clamped at 100). The messages are "Ice!" (`MSG_ICE_BUMP`, warning) and "Struck ice! Hull damage %d%%" (`MSG_ICE_DAMAGE`, alarm, the total as 65 does), with the `ground_crunch` cue instead of `hull_bump_hard`.
- With the defaults, a bergy bit hit head-on gives 5 % at 1 kn and 31 % at 3 kn (leaking, 56). At 6 kn it gives 70 % ("Taking on water fast" and the tow offer). A growler gives 7 % at 2 kn and 32 % at 6 kn. Slowing down in ice is what saves the boat. A glancing blow counts only its closing speed.
- 65's numbers for docks, pilings and boats are unchanged.

**Auto-sail** (`AutoIce`, ticked by `IceField` every 0.5 sim s while `contact_on`; auto-sail itself avoids shoals and never stops for them, so this is new behaviour, shaped like passage mode's shoal stop):
- The course line runs toward `via.point(destination)` with a destination, else along the heading. Measure `zone.first_on_line(pos, dir, warn_m, 50 m)`: centre and ±50 m lines, every 25 m.
- **Warning:** the first time the zone is within `warn_m` on the course, the message "Ice ahead in %d m. Slow down and take the helm" (`ICE_AHEAD`, warning). It re-arms once the zone is more than 2 × `warn_m` away.
- **Handover:** if the zone is within `handover_m` on the course, the boat is inside the zone, or a contact piece is within `piece_ahead_m` and ±30° of the heading, auto-sail switches off through `toggle()`. Then comes the message "Ice: auto-sail off. You have the helm" (`ICE_HANDOVER`, alarm, which plays the alarm sound). Sails, engine and destination stay as they are, so the chart and the objective pill still show the way.
- **No auto-sail in ice:** switching auto-sail on while one of these holds turns it off again on the next tick, with "In ice: steer by hand" (`ICE_NO_AUTO`, warning). This also applies leaving Ice Bay: after a cast off inside the field, 85's motoring clear does not run, and the player steers out. Automatic docking (23) is a sequence, not auto-sail, and still works inside the harbour pocket.
- Nothing slows the boat for the player. An absent skipper sails into the ice, which is the point.

**Passage mode** (55). A new stop reason `&"ice"`, checked after `shoal`: the zone within `warn_m` along the course to the destination (the same corridor cache as the shoal check), or the boat inside the zone. The message is "Ice ahead" (`PASSAGE_ICE`, warning). A start inside the zone is refused with "Can't start a passage in ice" (`PASSAGE_ICE_START`). Passage stops at 500 m and auto-sail hands over at 200 m, so at ×1 the player first sees the warning and then gets the helm.

**Charts** (`IceLayer`, one overlay Callable added to the round depth chart and the full chart):
- The layer draws an `ImageTexture` of the zone grid, one pixel per cell, rebuilt when `zone.version` changes and drawn with the view's transform.
- Colours: scattered cells in pale ice blue (`ChartStyle.ICE_FILL`, α 0.35) and thick cells denser (`ICE_THICK`, α 0.6). Edge cells use the line colour (`ICE_EDGE`), so the limit reads as a line, as on a real chart.
- On the full chart, "Ice" (`CHART_ICE`) is written at the zone's largest thick cluster, and in the info panel when the cursor is over the zone: "Ice: thick" or "Ice: scattered" (`CHART_ICE_THICK`, `CHART_ICE_SCATTERED`).
- Single pieces are never drawn. Night style follows the chart's.

**Forecast** (40). On a region with a source and `contact_on`, the board gets an alert line under any hurricane line, the same way:
- "Ice in Glacier Inlet: thick near the glacier." (`FORECAST_ICE`), with the source island's `display_name`;
- or, when the zone reaches past a source's mouth now (`zone.beyond`), "Ice in Glacier Inlet: drifting out past the mouth on the ebb. Keep a lookout." (`FORECAST_ICE_OUT`).
- The line never predicts beyond that (40's rule: the board never peeks).

**AI traffic** (36), kept simple:
- An `AiBoat` whose position, or a point 100 m ahead of it, is in the zone gets `speed_cap = min(its cap, ai_ice_kn)`. Fog's cap still applies when lower.
- Contact pieces within the AI hull radius + `ai_shove_m` are pushed aside kinematically: moved out radially and given half the AI boat's sideways speed.
- There is no contact physics or damage between AI boats and ice, and AI routes do not change.
- 92's ferry and fishing boats get this once they exist (see Notes).

**Learn.** Off: no contact ice in Learn unless the lesson sets `LessonData.ice` (none does). Brash still shows at the glacier.

**Visuals** (`IceVisuals`, `IceMeshes`; low-poly like 44 and the PoC's glacier ice, original shapes):
- **Bergy bits:** six variants, blocky with flat tops, steep faces and a melt notch at the waterline. White with blue seams, and blue-green below the water (the water's clarity, 6 m, shows it).
- **Growlers:** four variants, rounded and glassy, darker green-white. Most of the mesh is under the waterline, so wave crests wash over them in chop.
- **Brash:** four small flat chunks.
- **Bob:** pieces bob on the waves, visual only: y from `Waves.height(p)` minus the freeboard offset, and tilt from `Waves.normal(p)` scaled by `1 / (1 + diam/5)`. Pieces within `lod_near_m` update every frame, the others round-robin every `bob_far_every` frames. Nothing floats above the water or sinks through it.
- **LOD and culling, per instance by hand** (Godot's `visibility_range` works per node, not per instance):
  - Every frame, the visible list is rebuilt by distance from the camera: near meshes within `lod_near_m` (bergy bits up to 200 triangles, growlers up to 80) and far meshes beyond it (24 and 12 triangles), culled past `cull_m` of their kind.
  - Write each MultiMesh with one bulk `multimesh.buffer` assignment and `visible_instance_count`. Set a custom AABB over the field so frustum culling works.
  - That makes at most 5 MultiMeshInstances (bergy near and far, growler near and far, brash). Shadows only from near bergy bits.
- No lights. At night the ice is lit only by the moon and the boat's lights, so growlers nearly vanish.

**Budget** (desktop, M1-class; 32 measures the Deck):
- Ice sim: ≤ 0.15 ms mean per inner step at ×1 with 300 contact pieces, 600 brash and the boat in the field, and ≤ 1.5 ms per frame at ×16.
- Visuals: ≤ 0.5 ms per frame.
- Warm start: ≤ 400 ms.
- Steam Deck knobs for 32: `cull_m`, `max_brash`, `lod_near_m`, `bob_far_every`. 32 decides on the Deck preset; this ticket only names them.

**Debug.**
- F2 items: "Ice: calve now", "Ice: dense field" (`spawn_field()`, which turns `contact_on` on in this World), "Ice: clear", "Ice: tide to peak ebb" (`Clock.skip_game_seconds` to the next `Tide.norm_rate` minimum, so the field advances by its jump rule).
- F3 line: `ice 212 (41 bergy, 171 growler, 480 brash) · zone 1.9 km² · calve in 14 min · contact 3`, or `ice brash only`. No line without a source.

**Strings** (`data/text/en.csv`): `ICE_AHEAD`, `ICE_HANDOVER`, `ICE_NO_AUTO`, `MSG_ICE_BUMP`, `MSG_ICE_DAMAGE`, `PASSAGE_ICE`, `PASSAGE_ICE_START`, `CHART_ICE`, `CHART_ICE_THICK`, `CHART_ICE_SCATTERED`, `FORECAST_ICE`, `FORECAST_ICE_OUT`.

## 6. Steps

1. `IceConfig`, `IcePiece`, and `IceField` with sources, calving, drift, grounding, melt and harbour pockets, using stub currents and wind. Write the GUT drift and calving tests first.
2. Coarse and near stepping, warm start, time jumps, save and load.
3. `IceZone` and `IceLayer` on both charts.
4. Contact: the contact set in `ContactWorld.moving`, the ice path in `HullContact._report`, `Events.ice_contact`, and the cues.
5. `AutoIce` and the passage `ice` reason (or `StopReasons`, if 99 is built).
6. `IceMeshes` and `IceVisuals` (LOD, culling, bob). Remove `FjordBuilder._add_ice`. Set `calving = 1.0` on the glacier.
7. World wiring (`_add_ice_field`, `World.ice` in Cruise, `LessonData.ice`), the forecast line, AI traffic, F2 and F3.
8. Tests, performance, then the quality scenarios.

## 7. Tests

`tests/test_ice_drift.gd` (an `IceField` with stub sources, a stub current and wind, flat water unless stated):
- **Current:** with a uniform 0.3 m/s current and no wind, a bergy bit and a growler reach 0.3 m/s ± 2 % after 5 × `drag_tau_s` and travel the expected distance ± 2 %.
- **Windage:** 15 kn of wind and no current gives a growler half a bergy bit's wind drift (`windage`), downwind.
- **Outflow:** on 100's real Northern Sound, with slack water and no wind, a piece mid-inlet moves seaward along the axis at `outflow_mps` ± 5 %. Past the mouth, it fades to 0 within `outflow_fade_m`.
- **Ebb vs flood:** from the warm-started steady state (fixed seed, no wind), count the contact pieces seaward of the inlet mouth at peak ebb and at the next peak flood. Ebb has more, and the zone's farthest cell from the face is at least 200 m farther out at ebb.
- **Grounding:** a bergy bit drawing 12 m drifted onto 8 m water stops and lifts off when the tide gives 12.5 m. No piece is ever on land (`Seabed.is_land`) over 6 sim hours.
- **Harbour pockets:** over 6 sim hours, no contact piece is within `harbour_clear_m` − 5 m of Ice Bay's or Harlow's dock positions.
- **Rotation and push:** a piece's yaw rate stays at its drawn rate without contact. A boat pushing a 5 t growler at 0.5 m/s moves it (65's moving path), and a 500 t bergy bit hardly moves (under 0.02 m/s).

`tests/test_ice_field.gd`:
- **Calving cadence:** with one source at `calving` 1.0, over 72 sim hours every gap is within `calving_gap_s` and the mean is within 10 % of its middle. Each calving gives counts within the config ranges. At `calving` 2.0 the mean gap halves. The same seed gives the same history.
- **Melt:** a bergy bit becomes a growler before its life ends and is gone at `life_s`. A piece outside the inlet melts 1.5 times as fast. Counts never exceed `max_pieces` and `max_brash`.
- **Region gating:** in the Calder Islands no `IceField` exists. The forecast board has no ice line and the chart overlay list has no `IceLayer`. In the Northern Sound with the glacier's `calving` set to 0, the same holds. A `calving` on a ROCKY_FIR island warns and makes no source. No `.gd` file outside tests contains `"northwest"` or `"glacier"` as a literal (grep in the test).
- **Modes:** with `World.ice` false (a plain test World in the Northern Sound) there is only brash, the zone is empty, `ContactWorld.moving` gets no ice, and `test_auto_clear_north` and `test_northwest` pass unchanged. The Cruise game world has `contact_on`. Learn has it only with `LessonData.ice`.
- **Zone:** every contact piece is at least `zone_pad_m` − `grid_m` inside the zone. Two pieces 200 m apart make one connected zone. A lone growler 3 km from any other piece makes its own small zone, and it is charted. `first_on_line` matches a brute-force sampling on 50 random lines.
- **Warm start and jumps:** a warm start fills the inlet face to mouth and takes ≤ 400 ms (logged; asserted in the perf file). Skip time of 8 game hours at day rate 12 advances the field by 2,400 sim s (the pieces' total age grows by that ± `warm_dt_s`).
- **Save:** pieces, next calving times and RNG round-trip exactly. A save without `ice` warm-starts. Exact continuation (25's case): 600 frames after a load with a growler 20 m off the bow end the same as without the save.
- **Bit-identity kept:** a Calder Islands World runs bit-identical to main. If 99 is built, ×4 vs ×1 with contact ice and the boat in the field ends equal (99's case, plus every piece's position).
- **Forecast:** with ice only inside the inlet, the line is `FORECAST_ICE`; with zone cells past the mouth, `FORECAST_ICE_OUT`.

`tests/test_ice_contact.gd`:
- **Damage vs speed:** the bow hits a fixed (grounded) bergy bit head-on at 1, 2, 4 and 6 kn, and the damage is `(speed − 0.3) × 25` ± 0.5 points of the measured impact speed. A growler gives `(speed − 0.4) × 12`. Under `HARD_MPS`, nothing. `Events.ice_contact` fires and `Events.boat_contact` does not. The messages are `MSG_ICE_BUMP` and `MSG_ICE_DAMAGE`.
- **Slowing pays:** the same bergy bit at 6 kn gives at least 4 times the damage it gives at 2 kn. After the 6 kn hit, `HullState` leaks and offers the tow (over 70 %).
- 65's piling and dock cases are unchanged (`test_hull_contact` passes untouched).
- **Contact set:** with 300 pieces and the boat in the field, `ContactWorld.moving` never holds more than the pieces within `contact_m` (plus any AI boats).

`tests/test_ice_autosail.gd` (Northern Sound on 100's layout, `spawn_field()` with a fixed seed so that the zone covers the inlet mouth, 12 kn from 315°):
- **Auto-sail stop:** auto-sail from Port Harlow's entrance toward Ice Bay gives `ICE_AHEAD` once. Then it switches off with `ICE_HANDOVER` when the zone is 200 m ± 30 m ahead on the course. There is no ice contact while auto-sail was on, and the destination is still set.
- **Re-enable refused:** switching auto-sail on inside the zone, or 150 m short of it with the course into it, turns it off again within 0.5 s with `ICE_NO_AUTO`. Switching it on with the course leading away from a zone 150 m astern keeps it on.
- **Passage:** a passage at ×16 from the same start stops with reason `ice` at 500 m ± 30 m (the exact inner step), before auto-sail's handover. A start inside the zone is refused with `PASSAGE_ICE_START`. All of `test_passage.gd` passes untouched (tropics).
- **Piece ahead:** a lone bergy bit 70 m ahead on the heading, outside a zone placed elsewhere (a stub zone), hands the helm over.
- **AI:** an AI sloop spawned (`Traffic.spawn_encounter`) on a run through the zone slows to `ai_ice_kn` ± 0.3 in it, has no contacts, and no piece overlaps its hull by more than 0.5 m.
- **Learn:** `Game.mode = &"learn"` with no `LessonData.ice`: there are no contact pieces and auto-sail is not stopped.

`tests/test_ice_perf.gd` (solo shard, wall clock): 300 contact pieces, 600 brash and the boat in the field. The mean step is ≤ 0.15 ms over 6,000 inner steps, and 16 steps (×16) are ≤ 1.5 ms. The warm start is ≤ 400 ms. Print the numbers.

## 8. Quality gates

- **`icebergs`** (new render scenario): Northern Sound on 100's layout, summer, `World.ice` on, `spawn_field()` with a fixed seed, Sunny, 12 kn from 315°. The stills:
  - `ice_bergy_day`: chase camera, the boat 300 m off the glacier face among bergy bits 30–150 m away, with brash in the water.
  - `ice_growlers_chop`: wind 18 kn, so the sea is up. A low chase camera with growlers 20–60 m ahead, nearly awash, a crest washing over one.
  - `ice_chart`: the full chart centred on the inlet. Thick and scattered zone, the edge line, the "Ice" label, and the course line from Harlow to Ice Bay running into the edge.
  - `ice_hud`: chase with the HUD, the round depth chart showing the zone edge ahead and the `ICE_AHEAD` message in the event bar.
  - `ice_night`: 23:00 with the moon up. Bergy bits as faint pale shapes, growlers almost lost (`--checks` as 44's night still).
  - `ice_fog`: `FogOverlay` forced on (quality only; Cruise has no fog in v1). Bergy bits coming out of the fog at about 150 m.
  - A 10 s clip of a forced calving at the face (splash, new pieces, bobbing).
  - Rubric: Ice, Water, Chart, Overall.
- **`ice_autosail`** (new, behaviour only, headless): the `test_ice_autosail` route as a 15-sim-minute run, then a ×16 passage from the same start. New targets in `quality_targets.tres`:
  - `ice_handover` = 1;
  - `ice_handover_dist_m` within 170–230;
  - `ice_contacts_auto` = 0 (contacts while auto-sail is on);
  - `ice_passage_stop` = 1 (reason `ice`);
  - `ice_step_ms` ≤ 0.15 (mean ice step per inner step);
  - `ice_visual_ms` ≤ 0.5 (needs a render frame: report it from `icebergs` instead if the run is headless);
  - `groundings` = 0.
- **New rubric section** `## Ice (102)`: "(102) Glacier ice reads as ice: bergy bits as white-and-blue blocky chunks from car to house size, standing clear of the water and easy to see by day; growlers as low glassy lumps nearly awash, washed over by the waves and hard to pick out in chop, at night or in fog; brash ice in the water near the glacier face. The ice bobs and leans with the waves and never floats above or sinks through the water. On the chart the ice field is a pale shaded zone with a clear edge line, denser near the glacier." Knobs: `IceConfig` sizes, freeboards and `cull_m`; the `IceMeshes` colours and variants; the `ChartStyle` ice colours.
- **Thresholds,** as 101 sets them: every judged line at least 3 in `icebergs`, Ice at least 4 on `ice_bergy_day`, and every image check passing. Also re-run `northwest_tour northwest_tour_low northwest_tour_high passage_x16 charts forecast_board`, and `leg_encounters_nw` if 101 is built. No judged line may drop: brash replaces 44's decorative ice in the glacier still, so the Islands line must hold. The behaviour targets must stay as they are, because those scenarios run without contact ice.
- **Knobs:** `data/ice_config.tres`; `IceMeshes` colours, variants and triangle counts; `IceVisuals` sink and fade; `ChartStyle.ICE_*`.
- **Never run `--accept`.** The two new scenarios have no baseline and wait for Yoeun's first `--accept`. Say in the notes whether `northwest_tour`'s glacier still changed.
- Up to 5 fix rounds, then `## Blocked` (README step 6).

## 9. Out of scope

- Ice anywhere without a calving FJORD source; sea ice, freezing or snow on deck; ice in the tropics.
- Radar, a crew lookout call or an ice searchlight. Fog in Cruise (v1 has none, 62). Ice lessons in Learn.
- Real fracture physics, calving waves, or bergs rolling over. Ice damaging AI boats, or AI routes planned around ice. Contact between ice and marks or docks (ice passes through buoys, which have no contact shapes, as in 66).
- New synthesized sounds (the ice reuses `thunder`, `ground_crunch` and the bump cues). Auto-sail creeping through ice at a slow speed (Yoeun chose hand-steering instead).
- 92's ferry and fishing boats themselves; 99's warp and 101's encounters themselves (Notes say how they treat the ice).

## 10. Done when

- [ ] In the Cruise game in the Northern Sound, Glacier Inlet calves bergy bits, growlers and brash. The ebb carries them out of the inlet onto the Ice Bay leg. Hitting them damages the hull, and harder at speed. The field is charted, and the forecast board names it.
- [ ] Auto-sail warns at 500 m and hands the helm over 200 m before the field edge. Passage mode stops at 500 m, AI boats slow in the ice, and nothing changes in the tropics, in Learn, or in worlds without `World.ice`.
- [ ] Tests, performance and the quality gates pass. The notes give the measured budgets and anything left for Yoeun's `--accept`.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#102 Icebergs: calving ice in Glacier Inlet that can hole the boat".

## Notes

- **Yoeun 2026-12-09:** icebergs in the Northern Sound that can damage the boat, "since it forces you to actively sail". Auto-sail stops at the field edge with an alarm and hands over the helm; passage mode stops there too.
- **Yoeun 2026-12-09 confirmed (a) hand-steering through the ice to and from Ice Bay (no auto-sail creep) and (c) the damage numbers as written; (b) and (d) stand as planning defaults. Built right after 101.** The points were:
  - (a) Ice Bay's dock sits about 400 m from the face, inside the thick ice. Every dock gets a 150 m ice-free pocket, and auto-sail is never allowed in the field. So every Ice Bay trip in ice ends, and starts, with 1–2 km of hand-steering. The alternative would be auto-sail creeping through at about 2 kn.
  - (b) In v1, growlers in fog appear only in the quality still, because Cruise has no fog.
  - (c) The damage numbers: a bergy bit at 6 kn is about 70 %, a tow-level hit.
  - (d) Contact ice is on in the player's Cruise game only (`World.ice`), like the traffic. Test worlds and the existing quality tours see brash only.
- **For 99 (time warp, not built):** ice is a stop reason. `warp_reason()` drops to ×1 with reason `ice` (text `PASSAGE_ICE`) when the zone is within `warn_m` on the corridor (the same corridor as the shoal reason: along the course with a destination, else along the heading), or when the boat is inside the zone. `can_raise()` refuses while that holds.
  - Whichever of 99 and 102 is built second moves the check into `StopReasons`: if 99 is first, this ticket adds it there; if 102 is first, 99 moves Passage's `ice` check with the rest.
  - The ice steps per inner step and never reads the warp factor, so ×4 stays bit-identical.
  - 99's day rate 24 halves the tide period in real time. The ice's own clock is sim seconds, so only the ebb–flood rhythm of the field's tip speeds up.
- **For 101 (leg encounters, not built):** ice is not an encounter kind. `LegPlanner.quiet_reason()` gains `&"ice"` while the boat is within `warn_m` of the zone, and every placement point (wildlife, flocks, the bait ball, a `boat` encounter's whole `run_clear` line) must lie outside the zone by at least `zone_pad_m`. Whichever is built second adds this.
  - The weather buoy on the Harlow–Ice Bay route may sit in the scattered ice on an ebb. Ice drifts through it (no contact); that is accepted.
- **For 92 (Northern Sound traffic, not built):** the ferry's Harlow–Ice Bay route crosses the field. It slows to `ai_ice_kn` there, so allow for it in the timetable check (15 minutes). Choose fishing grounds outside the inlet. AI boats push ice aside and never take damage from it.
- **For 32 (performance):** the Deck knobs are `cull_m`, `max_brash`, `lod_near_m` and `bob_far_every`. The ice sim runs inside the `sim` Perf section and the visuals inside `effects`.
- **Time base:** sim seconds for all ice motion (see section 5), because a game-time field would move its edge at several knots in real time at day rate 12 or 24. The warm start gives a steady stream from the first minute.
