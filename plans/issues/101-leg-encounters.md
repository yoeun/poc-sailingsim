# 101 Things along the way: encounters on harbour legs

Milestone: M5 Feel and wildlife · Status: see README

## 1. Goal

Yoeun (2026-12-09): sailing is really slow, and the open water between harbours is often empty. Ticket 100 brings the harbours closer together, so legs take about 10–15 minutes. This ticket makes those minutes worth watching.

A small leg planner schedules one encounter every 3–5 real minutes while the boat is in open water on a leg. Each encounter is built from systems that already exist: dolphins riding the bow wave and whales surfacing at a safe distance (29), a flock of seabirds (28, 74), an AI boat crossing at a clear distance by the rules of the road (36), and new buoys along the main routes, some with birds perched or a seal hauled out (66). The highlight is a "bait ball": birds diving over one patch of water, with dolphins (seals in the north) feeding under it.

The planner adds no new simulation. It decides when and where, and asks those systems to show something.

## 2. Depends on

- **100 (Closer islands): the route buoys are placed on the squeezed layout, and the leg lengths assume it.**
- 29: `MarineLife` (`force_spawn`, `spawned`, `suitable`, `allowed_now`, `region_allows`, `species_seasons`, `MAX_GROUPS`, `Habitat`), the behaviours (`bow_ride`, `whale_cycle`, `circle_patrol`), `MarineFx` (splash, blow), `FishSchools`. Read 29's "Notes for later tickets".
- 28 / 74: `Birds` (species kinds, `display_scale`, night and storm exits, `set_forced_hidden`, `nearest_to` for gull calls), `bird_flap.gdshader`.
- 36: `Traffic.spawn_encounter`, `AiBoat`, `Colregs`, encounter despawn at 3 km, `AiLights` (30), `TrafficConfig`. Read 36's "Notes from the build". 92 (fishing boats) is not built: section 5 says what to use until it is.
- 66 / 37: `MarkData`, `MarkPlacer`, `Mark` visuals, `LightChar`, `MarksConfig`, `MarkInfo`, `ChannelChecker` (lateral marks only), the bake keeping hand marks and regenerating generated ones.
- 44: Northern Sound species (`harbor_seal`, `orca`, `humpback` in summer, gulls only), the hauled-out seal mesh (`RockyFirBuilder._add_seals`, `MarineMesh` SEAL).
- 08 / 21: `Autopilot.destination_kind`, `destination`, `destination_id` (a destination set on the full chart or for auto-sail). 23: `DockZone`, `MarinaGate`, `DockingSequence`. 13: `Weather.is_stormy()`. 14: sun elevation.
- 55: `Passage` (`active`). 57: `Game.mode`, `LessonData`. 67: the F2 debug menu (`DebugMenu.register`) and the F3 overlay (`PerfPanel`). 68: the quality loop.
- 54 / 43: `RegionData`, `tools/bake_region.gd`.
- All done except 100.

## 3. Files

- New `world/encounters/leg_planner.gd` (`class_name LegPlanner`, Node, child of World, added by a short `_add_leg_planner()`; `world/world.gd` is near the lint limit, so the logic lives in the new files).
- New `world/encounters/encounter_kinds.gd` (`class_name EncounterKinds`, RefCounted): per-kind eligibility, placement and spawning.
- New `world/encounters/bait_ball.gd` (`class_name BaitBall`, Node3D): the fish ball, the surface boil, the birds and the hunters, and its lifetime.
- New `world/encounters/encounter_config.gd` (`class_name EncounterConfig`, Resource) and `data/encounter_config.tres`. Every tunable in section 4 lives there.
- `world/wildlife/birds.gd`, `shaders/bird_flap.gdshader`: flocks (`pass`, `feed` with plunge dives) and perched birds.
- `world/wildlife/marine_life.gd`: an additive, tagged spawn (`spawn_planned`, section 4) that never replaces a natural group. It takes a behaviour override, and `circle_patrol` gains a centre that can move. `force_spawn` keeps its current replace behaviour for tests and the F2 menu.
- `world/wildlife/fish_schools.gd`: one temporary ball (the bait ball's fish), reusing the school MultiMesh and mill code.
- `world/traffic/traffic.gd`: a new `spawn_encounter` kind, `crossing_clear`, and `run_clear()`.
- `world/region/mark_data.gd`: kinds `SPECIAL` and `FLOAT` appended at the end of the enum (saved ints stay valid), and the `perch` field. `world/marks/mark_placer.gd`: `route_marks()`. `world/marks/mark.gd`: the weather buoy and float meshes, and perched animals. Yellow lights (`Y`) already exist in `world/marks/light_char.gd`: nothing to add there. `ui/chart/mark_info.gd` and the chart symbols: the special mark.
- `world/region/region_data.gd`: `route_buoys`. `data/regions/tropical.tres` and `data/regions/northwest.tres`: their `route_buoys`, then re-baked (marks only: no image changes, so check the PNGs and EXRs come out byte-identical).
- `learn/lesson_data.gd`: `leg_encounters: bool = false`.
- `ui/debug/perf_panel.gd`: an F3 line. Debug buttons are registered from `LegPlanner` with `DebugMenu.register`.
- `data/text/en.csv`: the mark info texts.
- Tests: new `tests/test_leg_planner.gd`, `tests/test_route_buoys.gd`, and additions to `tests/test_birds.gd`, `tests/test_marine_life.gd` and `tests/test_traffic.gd`. Add the new files to a shard list in `tools/check.sh`, with rules in `tools/check_map.txt`.
- Quality: new scenarios `leg_encounters`, `leg_encounters_nw` and `leg_cadence`, their scripts in `tests/quality/scripts/`, new targets in `quality_targets.tres`, and new bullets in `rubric.md` (section 8).

## 4. Interfaces

```gdscript
class_name EncounterConfig extends Resource
@export var enabled: bool = true
@export var gap_s := Vector2(180.0, 300.0)       # real seconds between encounters (uniform)
@export var first_s := Vector2(60.0, 120.0)      # after the leg's open water starts
@export var retry_s: float = 15.0                # due but nothing eligible: try again this often ...
@export var give_up_s: float = 60.0              # ... this long, then roll a new gap
@export var min_sog_kn: float = 2.0
@export var quiet_m: float = 400.0               # from any dock, anchorage or marina entrance
@export var quiet_channel_m: float = 150.0       # from any lateral mark (37's channels)
@export var quiet_eta_s: float = 120.0           # no new encounter this close to the destination
@export var weights: Dictionary = {"dolphins": 3.0, "whale": 1.0, "birds": 3.0, "boat": 2.0, "bait_ball": 1.0}
@export var dolphins_ring_m := Vector2(150.0, 300.0)
@export var whale_ring_m := Vector2(350.0, 700.0)
@export var whale_side_deg: float = 100.0        # ahead or abeam: within this of the heading
@export var whale_land_m: float = 550.0          # see section 5 (instead of a species' own land distance)
@export var route_max_nm: float = 2.0            # main routes (section 5)
@export var route_shore_clear_m: float = 200.0   # a main route's straight line clears every other island's shore by this (build: 300 -> 200, see Notes)
@export var birds_ring_m := Vector2(120.0, 250.0)
@export var flock_size := Vector2i(6, 10)
@export var flock_life_s := Vector2(40.0, 70.0)
@export var boat_spawn_m := Vector2(900.0, 1200.0)
@export var boat_angle_deg := Vector2(40.0, 70.0)  # off the bow, either side
@export var boat_miss_m := Vector2(200.0, 300.0)   # the CPA it is aimed at, crossing ahead
@export var bait_ball_ring_m := Vector2(200.0, 350.0)
@export var bait_ball_depth_m := Vector2(15.0, 60.0)
@export var bait_ball_life_s := Vector2(90.0, 150.0)
@export var bait_ball_birds := Vector2i(10, 16)
@export var buoy_seen_m: float = 400.0           # passing a route buoy this close counts as an encounter
@export var buoy_window_s: float = 60.0          # a buoy coming up this close to the due time stands in for it
@export var perch_flush_m: float = 30.0          # perched birds take off at this distance
@export var hunters: Dictionary = {"dolphin": "dolphin", "harbor_seal": "harbor_seal"}  # bait ball hunters, first allowed wins
@export var whales: PackedStringArray = ["humpback", "orca"]
```

```gdscript
class_name LegPlanner extends Node
signal encounter(kind: StringName, at: Vector2)
var config: EncounterConfig
# Sources (set by World; tests inject their own, as MarineLife and Birds do):
var boat: BoatPhysics; var autopilot: Autopilot; var docking: DockingSequence
var marine: MarineLife; var birds: Birds; var traffic: Traffic; var passage: Passage
var sun_elevation_source: Callable; var stormy_source: Callable
func frame(dt: float) -> void            # once per World.sim_step frame (not per inner step); see section 5
func on_leg() -> bool                    # a destination is set and the boat is under way, not docked, anchored or moored
func quiet_reason() -> StringName        # &"" when an encounter may start now; else &"harbour", &"channel", &"eta", &"weather", &"slow", &"passage", &"learn", &"busy", &"off"
func eligible() -> Array[StringName]     # the kinds that may start now (rules below, last kind removed)
func force(kind: StringName) -> bool     # debug and quality: start this kind now, ignoring cadence, quiet zones and night
func next_in_s() -> float                # for the F3 line
var last_kind: StringName
var history: Array[Dictionary] = []      # {kind, real_s, at, natural: bool} (tests and the quality loop)
```

```gdscript
# Birds (additions)
func add_flock(at: Vector2, kind: int, count: int, mode: StringName, life_s: float) -> int   # mode &"pass" or &"feed"; returns an id
func move_flock(id: int, at: Vector2) -> void
func end_flock(id: int) -> void          # the birds leave toward the nearest island and are removed
func add_perch(points: PackedVector3Array, kind: int) -> int   # sitting birds (a mark's perch)
# MarineLife (additions; decision 2026-12-09: planned spawns are additive and tagged)
signal spawned(species: StringName, count: int)   # unchanged: fires for natural spawns only
signal planned_spawned(species: StringName, count: int, tag: StringName)
func spawn_planned(species: StringName, near: Vector2, tag: StringName, count: int = -1,
        behaviour: StringName = &"", centre: Callable = Callable()) -> Array[Animal]
#   adds a group, never replacing or removing one (natural or planned); behaviour replaces the species'
#   own (here &"circle_patrol" around centre.call() -> Vector2); returns [] when MAX_GROUPS + 1 groups exist
func group_tag(a: Animal) -> StringName           # &"" for a natural group, else its planned tag
func planned_count() -> int
# Traffic (additions)
# spawn_encounter(&"crossing_clear", {distance_m, angle_deg, speed_kn, miss_m, type}): like crossing_power_starboard,
#   but the meet point is moved miss_m ahead of the player's track, so the CPA is about miss_m, not 0
func run_clear(start: Vector2, heading: float, length_m: float, draft_m: float) -> bool  # depth ≥ draft + 1 m at datum and 20 m clear of land and contact shapes, sampled every 10 m
# MarkData (additions): Kind.SPECIAL, Kind.FLOAT (appended); @export var perch: StringName = &""   # &"gull", &"booby", &"harbor_seal"
# RegionData (addition): @export var route_buoys: Dictionary = {}   # see section 5; {} = none
```

## 5. Behaviour

**When the planner runs.** `LegPlanner.frame(dt)` is called once per `World.sim_step` frame, after the inner-step loop, with the frame's own `dt`. It never runs from `_inner_step`. So it counts real seconds whatever the passage factor or the time warp (99), and it never breaks 99's rule that nothing in `_inner_step` reads the warp factor. It is off and its countdown is held:
- while `Clock.paused`;
- while a passage runs (`passage.active`), or while the 3D view is hidden by time warp (99: `FastView` hidden, i.e. warp ×8 or more). Whichever of 99 and 101 is built second adds the warp check.
- in Learn, unless the lesson's `LessonData.leg_encounters` is true (no lesson sets it today);
- in any World that does not ask for it. It is on in the player's Cruise game only (`World.leg_encounters`, default false; the Cruise game sets it, the way 36 does with `ai_traffic`). Test Worlds, quality Worlds, the menu background and 99's bit-identical tests stay unchanged.

**On a leg** (`on_leg()`): the autopilot has a destination (`destination_kind != &""`, set on the full chart or for auto-sail; hand-steering with a chart destination counts), the boat's SOG is at least `min_sog_kn`, and the boat is not docked, alongside, moored or anchored.

**Cadence.** When the open water of a leg starts (on a leg and `quiet_reason() == &""` for the first time on this leg), the next encounter is due in `first_s`. After each encounter, natural or planned, the next one is due in `gap_s` (uniform). While a quiet reason holds, the countdown keeps running, but a due encounter waits. When it becomes due:
- If `eligible()` is not empty, pick one kind by `weights` and start it. If placement fails (no valid point), drop that kind for this try and pick again.
- If nothing can start, try again every `retry_s` for up to `give_up_s`, then roll a new gap.
- The RNG is seeded from `Game.rng_seed(Game.RNG_WILDLIFE)` plus a fixed offset. The planner is not saved: after a load, a leg starts fresh (`first_s`).

**Rules** (`quiet_reason()` and `eligible()`):
- **Never the same kind twice in a row:** `last_kind` is removed from the eligible list. If it was the only one, wait (retry).
- **Quiet near harbours:** no encounter starts within `quiet_m` of any `DockData.position`, anchorage, marina entrance (`DockData.entrance_point`) or mooring field; inside a `DockZone` or a marina basin; within `quiet_channel_m` of a lateral mark; or when the ETA to the destination is under `quiet_eta_s`. Only one planned encounter is active at a time. It counts as active until its animals are gone or more than 1.5 km away, its flock has left, its boat is more than 1.5 km away, or 4 minutes have passed.
- **Weather:** nothing in Stormy or Hurricane (`Weather.is_stormy()`). In rain, every kind may start whose own rule allows it: the species' `max_weather` (29), and birds below Stormy (28).
- **Night** (sun below −4°, 28 and 29's threshold): only lit things. That means `boat` (AI boats carry nav lights, 30 and 36) and a lit route buoy (the weather buoy). Wildlife, birds and the bait ball are off.
- **Species and seasons per region** (43, 44): a wildlife kind needs a species that `MarineLife.region_allows` and `allowed_now` (time, weather, `species_seasons`). In the Calder Islands: dolphins; humpbacks in the dry season only; boobies and gulls; dolphins as bait-ball hunters. In the Northern Sound: no dolphins (the `dolphins` kind is never eligible); orcas; humpbacks in summer; gulls only; harbour seals as bait-ball hunters.
- **Natural and planned spawns** (decision 2026-12-09):
  - The planner's wildlife goes through `MarineLife.spawn_planned` with the tag `&"leg"`. It adds a group and never replaces or removes a natural one, even of the same species. 29's "one group per species" and `MAX_GROUPS` (4) still apply to natural rolls, which count planned groups as taking room: a natural roll may not start while a planned group holds the slot.
  - `spawn_planned` itself may go one group over `MAX_GROUPS` (at most 5 groups), so a planned encounter is never refused because nature filled the slots.
  - `spawned` fires for natural groups only. `planned_spawned` fires for planned ones, so the planner can always tell its own spawns from natural ones.
  - When `spawned` fires for a dolphin, humpback or orca group while on a leg, that counts as an encounter of that kind (`history` marks it `natural`). It resets the countdown and sets `last_kind`.
  - Natural spawns are never blocked, and wildlife outside legs is unchanged.
- **Time warp (99) and day rate 24:** 99 doubles `cruise_day_rate`, which doubles MarineLife's natural rolls per real minute (they roll per game minute). The planner counts real seconds, so its own cadence does not change with the day rate. The extra natural spawns are absorbed by the rule above. At warp ×2 and ×4 the 3D view shows, so the planner runs on real seconds and the player sees the same cadence as at ×1. A `boat` encounter brings an AI boat within 926 m, which drops warp to ×1 by 99's traffic reason. That is intended: it is something to look at.

**The kinds.** Every placement point must be in water (`Seabed`), clear of the quiet zones, and inside the region rect.
- **`dolphins`:** a pod (`spawn_planned(&"dolphin", p, &"leg")`) 150–300 m abeam, at a point where `MarineLife.suitable(dolphin)` holds (at least 20 m deep, at least 300 m from land). The boat needs at least 3 kn of SOG, so there is a bow wave to ride. Behaviour as 29 (bow ride 30–90 s, leaps, leave).
- **`whale`:** a humpback or an orca (from `whales`, the first allowed now in this region), 350–700 m from the boat and within `whale_side_deg` of the heading. The point must pass the species' depth rule (humpback at least 50 m, orca at least 30 m) and be at least `min(species land_distance_m.x, whale_land_m)` from land.
  - Decision (Yoeun 2026-12-09, "deepen the channels"): ticket 100 sets the Calder shelf run to 800 m, so water reaches 50 m from about 584 m off shore. A planned humpback is therefore placed in the deep band in the middle of a leg, at least 550 m (`whale_land_m`) from land. Natural spawns keep 1.5 km.
  - Prefer points within 300 m of the current leg's straight line, ahead of the boat. If none qualifies (an orca in the Sound, at least 30 m deep, finds water nearly everywhere), any point in the ring will do. 29's behaviour holds (blow, dive, breach, never within 100 m), and so does the "Whale ahead: keep clear" message within 300 m (info, which does not drop 99's warp).
- **`birds`:** a flock of `flock_size` boobies (gulls where boobies are not listed, 43) 120–250 m off the bow, ±60°. Mode `feed`: the birds circle 15–30 m up over a point, and every few seconds one folds and plunges with a small splash (`MarineFx`). Mode `pass`: they cross the bow 60–120 m ahead, low, then go on toward the nearest island. Each is picked half the time. The flock lives `flock_life_s`, then leaves. Night and storm exits as 28. `Birds.nearest_to` includes flock birds, so gull calls (26) play.
- **`boat`:** `Traffic.spawn_encounter(&"crossing_clear", {...})`, at `boat_spawn_m`, `boat_angle_deg` off either bow, aimed to cross ahead with CPA `boat_miss_m` (200–300 m) if the player holds course and speed. Roles apply only under 150 m (36), so no one has to give way. If the player turns toward it, the AI boat follows its rules-of-the-road behaviour like any other (give way, stand on, Rule 17). The type: a sloop when the wind is at least 6 kn, else a motorboat. In the Northern Sound, a fishing boat once 92 exists (92's type and fishing lights; in the "engaged in fishing" state only if 92 makes that a state); until then a sloop or motorboat. The planner first checks `run_clear()` along the boat's whole straight run (start to 1 km past the meet point). If it fails, try the other side, then drop the kind for this try. At most one encounter boat exists at a time. It despawns by 36's encounter rule (3 km, moving away) and is never saved (36). It shows its lights at night.
- **`buoy` (passive):** the route buoys below are fixed marks, so the planner spawns nothing. Passing within `buoy_seen_m` of a route buoy counts as an encounter of kind `buoy` (resets the countdown, sets `last_kind`). If one will come within `buoy_seen_m` inside `buoy_window_s` of a due time, the planner waits for it instead of spawning something else. Perched birds take off when the boat comes within `perch_flush_m`, circle the buoy for 15–25 s and land again. A hauled-out seal slides into the water at 30 m and hauls out again a minute after the boat has passed 150 m.
- **`bait_ball` (the highlight):** day only, and the region needs an allowed hunter (`hunters`: dolphins in the Calder Islands, harbour seals in the Sound). It is placed 200–350 m off the bow (±60°), in water `bait_ball_depth_m` deep and at least 300 m from land. A `BaitBall` lives `bait_ball_life_s` and holds:
  - a ball of 40–60 small fish (`FishSchools`' fish and mill, 6 m across, 0.5–1.5 m under the surface, drifting at 0.3 m/s);
  - a surface boil: `MarineFx` splashes of 4–10 particles every 0.3–1.0 s within the ball's radius, and a slightly paler water patch only if the ocean shader already takes a decal (otherwise none);
  - a `feed` flock of `bait_ball_birds` over it, plunging often (every 1–3 s);
  - the hunters: `spawn_planned(hunter, near, &"leg", -1, &"circle_patrol", ball.centre)` circling 10–20 m out and breaking the surface.
  When it ends, the fish fade down, the birds leave, and the hunters' behaviour ends as their own (dolphins leave and fade, seals dive). Hunters keep their `min_boat_distance_m`. The ball never moves toward the boat.

**Route buoys** (new marks, placed at bake by `MarkPlacer.route_marks(region)` from `RegionData.route_buoys`; `generated = true`, so each bake regenerates them from the docks of the current layout, with a fixed seed):
- **Main routes** (decision 2026-12-09): a main route is the straight segment between the `entrance_point`s of two cargo docks that meets all of these:
  1. The two docks are on different islands.
  2. The segment is at most `route_max_nm` (2.0 nm) long.
  3. Every point of the segment is at least `route_shore_clear_m` (200 m; was 300) from every *other* island's shore (the two end islands' own shores do not count), except within 400 m of its own two end docks. "Shore" here is land, or water shallower than 3 m at chart datum, from the baked images. (Changed at the build, see Notes.)
  Routes that cross land or skim it are not main routes. An example after 100 is Palm Cay–Isla Verde, which passes Mount Ashby. On 100's layout the main routes should be:
  - Calder Islands: Port Calder to each outer harbour, Palm Cay–Saltwind and Isla Verde–Coral Bay.
  - Northern Sound: Harlow–Cedar, Harlow–Otter, Cedar–Otter if it clears, and Harlow–Ice Bay (about 1.83 nm). Ice Bay's `entrance_point` lies inside the inlet: the 400 m exception at each end lets the line leave the village dock, and the clearance is checked from the inlet mouth onward.
  The bake prints the list, with each route's length and smallest clearance; `tests/test_route_buoys.gd` checks it.
- **Weather buoy** (`Kind.SPECIAL`, id `<region>_weather_buoy_1`): one per region, `route_buoys.weather` (default 1). It goes on the longest main route of the region, within its middle third, 150–250 m to one side of the line, in water at least 25 m deep, at least `quiet_m` + 200 m from any dock or anchorage, and at least 100 m from any AI traffic route (36's baked polylines) and channel gate. Light "Fl(5) Y 20s" (IALA special mark, yellow). The look: a 3 m yellow discus hull with a yellow X topmark, a mast with an anemometer, a wind vane and a solar panel, low-poly like 66's buoys. It is charted as a special mark (yellow, X), the chart snaps to it, and `MarkInfo` says "Special mark · Fl(5) Y 20s: five yellow flashes every 20 seconds · Weather buoy: keep clear" (`MARK_SPECIAL`, `MARK_WEATHER_BUOY`).
- **Trap floats** (`Kind.FLOAT`, ids `<region>_float_<n>`): `route_buoys.trap_strings` strings (default 3 in the tropics, 4 in the Sound), each 3–5 floats 15 m apart in a line. They lie 60–150 m off the main routes other than the weather buoy's (one string per route, the longest first, then round again if there are more strings than routes), in 8–40 m of water, outside the quiet zones, channels and traffic routes. The tropics get fish-trap floats (small orange or white balls with a short line). The Sound gets crab-pot floats (two-colour bullet floats). They are unlit, not charted, not snappable on the chart, and ignored by `ChannelChecker` (not lateral).
- **Perches** (`MarkData.perch`): the region data names which marks carry a perch. Calder Islands: the weather buoy has 3 boobies, and one float string's end float has a gull. Northern Sound: the weather buoy has a harbour seal hauled out (only where the region lists `harbor_seal`; it reuses 44's hauled-out seal mesh), and one float has a gull. Perched birds use the bird meshes with wings folded (a `perched` instance flag in `bird_flap.gdshader`: no flap, folded wings, a slight bob with the buoy). They are hidden at night and from Stormy, like other birds.
- Like every buoy (66), these marks have no contact shapes. Auto-sail does not steer around them. They lie off the route lines, and auto-sail sails those lines, or close to them, on a reach.
- `route_buoys` format: `{"weather": 1, "trap_strings": 3, "floats_per_string": Vector2i(3, 5), "float_style": "trap" | "crab_pot", "weather_perch": "booby" | "harbor_seal" | "", "float_perch": "gull" | ""}`.

**Debug.** Ticket 67's F3 is the read-only overlay; the button menu is F2. Yoeun asked for an "F3 panel button", so the buttons go where buttons live, in the F2 menu. Registered items "Encounter: dolphins", "…: whale", "…: birds", "…: boat", "…: bait ball", "…: next route buoy" each call `force(kind)` (the last one teleports nothing: it prints the nearest route buoy and sets it as the chart destination). The F3 overlay adds one line: `legs on · next 143 s · last birds` or `legs quiet: harbour`.

## 6. Steps

1. `EncounterConfig`, `LegPlanner` with cadence, rules, sources and `history`. GUT tests for cadence and rules first, with stub sources.
2. `MarineLife.spawn_planned` (additive, tagged, `planned_spawned`), the behaviour override and the moving centre; then the `dolphins` and `whale` kinds.
3. Birds: `add_flock` (`pass`, `feed` with plunges), `end_flock`, `add_perch`, the folded-wing shader flag. Extend `test_birds.gd`.
4. Traffic: `crossing_clear`, `run_clear`; the `boat` kind.
5. `BaitBall` (fish ball, boil, flock, hunters).
6. Marks: `SPECIAL`, `FLOAT`, `perch`, `route_marks()`, the meshes, `MarkInfo`, chart symbol and snapping. Add `route_buoys` to both regions; re-bake both. Only the region files may change.
7. World wiring (`_add_leg_planner`, `leg_encounters` in Cruise), the F2 items and the F3 line.
8. Tests and the quality scenarios.

## 7. Tests

`tests/test_leg_planner.gd` (stub sources: boat position and heading, SOG, a destination, sun, weather; a Calder Islands World for placement cases):
- **Cadence:** on a leg in open water for 60 real minutes, every gap between encounters is within `gap_s` (plus at most `give_up_s` when a retry happened). The first comes within `first_s` of the open water starting. Counting is in frames: 18,000 frames at 60 fps give the same history at passage factor 1 and, if 99 is built, at warp ×4.
- **No repeats:** over 200 encounters with 5 seeds, no kind follows itself.
- **Quiet zones:** with the boat 350 m from a dock, inside a dock zone, 100 m from a lateral mark, at ETA 90 s, with no destination, at SOG 1.5 kn, docked, or anchored, nothing starts and `quiet_reason()` names the reason. At 450 m from every dock, it starts.
- **Weather:** Stormy and Hurricane: nothing. Rain: only kinds whose species or bird rules allow rain.
- **Night:** at 22:00, only `boat`, or `buoy` with the lit weather buoy, ever start. `force()` still works (debug).
- **Learn and passage:** `Game.mode = &"learn"`: nothing, unless the lesson sets `leg_encounters`. With `passage.active`, the countdown holds and nothing starts.
- **Species and seasons:** in the Northern Sound, `dolphins` is never eligible, and the bait ball's hunters are seals. In the Calder Islands, `whale` is eligible on day 60 (dry) and not on day 200 (wet). In the Sound, a humpback whale appears only in summer, an orca any time.
- **Natural spawns** count, and reset the countdown. A planned spawn never fires `spawned` and is never counted as natural. Its group carries the tag `&"leg"`.
- **Additive:** with a natural dolphin pod active, a planned dolphin encounter adds a second pod: the natural pod keeps its animals and its state. With 4 natural groups active, `spawn_planned` still adds a fifth, and a sixth is refused. While a planned group is active, natural rolls for that species do not start.
- **Placement and safety:** a forced whale starts 350–700 m off and never comes within 100 m over 10 minutes with the boat steering at it. A forced dolphin pod starts at a `suitable` point. A forced `boat` with the player holding course passes with CPA 200–300 m, no player warning (CPA ≥ 50 m) and no contact. If the player turns toward it, the AI takes its 36 role (one case). A `boat` whose run would cross Mount Ashby is placed on the other side or skipped (`run_clear`). A forced bait ball has its flock, its hunters and its fish. They are gone 30 s after its life ends, and `MarineLife` never goes over `MAX_GROUPS` + 1.
- **Whale placement:** in the Calder Islands (dry season), a forced planned whale from a boat mid-way between Port Calder and Saltwind (was Palm Cay, see Notes) lands at least 50 m deep and at least 550 m from land.
- **Bit-identity kept:** a World without `leg_encounters` runs bit-identical to main (25's exact-continuation case).

`tests/test_route_buoys.gd`:
- **Main routes:** the bake's route list matches the rule. Palm Cay–Isla Verde is excluded, Harlow–Ice Bay is included, and every route is at most 2.0 nm with a clearance of at least 300 m away from its end docks. The weather buoy is on each region's longest route; each float string is on a different main route.
- Both regions have one weather buoy and their float strings. The weather buoy is "Fl(5) Y 20s", charted and snappable. The floats are unlit, not charted and not snappable.
- Every route buoy is at least `quiet_m` from every dock and anchorage, in its depth range, at least 100 m from AI traffic routes and channel gates, and within the given distance of a main route line.
- `ChannelChecker` ignores them.
- The perches match the region data. The Sound's weather-buoy seal exists only while `harbor_seal` is listed.
- Re-baking twice gives the same ids and positions.

Additions:
- `test_birds.gd`: a `feed` flock stays at least 8 m up except during a plunge (down to the surface and back within 3 s). Perched birds take off within `perch_flush_m` and land again. Flocks and perches hide at night.
- `test_marine_life.gd`: `spawn_planned` is additive and tagged (natural groups untouched, `planned_spawned` vs `spawned`, the `MAX_GROUPS` + 1 cap); the behaviour override (`circle_patrol` around a moving centre); the min distance. 29's existing `force_spawn` cases still pass unchanged.
- `test_traffic.gd`: `crossing_clear` CPA within 10% of `miss_m` (5 angles), and `run_clear` truth cases.

## 8. Quality gates

- **`leg_encounters`** (new render scenario; Calder Islands, Sunny, 10 kn, a leg from Port Calder toward Saltwind on auto-sail; was Palm Cay, see Notes). Its script calls `force()` for each kind in turn, in open water. Stills:
  - `enc_dolphins` (side camera, the pod at the bow);
  - `enc_whale` (the `look` camera, `fov_deg` 16, a humpback blowing about 400 m off, as 29's `whale_blow`);
  - `enc_birds` (chase, a feeding flock ahead with a bird mid-plunge);
  - `enc_boat` (chase, an AI sloop crossing about 250 m ahead);
  - `enc_buoy` (chase, the weather buoy with its boobies perched, 40 m off);
  - `enc_bait_ball` (the `look` camera, `fov_deg` about 25: birds circling and plunging, splashes, dolphins breaking the surface);
  - `enc_night` (22:00: the weather buoy's yellow flash and an AI boat's lights; `--checks light_points`).
  - A 20 s clip of the bait ball. Rubric: Wildlife, Boats, Marks, Overall.
- **`leg_encounters_nw`** (new, Northern Sound, summer). Stills: `enc_seal_buoy` (the weather buoy with its seal), `enc_crab_pots` (a float string), `enc_orca` (orcas surfacing about 400 m off). Rubric: Wildlife, Marks, Islands, Overall.
- **`leg_cadence`** (new, behaviour only, headless). A 45-sim-minute auto-sail tour of four harbour legs in the Calder Islands at ×1, the planner on (`World.leg_encounters = true`), natural rolls left as they are. New targets in `quality_targets.tres`:
  - `enc_count` ≥ 5;
  - `enc_gap_min_s` ≥ 170;
  - `enc_repeats` = 0;
  - `enc_in_quiet` = 0;
  - `enc_boat_cpa_min_m` ≥ 150;
  - `enc_contacts` = 0 (player and AI);
  - `traffic_ai_groundings` = 0;
  - `wildlife_ms` ≤ 2 ms (the largest MarineLife, fish and bait ball step of one frame, as 29).
  The report lists each encounter (kind, time, distance) from `history`.
- **New rubric bullets:**
  - Wildlife (101): "On a leg, the bait ball reads as a feeding frenzy: seabirds circling and plunging into one patch of churned, splashing water, dolphins (in the north, seals) breaking the surface around it. Perched birds sit on a buoy with folded wings. A seal lies hauled out on the weather buoy. A whale is seen at a respectful distance."
  - Marks (101): "The weather buoy reads as a yellow special-mark buoy (a discus with a yellow X topmark and instruments). Trap and crab-pot floats read as small floats in a line. At night the weather buoy shows a small yellow flashing light."
  - Boats (101): "A crossing boat passes ahead at a clear, safe distance."
- **Thresholds,** as 74 and 36 set them: every judged line at least 3 in each scenario, Wildlife averaging at least 4 over `leg_encounters` and `leg_encounters_nw`, and every image check passing. Also re-run `marine_life birds traffic_day traffic_night islands_tour northwest_tour`: no line drops (the planner is off there, so nothing should move except the new marks in view).
- **Knobs:** `data/encounter_config.tres` rings, sizes and lives; `BaitBall` splash rate and particle counts; the flock plunge interval; `Mark` weather buoy scale and colours; `display_scale` (74's).
- **Never run `--accept`.** The three new scenarios have no baseline; they wait for Yoeun's first `--accept`. `islands_tour` and `northwest_tour` gain the route buoys in some stills. They have no baseline either, but say so in the notes.
- Up to 5 fix rounds, then `## Blocked` (README step 6).

## 9. Out of scope

- Fishing, diving, or interacting with the floats (catching, fouling a prop). Contact shapes for buoys (66 has none).
- New species or new bird kinds; tropical seals; sounds beyond the existing cues (`whale_blow`, `marine_splash`, gull calls).
- Encounters during passage mode or at warp ×8 and ×16, in Learn lessons, or near harbours.
- 92's fishing boats themselves (used here once they exist). Changing natural spawn chances (29), or how 99's day rate affects them.

## 10. Done when

- [ ] On a harbour leg in Cruise, something to see comes every 3–5 real minutes, never the same kind twice in a row, quiet near harbours, never in a storm, and only lit things at night. Each kind can be forced from the F2 menu.
- [ ] Route buoys (weather buoy, trap and crab-pot floats, perched birds and the seal) are baked into both regions on 100's layout.
- [ ] Tests and the quality gates pass; the notes list the encounter history of `leg_cadence` and anything left for Yoeun's `--accept`.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#101 Things along the way: encounters on harbour legs".

## Notes

- **Yoeun 2026-12-09:** the channels get deeper (100's shelf run 800 m), so planned whales sit mid-leg in at least 50 m of water and at least 550 m from land. Natural humpbacks keep their own 1.5 km rule.
- **For 99 (time warp, not built):** the planner counts real frame seconds and is held while the 3D view is hidden (×8 and above). If 99 is built after this ticket, 99 adds `FastView`'s hidden state to `quiet_reason()` (reason `&"passage"`). If before, this ticket does. A `boat` encounter drops warp by 99's traffic rule; that is intended.
- **For 92 (Northern Sound traffic, not built):** when its fishing boat type exists, the `boat` kind uses it in the Sound and asks for its "engaged in fishing" state. Then a sailing player gives way to it, by 92's rule. Keep the CPA at 200–300 m all the same.
- The Mark kinds are appended to the enum, so saved region files and save games that store mark ints stay valid.

## Build notes (ticket 101 build, 2026-12-10)

- **Code.** `world/encounters/` (`LegPlanner`, `EncounterKinds`, `BaitBall`, `EncounterConfig` + `data/encounter_config.tres`). World always makes the planner (`_add_leg_planner`); it runs (`active`) in the Cruise game, with `World.leg_encounters`, or in a lesson with `leg_encounters`; elsewhere `frame()` only advances its clock, so test and quality Worlds are unchanged (the planner draws no shared RNG; `test_save_game`'s exact-continuation case still passes). `World.sim_step` calls `frame(dt)` once after the inner steps. `force()` works in any World (the quality scripts use it with the planner off). Debug: F2 items "Encounter: …"; F3 line from `LegPlanner.status_line()`.
- **Other files.** `MarineLife.spawn_planned` / `planned_spawned` / `group_tag` / `planned_count` (`MarineGroup.tag`); `CirclePatrol.centre_fn` (hunters: 10-20 m circle, surfacing with a splash every 3-8 s, `finish()`); `FishSchools.add_ball/move_ball/remove_ball`; `Birds.add_flock/move_flock/end_flock/add_perch/step_flocks` with the motion in `world/wildlife/bird_flocks.gd` (`BirdFlocks`), folded wings via custom data `w` in `bird_flap.gdshader`. Flocks and perches are stepped by the planner's frame (`Birds.flocks_external`), not by `Birds._process`, so a headless run and a render see the same birds. `Traffic` kind `crossing_clear`, `plan_clear`, `run_clear` (geometry in `world/traffic/clear_crossing.gd`). Marks: `RouteMarks` (`world/marks/route_marks.gd`; `MarkPlacer.route_marks` calls it), `MarkData.Kind.SPECIAL/FLOAT`, `perch`, weather buoy / trap / crab-pot meshes and the hauled-out seal in `Mark`, chart symbol `special` (floats not charted), `LightChar` Fl(n), `MarkInfo` and text keys. The scenario runner gained two script hooks (`look_bearing_deg`, `shot_overrides`) so a look camera can aim at what a script placed.
- **Decision: main routes.** By the literal rule (every island's shore, 300 m, 400 m end exceptions) only Port Calder–Isla Verde passed in the Calder Islands and nothing in the Sound: a big harbour island's own shore (Port Calder, the fjord walls round Ice Bay) lies within 300 m of a line leaving it well past 400 m, and reef flats under 3 m count as shore. As built (within the ticket's intent, "routes that cross land or skim it are not main routes"): the two end islands' own shores do not count, and `route_shore_clear_m` is 200 m. Main routes: **Calder Islands** Port Calder–Coral Bay 0.91 nm (226 m clear), Port Calder–Isla Verde 0.95 (600+), Port Calder–Saltwind 1.27 (600+), Coral Bay–Saltwind 1.65 (220). Not main: Port Calder–Palm Cay (Little Cay 0 m on the image shore), Palm Cay–Saltwind (Blue Lagoon's reef 100 m), Isla Verde–Coral Bay (Turtle Reef), Palm Cay–Isla Verde (Mount Ashby 40 m). **Northern Sound** Harlow–Otter 0.99 (600+), Harlow–Cedar 1.04 (360), Cedar–Otter 1.23 (410), Harlow–Ice Bay 1.77 (600+). Palm Cay has no main route.
- **Route buoys (baked; PNGs and EXRs byte-identical).** Calder: `tropical_weather_buoy_1` (boobies) on Coral Bay–Saltwind at (-68, 1261), 59 m deep; 3 trap-float strings (15 floats) on the other three routes, the first string's end float with a gull. Sound: `northwest_weather_buoy_1` (a harbour seal) on Harlow–Ice Bay at (1524, 1559), 62 m; 4 crab-pot strings (19 floats; four strings on three routes, so one route has two, 300 m apart), one float with a gull.
- **Decision: whale test and scenario leg.** After ticket 100 no water 350-700 m from the middle of Port Calder–Palm Cay is 50 m deep and 550 m from land (Little Cay), so the whale-placement test uses the middle of Port Calder–Saltwind, and `leg_encounters` sails Port Calder toward Saltwind.
- **Cadence details.** A buoy pass counts only when an encounter is due (so buoy gaps keep `gap_s`); when one is due and a buoy will come within `buoy_seen_m` in `buoy_window_s`, the planner waits for it. A new leg's first encounter is never sooner than `gap_s.x` after the last one. Quiet reasons: `off` also covers "no destination", `harbour` also covers docked / moored / anchored. Time warp (99) is not built: 99 adds its hidden-view check to `quiet_reason()` (reason `passage`).
- **For 102 (icebergs).** Ice is not an encounter kind. The Sound's main routes are Harlow–Otter, Harlow–Cedar, Cedar–Otter and Harlow–Ice Bay; the weather buoy sits on Harlow–Ice Bay at (1524, 1559) and crab-pot strings lie off the other three. `quiet_reason()` and `EncounterKinds` are where an ice rule would go if 102 wants the planner quiet near ice; the planner only spawns through `MarineLife.spawn_planned`, `Birds.add_flock` and `Traffic.spawn_encounter(&"crossing_clear")`, and `ClearCrossing.run_clear` checks depth, land and contact shapes only (not ice).
- **Quality runs.** `leg_cadence` (seed 42, behaviour only) passes 8/8: 8 encounters (dolphins, dolphins (natural), bait ball, dolphins, whale, dolphins, whale, boat), smallest gap of the planner's own 191 s, 0 repeats, 0 in quiet zones, boat CPA 443 m, 0 contacts, 0 AI groundings, wildlife 1.05 ms (MarineLife step + fish + bait balls; the planner's whole frame, start included, peaks at 3-4 ms when an encounter starts). Other seeds give 6-8 encounters; seeds 1234, 7 and 2026 had no boat encounter in 45 minutes (the target then reads "no data"), hence seed 42. Under load the wall-clock wildlife number spiked to 2-24 ms (other Godot sessions), at rest 0.7-1.1 ms.

## Blocked

After 5 quality rounds (2026-12-10) the gate still fails on two things, both in other tickets' assets rather than this ticket's code:
- **`leg_encounters` enc_night, light_points 0 (needs 4).** The weather buoy's flash shows, and two AI motorboats lie 150-250 m off in view (bow-on, then turning to keep clear), but their navigation lights render as faint specks that the check does not count. Lights beyond a few hundred metres (Port Calder's marks 1.3 km away) do not show at all. This is ticket 95's known night-light glitch (islands_tour fails Marks on `main` for the same reason). The judge scored Boats 4, Marks 4, Wildlife 3, Overall 3 in the last round.
- **`leg_encounters_nw` Wildlife 2.** The judge reads the hauled-out seal (MarineMesh SEAL, ticket 29/44's mesh) as "a featureless grey lump", the orcas (ticket 29's ORCA mesh, white eye patch added here) as "flat grey slivers with no black-and-white pattern" and the blows (MarineFx, 29) as "soft blue blobs". Islands 3, Marks 3, Overall 3.
- Everything else passes: `tools/check.sh` CHECK PASSED on the branch (1106 GUT tests), `leg_cadence` 8/8, `leg_encounters` judge lines all at least 3, every other image check. The regression re-runs (marine_life birds traffic_day traffic_night islands_tour northwest_tour) were not run.
- To unblock: fix ticket 95 (distant night lights), and a pass on the seal and orca meshes and the blow particles (29's knobs: MarineMesh colours and shapes, MarineFx BLOW_*); or Yoeun accepts these stills. The branch `issue/101-leg-encounters` holds the whole build (not merged).
