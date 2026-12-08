# 25 Save and load (game state format)

Milestone: M4 Cargo loop · Status: see README

## 1. Goal

A Cruise game can be saved and loaded so that play continues exactly as if it had never stopped: the boat in the same place doing the same thing, the same money, cargo and contracts, and the same weather and gusts arriving at the same moments. This ticket defines the save format, collects every system's state, decides when saving is allowed, and restores a world from a save. Slots, autosave, thumbnails, crash safety and the loading screen are ticket 53; the menus that call this are 50, 51 and 53.

## 2. Depends on

- Every system's `to_dict()` / `from_dict()`: `Clock` (01), `Wind` (03), `Waves` sea state (02), `BoatPhysics` (04, incl. `hull_damage`, `cargo_mass_kg`, `extra_mass_kg`), `BoatControls` (05), `Motor` (06), `Anchor` (07), `Autopilot` (08), `Weather` (13), `Squalls` (17), `Grounding` (19), `HullState` (56), `TrackRecorder` (20), `DockingSequence` (23), `Economy` (24). Where a system lacks the pair, add it in this ticket (list them in the commit message).
- 12: `SimSnapshot` (becomes a thin wrapper over this ticket's `SaveGame`), `SimRunner`, telemetry.
- 23: `DockingSequence.is_busy()`, `is_docked()`. 55: `Passage.active`. 19: `Grounding.state`. 08: `Autopilot` sequence state (auto-anchor, hoisting). 05: hoist/reef in progress.
- 01: `Game` (`seed_text`, `seed`, `mode`), `Events`.

## 3. Files

- `world/save/save_game.gd` (class `SaveGame`, RefCounted, static)
- `world/save/save_rules.gd` (class `SaveRules`: when saving is allowed)
- `world/sim_snapshot.gd` (now calls `SaveGame.capture/apply`; it lived in `world/`, not `tests/helpers/`, since ticket 12)
- `tests/fixtures/saves/v1_docked.json`, `v1_sailing.json` (fixtures written by this ticket's test once and committed)
- `tests/test_save_game.gd`, `tests/test_save_rules.gd`

## 4. Interfaces

```gdscript
class_name SaveGame extends RefCounted
const SAVE_VERSION := 1
# Systems register themselves at World load in a fixed order; capture/apply walk this order.
static func register(name: StringName, obj: Object) -> void   # obj has to_dict() -> Dictionary and from_dict(d) -> void
static func clear_registry() -> void
static func capture(world: Node) -> Dictionary
static func apply(world: Node, d: Dictionary) -> void        # world must already have the region loaded
static func write(path: String, d: Dictionary) -> Error      # plain write here; 53 adds .tmp/.bak
static func read(path: String) -> Dictionary                 # {} with "error" key on failure: { "error": "older" | "newer" | "corrupt" | "missing" }
static func check_version(d: Dictionary) -> String           # "" ok, else "older" / "newer"
```

```gdscript
class_name SaveRules extends RefCounted
static func can_save(world: Node) -> String   # "" when allowed, else the reason shown under the greyed Save item
```

## 5. Behaviour

**File format** (JSON, UTF-8, `JSON.stringify(d, "\t", false, true)`: the 4th argument `full_precision = true` is required so floats round-trip exactly):

```json
{
  "save_version": 1,
  "saved_at_unix": 1764900000,
  "game_mode": "cruise",
  "region": "tropical",
  "seed_text": "1234",
  "player": {},
  "systems": {
    "clock": {}, "wind": {}, "waves": {}, "weather": {}, "squalls": {},
    "economy": {}, "physics": {}, "controls": {}, "motor": {}, "anchor": {},
    "autopilot": {}, "grounding": {}, "hull": {}, "docking": {}, "track": {}
  }
}
```

- `player` is reserved and empty in v1 (Yoeun: a playable character comes in the next version; its state will live here).
- Registration order (also the apply order): clock, wind, waves, weather, squalls, economy, physics, controls, motor, anchor, autopilot, grounding, hull, docking, track. AI boats (36), tides (39, derived from the clock, nothing to save), Learn progress (`user://learn.json`, 57) are not in this file; 36 registers `ai_boats` after `track`.
- Vectors are stored as arrays `[x, y]`, enums as their names, never as ints that would change if an enum is reordered.
- **RNG state:** every `RandomNumberGenerator` a system owns stores its `.state` (int) in that system's dict; noise (`FastNoiseLite`) needs only its seed and the time, which the clock and wind store. Contract and market rolls are seeded by day, so they need no RNG state.

**Capture:** `capture(world)` calls `to_dict()` on each registered system in order and fills the header. It never changes any state.

**Apply (load):** the caller (51/53) changes to the World scene with `Game.pending_load = d`; `World._ready` loads the region given in the file (`region`), sets `Game.set_seed(seed_text)` and `Game.mode`, builds every system as for a new game, then calls `SaveGame.apply(world, d)` before the first `sim_step`. Apply walks the order and calls `from_dict`. Physics state is set exactly (position, heading, velocities, heel and heel rate, yaw rate, sub-step accumulators if any). After apply, the HUD refreshes from state (no animations replay).

**Versions** (spec section 20; Yoeun approved): `save_version` is an integer bumped whenever the saved fields change. Before the first public release there are no upgraders: a file with an older number is refused with "Made with an older build" and a newer number with "Made with a newer build" (`read` returns the error; the menu greys the slot with that text). From the first public release on, each bump adds `migrate_N_to_N+1(d)`; leave a comment block in `save_game.gd` describing that rule; no migrations exist now.

**When saving is allowed** (`SaveRules.can_save`, spec section 20; the first failing rule's text is returned):
- Learn mode → "No saving during a lesson".
- `Passage.active` → "Not during a passage".
- `DockingSequence.is_busy()` → "Not while docking".
- Auto-anchoring or raising (Autopilot or Anchor sequence running) → "Not while anchoring".
- Main hoisting or lowering, a reef change in progress, a furl in progress → "Not while handling sails".
- `Grounding.state == GROUNDED` → "Not while aground".
- Otherwise allowed: sailing, motoring, drifting, docked, moored or anchored.
An autosave that falls in a refused moment waits until saving is allowed (53 implements autosave; it calls `can_save`).

**Pause menu item:** register "Save" (order 20) through `PauseMenu.register_item`, enabled by `can_save() == ""`, greyed with the reason otherwise. Until ticket 53 exists, Save writes `user://saves/quick.json` and pause-menu "Load" (order 21) reads it. 53 replaces both with the slot screen.

## 6. Steps

1. `SaveGame` registry, capture, write, read, version check; register every system in `world.gd`.
2. Add any missing `to_dict`/`from_dict`; RNG state fields.
3. `Game.pending_load` path in `World._ready`; `apply`.
4. `SaveRules`; pause menu items (quick slot).
5. `SimSnapshot` wraps `SaveGame`; tests; fixtures.

## 7. Tests

`tests/test_save_game.gd` (headless with `SimRunner`, seed "1234", tropical region, Rain weather so squalls and gusts are active):
- **Exact continuation** (spec acceptance): run 5 min of auto-sail toward Palm Cay; capture; continue 10 min recording telemetry A; apply the capture to a fresh World and run 10 min recording telemetry B: positions within 1 cm (expected bit-identical), and wind speed at the boat, weather kind, squall cells, gust times equal at every 0.1 s row.
- **Round trip through a file:** write, read, apply: same result as the in-memory capture (proves full-precision JSON).
- **Economy:** money, cargo lots with spoil timers, contracts and market stock are equal after load (spec acceptance: all cargo, money and contracts restored).
- **Docked and anchored states:** a save made docked loads docked at the same berth with physics sleeping; a save made with the anchor set loads with the anchor set at the same spot and the same rode out.
- **Versions:** a file with `save_version` 0 → `read` returns `"older"`; 2 → `"newer"`; garbage text → `"corrupt"`; the fixtures `v1_docked.json` and `v1_sailing.json` load.
- **Enum safety:** grep test: no `"systems"` dict value stores an enum as an int (each system's dict uses names).

`tests/test_save_rules.gd`: Save is refused during docking, reefing, passage mode, a Learn lesson, auto-anchoring and GROUNDED, each with its text (spec acceptance); allowed while docked, anchored and sailing.

## 8. Quality gates

Behaviour: run `dock_smoke` (23) with a save and load in the middle (after the first cast off); the second half must match the run without the save/load (same arrival times ± 0.1 s).

## 9. Out of scope

- Slots screen, thumbnails, autosave timing, .tmp/.bak safety, corrupt fallback, loading screen: 53. Main menu Continue/Load: 51. Learn progress file: 57. Settings file: 01/52.

## 10. Done when

- [x] Tests pass; the save-and-load-in-the-middle `dock_smoke` run matches.
- [x] In the game: save from the pause menu while sailing, quit to the main menu (or restart), load, and carry on with everything as it was. *(Checked headless with the World as the current scene: quick Save while sailing, pause-menu Load changes scene to a new World on the saved state, unpaused. Not played by hand.)*
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#25 Save and load (game state format)".

## Notes from the build (2026-12-08)

- **Exact layer.** `SaveGame.register(name, obj, exact := false)`: with `exact = true` the system's dict also gets an `"exact"` block, every plain script variable as JSON (`SaveVars`: decoded by the live variable's type; enums as names from the declaring script's constants; ints beyond 2^53, inf and nan as text; vectors as arrays; Arrays/Dictionaries through `JSON.from_native`; a `RandomNumberGenerator` as seed and state text). That is what makes a load bit-exact (the old in-memory `SimSnapshot` copied the same variables). Never copied: `paused`, `start_set`, `visuals`, `visuals_on`. Exact systems: clock, wind, weather, squalls, physics, controls, motor, anchor, autopilot, grounding, hull, contact.
- **Enums.** Older `to_dict()`s write enum ints (controls, motor, anchor, autopilot); `SaveGame` turns every top-level key that names one of the system's enum variables (`state`, or `turn` for `_turn`) into its name on capture and back on apply (`SaveVars.enums_to_names/names_to_enums`), so those files stayed untouched. New `from_dict`s accept both (`SaveVars.enum_index`).
- **Added to_dict/from_dict:** `Grounding`, `TrackRecorder`, `DockingSequence` (state, berth, occupied berths, its timers and its zones', gates' and mooring pickup's suppression state; a DOCKED load puts the boat at the berth asleep and emits `Events.docked` without opening the trade screen; a MOORED load rehangs the pendant and sets `NavLights.moored`), `Tow` (`dismasted`, `docked_id`), `HullContact`, and `WavesState` (the static `Waves` sea state).
- **Registry.** The spec's order plus two at the end: `tow`, `contact` (hull contact episode; its held contact directions name shapes and are not saved). AI boats (36) go after these. `SaveGame.system(name)` and `registered()` for tests.
- **World.** `Game.pending_load`: `World._enter_tree` sets the Clock from it (so ticket 80's start time never applies to a load); `_ready` takes the save's region, seed and mode, builds a new game, registers every system and calls `SaveGame.apply` (which ends with `World.after_load()`: visuals snapped, sky, camera). `World.passage` (null) is where ticket 55 puts its Passage; `SaveRules` reads its `active`.
- **SaveRules extras:** anchoring = auto-sail on in ANCHORING or RAISE, or the anchor DROPPING or RAISING; sails = `BoatControls.is_handling_sails()` (main HOISTING, LOWERING or REEFING, or the jib furl moving) or auto-sail in HOIST.
- **Quick slot.** `QuickSave` (world/save/quick_save.gd) registers pause-menu Save (20) and Load (21) in Cruise; Save closes the menu with "Game saved"; Load is greyed with `SaveGame.error_text` ("No saved game", "Made with an older build", ...). Load sets `Game.pending_load` and changes to `res://world/world.tscn`.
- **Quality gate.** New scenario `dock_smoke_save` (script `dock_smoke_save.gd`, `dock_smoke.gd` with `save_load = true`): right after the Palm Cay cast off it writes the save to a file, frees the World, loads the file into a new World and carries on. Target `save_load_gap` (metrics.py) compares its later markers with `dock_smoke`'s; run both together: `tools/quality.sh dock_smoke dock_smoke_save`. Result: 0.0 s (every marker identical). No baseline exists for `dock_smoke_save` (none needed to pass).
- **Tests.** `test_save_game` (≈100 s, in the autopilot shard): exact continuation (every 0.1 s row identical over 10 min), file round trip, economy, docked, anchored, moored, versions, fixtures, enum names, registry order. The fixtures in `tests/fixtures/saves/` are regenerated by the test when deleted; delete and rerun after a `SAVE_VERSION` bump.
- **For later tickets.** 51/53: `SaveGame.read(path)` then `Game.pending_load = d` and change to the World scene; `SaveGame.error_text(d["error"])` for a greyed slot; `SaveRules.can_save(world)` for autosave; replace `QuickSave` (unregister `save`/`load` or re-register the ids). 36, 60: `SaveGame.register(&"ai_boats" / &"systems", obj)` in `World._register_saves` (systems after hull per ticket 60: insert it there). 55: set `World.passage`.

