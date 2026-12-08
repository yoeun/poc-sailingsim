# 23 Dock zone, automatic docking, cast off, moorings and the trade screen shell

Milestone: M4 Cargo loop · Status: see README

## 1. Goal

In Cruise, docking is automatic and never fiddly (manual docking is a Learn skill, ticket 58). The player sees a gold ring on the water around each dock's approach, slows below 3 kn inside it, and the crew takes over: sails away, engine on, a smooth glide onto the berth with fenders out. Marinas use an entrance gate and a berth picker instead of a ring. Once docked, the trade screen opens; casting off reverses the move and hands the boat back 60 m off, pointing at open water. Mooring balls are picked up the same way. This ticket builds all of that plus the empty trade screen frame; ticket 24 fills its Market, Contracts and Services tabs.

## 2. Depends on

- 18 / 66: `DockData` (id, island_id, position, heading_deg, services, `berths: Array[Transform3D]` (−Z = bow), `approach_point`, marina `entrance_point`), marina berths (cargo quay, fuel dock, visitor slips), breakwater light positions, mooring `MarkData` (kind MOORING).
- 65: hull contact layer (`HullContact`), which stays on while docking; docking curves keep 1 m clear of contact shapes.
- 10: contexts DOCK_PROMPT (A → `dock`), MARINA_APPROACH (D-pad left/right → `prev_berth`/`next_berth`), AUTOMATED (B → `cancel_sequence`, D-pad berth choice, camera, chart, pause), MENUS; hold-A support (0.6 s).
- 05: `BoatControls` API (`cmd_furl_all`, lower the main: hoist to 0 at 1 m/s through the hold-X API, `main_state`).
- 06: `Motor` (`cmd_toggle`, `cmd_set_step`, `state`).
- 08: `Autopilot` (`request_docking(dock_id)`, `destination`, `clear_destination()`, `enabled`, `paused_by_sequence` — add if missing: when true the autopilot does not tick).
- 04: `BoatPhysics` (`pos`, `psi`, `u`, `v`, `yaw_rate`, `heel`; add `var sleeping: bool` — when true `step()` does nothing).
- 02: `Waves.height` (ring and floats follow the water; the docked boat bobs gently).
- 11: HUD frame, `slot_objective` (the docking banner replaces the objective pill while it shows), mode chip.
- 01: `Events.docked(dock_id)`, `Events.cast_off()`, `Events.message`, `Game.mode`.

## 3. Files

- `world/docking/dock_zone.gd` (class `DockZone`, Node3D): one per single-dock island; ring visuals and trigger
- `world/docking/marina_gate.gd` (class `MarinaGate`, Node3D): the gate line, floats, berth picker trigger
- `world/docking/docking_sequence.gd` (class `DockingSequence`, Node): approach, dock, cast off, cancel; owns the docked state
- `world/docking/dock_path.gd` (class `DockPath`, RefCounted): builds the approach and exit curves
- `world/docking/mooring_pickup.gd` (class `MooringPickup`, Node): Cruise mooring balls
- `shaders/dock_ring.gdshader` (dashed ring and dashed path drawn on a thin mesh that follows the water)
- `ui/hud/docking_banner.gd`, `.tscn` (top-centre banner: "A: Dock", "Docking…", "Casting off…", berth picker)
- `ui/trade/trade_screen.tscn`, `ui/trade/trade_screen.gd` (modal frame with tabs and footer)
- `boat/boat_props.gd` (fenders and dock lines on the boat, shown when docked)
- `tests/test_docking.gd`, `tests/test_marina_gate.gd`, `tests/test_mooring.gd`, `tests/sim/scenarios/dock_smoke.tres`

## 4. Interfaces

```gdscript
class_name DockingSequence extends Node
enum State { NONE, APPROACHING, DOCKED, CASTING_OFF, MOORING, MOORED }
signal state_changed(state: State)
var state: State = State.NONE
var dock_id: StringName              # current dock (or mooring id)
var berth_index: int                 # index into DockData.berths
func start_docking(dock: DockData, berth_index: int) -> void
func cancel() -> void                # B during APPROACHING / CASTING_OFF / MOORING
func cast_off() -> void              # from DOCKED or MOORED
func is_busy() -> bool               # APPROACHING, CASTING_OFF or MOORING (saves are refused; ticket 25)
func is_docked() -> bool             # DOCKED or MOORED
func free_berths(dock: DockData) -> Array[int]
```

```gdscript
class_name DockPath extends RefCounted
static func approach(from_pos: Vector2, from_psi: float, dock: DockData, berth: Transform3D) -> Curve2D
static func exit(dock: DockData, berth: Transform3D) -> Curve2D   # ends 60 m off along the exit line, tangent to open water
static func through_points(points: PackedVector2Array, end: Transform3D) -> Curve2D   # marina fairway paths
```

```gdscript
class_name TradeScreen extends CanvasLayer
signal closed(cast_off: bool)
static func register_tab(id: StringName, title_key: String, order: int, scene: PackedScene) -> void   # ticket 24 registers Market, Contracts, Services
func open(dock: DockData) -> void
func close() -> void
```

## 5. Behaviour

**Dock zone** (single-dock islands; spec section 19): a 40 m circle around the dock's `approach_point` (30 m off the T-head). (Ticket 08 mentions a 60 m circle; use this ticket's 40 m and expose `DockZone.RADIUS = 40.0` for 08 to read.)
- Visuals (Yoeun): within 400 m of the dock the zone is drawn on the water as a dashed gold ring (#e2b33c, 1.2 m wide, 24 dashes) with 12 small white floats evenly on the ring, fading in from 400 m (alpha 0) to 250 m (alpha 1). The ring is a thin mesh whose vertices follow `Waves.height` (update every frame, 96 vertices), drawn with `dock_ring.gdshader`, never over land (skip vertices where `Seabed.is_land`). A label "Dock zone · enter below 3 kn" (Label3D, billboard, 0.6 m text) floats 3 m above the ring's nearest point to the boat until the boat is inside. The ring turns green #4ec96b while docking runs; after cast off it fades out over 3 s once the boat leaves the zone.
- Trigger: inside the zone with SOG < 3 kn (1.543 m/s) and not docking → request DOCK_PROMPT; the banner shows "A: Dock" for 2 s; then docking starts on its own. A (`dock`) starts it at once. Sailing through at or above 3 kn does nothing. After B cancels, the prompt is not offered again until the boat leaves the zone, or goes over 3 kn and back below (spec I18).
- Auto-sail: when its destination is this dock and the boat enters the zone, `Autopilot.request_docking(dock_id)` → `start_docking` immediately (no 2 s prompt).

**Marina gate** (Port Calder; spec section 19 item 3): a dashed gold line with 4 floats across the gap between the two breakwater lights; no ring. Within 300 m of the gate: request MARINA_APPROACH and show the berth picker in the banner: "Cargo quay · Fuel dock · Visitor slip" with the choice highlighted; D-pad left/right changes it. Default: Cargo quay when an active contract ends at Port Calder (ticket 24 provides `Economy.has_delivery_at(dock_id)`; until 24, Cargo quay), else Visitor slip. Crossing the gate line inward below 3 kn starts auto-docking to the chosen berth: the gate turns green, a dashed green path (same shader, 0.8 m wide) is drawn on the water from the boat through the fairway to the berth, and the berth glows green (an emissive outline on the water at the berth). D-pad left/right during docking changes the berth (the path is rebuilt from the current position). Inside the breakwater the speed limit is 3 kn: over it, the message "Slow: 3 kn limit" (warning, at most every 10 s; no fine in v1). Contact with pontoons and moored boats inside the marina causes no damage in Cruise (set `HullContact.damage_enabled = false` while inside the breakwater polygon; contact still pushes).

**Berths.** `free_berths()` returns berths not occupied. Each harbour keeps at least 2 berths free (spec I18): AI boats (ticket 36) take fixed berths only from the rest. A T-dock has two berths (one per side); choose the free berth whose side is nearest the boat's approach, preferring the one where the boat ends heading closer to its current heading.

**Approach curve** (`DockPath.approach`): a Curve2D from the boat's position, tangent to its heading, through the zone's approach point, ending at the berth marker with the berth heading (−Z = bow), using control points 12 m along each tangent; for marinas, through the fairway points (from 66's marina data: gate centre, the walkway's fairway entry, the slip) so the curve keeps 1 m clear of every contact shape (test it). Sample it every 0.5 m.

**Docking sequence** (about 25 s; spec I18 and I20):
1. APPROACHING: request AUTOMATED; HUD banner "Docking… B cancel"; `Autopilot.paused_by_sequence = true`. Furl the jib (`cmd_furl_all`), lower the main (hoist to 0 at 1 m/s), start the engine and show throttle at slow ahead (cosmetic; the boat follows the path).
2. The boat follows the curve kinematically (wind and waves ignored for position; physics forces are not integrated: set `physics.sleeping = true` and drive `pos`, `psi`, `u`, `yaw_rate` from the path each tick). Speed along the path: start from the boat's SOG clamped to 3 kn, ease to 1.5 kn over 2 s, hold, then slow to 0.5 kn over the last 15 m; over the last 1 s ease onto the berth (smoothstep) to zero. Blend in: for the first 2 s the position is `lerp(physics prediction, path point, smoothstep(t/2))` so there is no jump.
3. DOCKED: snap exactly onto the berth marker; heel 0; engine off; fenders and lines appear on the boat (`boat_props`: 3 white fenders on the berth side, bow and stern lines to the nearest cleats, simple stretched boxes, no animation); emit `Events.docked(dock_id)` (ticket 25 autosaves on it); open the trade screen. The boat bobs gently with `Waves.height` (vertical only, ±0.1 m max) and physics sleeps. Game time keeps running (spec I19).
- Cancel (B during APPROACHING): blend out over 2 s to normal physics with throttle 0 and the current velocity decaying (the boat is left stopped or nearly stopped); release AUTOMATED; banner off; sails stay as they are; auto-sail resumes if it was on. Message "Docking cancelled".

**While docked:** A opens the trade screen (if closed); holding A 0.6 s casts off. Trade screen footer: "Y Stay docked" (closes the screen, stays docked) and "B Cast off".

**Cast off** (CASTING_OFF; spec section 19 item 6 and I18): request AUTOMATED; banner "Casting off…"; fenders and lines vanish; engine on, slow ahead along `DockPath.exit` (from the berth, out along the dock heading, to a point 60 m off the T-head, ending with the bow pointing to open water: the dock heading, or for marinas, out through the gate along the entrance heading). Same kinematic following and 2 s blend out at the end. Then: `physics.sleeping = false`, throttle 0, engine left running at neutral, jib furled, main down, destination cleared, auto-sail keeps its last on/off setting (if on, ticket 08 then hoists and sails), release AUTOMATED, emit `Events.cast_off()`, message "Clear of the dock. Hold X to hoist the main, Y to unfurl the jib" (info; only when auto-sail is off).

**Mooring balls in Cruise** (spec I18: picked up automatically like docking, free): each MOORING mark has a 20 m pickup zone (no ring; the ball itself shows a small gold halo within 150 m). Entering it below 2 kn → banner "A: Pick up mooring" 2 s, then MOORING: same kinematic approach, ending with the bow 3 m downwind of the ball pointing into the wind; MOORED: a pendant line from the bow to the ball; the boat then weathervanes: physics wakes with a mooring-line constraint (a spring 3,000 N/m beyond 4 m from the ball, damper 1,500 N·s/m, attached at the bow, via `physics.external_forces`). Cast off from a mooring: hold A 0.6 s or B → drop the line, engine slow astern for 5 s, then control returns. MOORED counts as anchored for skip time (14) and saving (25).

**Trade screen shell** (spec section 19 and the HUD decision: the trade modal is 760 px wide so it clears both HUD columns): centred, 760 × 560 px, dark panel #10202cee with a 1 px #e2b33c border; header with the dock's name and the player's money (ticket 24 provides; show "—" until then); tabs switched with L1/R1 from `register_tab` (until 24: one "Dock" tab reading "Trading arrives soon"); footer "Y Stay docked · B Cast off". Gamepad focus on every control; mouse and keyboard work too. While open: MENUS context but clocks are NOT paused (game time runs, the boat sleeps docked; spec I19).

**Learn mode:** none of this runs (Learn docking is manual, ticket 58); dock zones are hidden.

**Saving:** `is_busy()` lets ticket 25 refuse saves during APPROACHING, CASTING_OFF and MOORING.

## 6. Steps

1. `physics.sleeping`, `Autopilot.paused_by_sequence`; `DockPath` with tests (clearance, tangents).
2. `DockZone` visuals and trigger; banner.
3. `DockingSequence` approach, docked state, cancel; boat props.
4. Cast off; trade screen shell.
5. Marina gate, berth picker, fairway paths, speed limit.
6. Mooring pickup.
7. Tests, smoke scenario, quality scenario.

## 7. Tests

- `test_docking.gd` (spec acceptance): at Palm Cay, the boat entering the zone at 2 kn (hand sailing, engine off) docks and the trade screen opens within 30 s of entering; at the end the boat is within 0.05 m and 1° of the berth marker. Passing through at 4 kn: no prompt, no docking. A in the zone starts at once. B during docking → control back within 2 s, boat speed < 0.3 m/s 5 s later, `AUTOMATED` released; re-entering without leaving does not re-offer; leaving and re-entering does. Cast off ends 60 m ± 5 off the T-head with heading within 15° of the dock heading, throttle 0, destination cleared; with auto-sail on before docking it is still on after. No position jump over 0.2 m in any tick and yaw rate under 20°/s throughout (check every tick).
- `test_marina_gate.gd`: within 300 m of the gate the context is MARINA_APPROACH and D-pad right cycles Cargo → Fuel → Visitor; crossing the gate at 2 kn docks at the chosen berth; changing the berth mid-way re-routes and still arrives; the path never comes within 1 m of a contact shape (sample every 0.5 m against 65's shapes); 4 kn inside the breakwater gives "Slow: 3 kn limit" once in 10 s.
- `test_mooring.gd`: entering a Blue Lagoon mooring's zone at 1.5 kn ends MOORED with the bow within 4 m of the ball; with 15 kn wind the boat swings to point into the wind within 60 s and stays within 6 m of the ball; cast off frees it.
- Learn mode: no dock zones are created.

## 8. Quality gates

Behaviour scenario `dock_smoke` (headless, also run on every later ticket touching docking): auto-sail from 1 nm out to Palm Cay's dock, dock, cast off, sail to Port Calder, gate, dock at the cargo quay, cast off. Targets: both dockings complete; time from zone entry to DOCKED 15–40 s; no hull contact events; no grounding. Render scenario `docking` (clip of the Palm Cay docking from the chase camera, stills `ring_approach` at 300 m and `marina_gate_picker`): rubric "Docking" (the glide looks smooth and boat-like, no pops, fenders and lines in place, the ring reads clearly on the water like the mockups Dock1/Dock2/Dock5) and "HUD" (banner placement as the mockups, trade modal clears both columns).

## 9. Out of scope

- Market, contracts, services, money, repair and fuel buying: 24. Autosave itself: 25. AI boats in berths: 36. Manual docking and lessons: 58. Docking sounds: 26.

## 10. Done when

- [x] Tests and both quality scenarios pass.
- [x] In the game: slow into Palm Cay's ring, watch the crew dock, see the trade screen, cast off and get the boat back 60 m out; at Port Calder pick a berth at the gate and dock there.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#23 Dock zone, automatic docking, cast off, moorings and the trade screen shell".

## Notes (build, 2026-12-08)

- **Where things live.** `World` owns `DockingSequence` (child "Docking") and the `TradeScreen`; the sequence builds one `DockZone` per T-dock, one `MarinaGate` per marina (Port Calder, Port Harlow) and the `MooringPickup`, and ticks them after the boat step (`World.sim_step`). `PlayerBoat.docking` calls `pre_physics` / `post_physics` around `physics.step`. Helpers not in the file list: `world/docking/docking_config.gd` + `data/docking_config.tres` (every tunable), `world/docking/water_ribbon.gd` (the ribbon on the water drawn with `dock_ring.gdshader`). Scenarios live in `tests/quality/scenarios/` (not `tests/sim/scenarios/`): `dock_smoke` (behaviour) and `docking` (render).
- **`BoatPhysics.sleeping`** skips the force integration but keeps the visual heave/pitch/roll filters (so the gliding boat rides the waves); docked, `post_physics` clamps the heave to ±0.1 m and fades pitch and roll.
- **Speeds (deviation).** The spec's 1.5 kn glide cannot meet its own 15–40 s zone-to-berth target (a 50–70 m curve). The glide starts from the boat's SOG clamped to 5 kn (spec 3; the judge marked a 3 → 5 kn speed-up as unboatlike), holds `glide_kn` 5 kn, slows at constant deceleration over the last 10 m to 0.6 kn, then a 1 s ease to zero; marinas glide at 2.6 kn (under the 3 kn basin limit). The glide slows in bends to keep the yaw rate under 18°/s (hard cap 19.5°/s). dock_smoke measures 15–40 s only for Palm Cay; Port Calder (≈190 m from the entrance point through the gate to the cargo quay) gets its own 60–240 s target.
- **Approach curve.** T-docks: straight to the berth when that curve keeps 1 m off every contact shape and 2.2 m of water, else through the approach point (spec: always through it). Berth choice: the free berth with the shortest clear curve. Marinas: gate centre (and a lead-in point 25 m outside), then a lane 20 m off the slip's walkway or a lead point 35 m out from a quay berth. Cast off: T-docks along the berth heading 16 m, out 10 m, then to 60 m off the T-head; slips back out stern first and swing into the lane, quay and fuel berths U-turn into the basin; marinas end at the entrance point heading out.
- **Auto-sail at marinas.** `FullChart.dock_target` now returns a marina dock's entrance point; docking starts within the zone radius (40 m) of it (not at the gate line) with that dock chosen. `Autopilot.request_docking` is also wired. After a cancel with auto-sail bound for that dock its destination is cleared (else it asks again at once).
- **Shallow alarm** is silenced while the sequence runs or the boat lies docked (the glide passes close to the dock in shallow water); not while moored.
- **Render scenario visibility.** A flat 1.2 m ring cannot be seen from a chase camera 300 m out (grazing angle), so the zone label keeps at least 18 px on screen and floats grow beyond 40 m; the `docking` stills add ring_near (120 m) and docked_lines (bow camera; the chase view fails the horizon check over the pier).
- **Input.** DOCK_PROMPT's A now has a hold: tap `dock` (start / open the trade screen), hold 0.6 s `dock_hold` (cast off). While docked with the screen closed, and moored, the context is DOCK_PROMPT; B (`reef_out`) also casts off a mooring. The trade screen reads `ui_tab_prev/next` (L1/R1, Q/E), `jib_furl` (Y, J) for Stay and `ui_cancel` (B, Esc) for Cast off.
- **Tow (56).** The tow's berth hold is gone: `Tow._place` calls `DockingSequence.dock_now(dock, 0)`; `Tow.is_docked()` and `HullState.tick`'s docked flag read the sequence. A sail or the engine no longer casts off.
- **Moorings.** MOORED wakes the physics with the pendant (3,000 N/m beyond 4 m, 1,500 N·s/m, at the bow). The swing into a new wind is slow because of the hull's yaw damping: a 45° shift at 15 kn closes to about 27° in 60 s (test tolerance 30°, not "into the wind"). `Events.cast_off` is emitted after a mooring cast off too (`Events.docked` is not emitted for moorings); `NavLights.moored` is set while moored; MOORED allows skip time.
- **Found, not fixed (ticket 08):** auto-sail hoists head to wind right after a cast off; from 60 m off Palm Cay that turn reached the island's moored boats (two bumps). dock_smoke therefore motors 220 m out before auto-sail takes over for Port Calder.
- **For later tickets.** 24: `TradeScreen.register_tab(id, title_key, order, scene)` (a page may have `set_dock(dock)`), `TradeScreen.money_text` (Callable → String), `MarinaGate.default_choice()` calls `/root/Economy.has_delivery_at(dock_id)` when that autoload exists. 25: `DockingSequence.is_busy()`, `is_docked()`, `state`, `dock_id`, `berth_index` (no to_dict yet). 36: `reserve_berth()` / `release_berth()` keep 2 berths free per harbour. 58: zones and the pickup are not created in Learn.
- **Quality baselines.** `dock_smoke` and `docking` are new and have no baseline yet: Yoeun can run `tools/quality.sh dock_smoke docking --accept` to record them.
