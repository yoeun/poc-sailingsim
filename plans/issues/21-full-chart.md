# 21 Full chart, destinations, wind lines and objective pill

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

Holding View (or pressing G) opens a full-screen nautical chart of the whole region. The player moves a cursor that snaps to docks, anchorages and marks, presses A to set a destination, and sees bearing, distance and ETA. Auto-sail then sails there; when hand sailing, a course line and the objective pill under the compass guide the player. The chart can show wind lines so the player can see where the wind is lighter behind islands.

## 2. Depends on

- 20: `ChartView`, `ChartData`, `ChartBaseBaker`, `TrackRecorder`, symbols.
- 10: `InputRouter` CHART context: `chart_open` (View hold 0.4 s, G), `chart_stick()`, `chart_zoom()` (R2 − L2), commands `chart_select` (A), `passage` (X), `chart_tools` (Y), `passage_factor_up/down` (D-pad), `chart_close` (B or View). `boat_input_active()` is false while CHART is active, so the helm, sheets and throttle hold their last values. Keyboard/mouse equivalents from the ticket 10 table.
- 08: `Autopilot.set_destination(p, kind, id)`, `clear_destination()`, `destination`, `destination_kind`, `destination_id`, `enabled`.
- 03: `Wind.main.velocity_at(p)`.
- 11: HUD frame, `slot_objective`, compass tape.
- 54: `RegionData.magnetic_variation_deg` (tropical −12, i.e. 12° W), docks, anchorages, marks.
- 01: `Clock` (`game_time`, `day_rate`, `time_of_day()`).

## 3. Files

- `ui/chart/full_chart.tscn`, `ui/chart/full_chart.gd` (CanvasLayer above the HUD: `ChartView` full screen, cursor, info panel, chips row)
- `ui/chart/wind_lines.gd` (an overlay Callable for `ChartView`)
- `ui/chart/course_line.gd` (overlay: line from the boat to the destination)
- `ui/hud/objective_pill.gd`, `.tscn` (in `slot_objective`)
- `sim/nav_util.gd` (class `NavUtil`: bearings, magnetic conversion, ETA)
- `ui/hud/compass_tape.gd` (ticket 11's tape: switch to magnetic headings with an "M" suffix)
- `tests/test_nav_util.gd`, `tests/test_full_chart.gd`

## 4. Interfaces

```gdscript
class_name NavUtil extends RefCounted
static func bearing_true_deg(from: Vector2, to: Vector2) -> float     # 0..360, 0 = north (−Z), 90 = east (+X)
static func to_magnetic_deg(true_deg: float) -> float                  # magnetic = true − variation (variation W is negative): tropical 254°T → 266°M
static func distance_nm(a: Vector2, b: Vector2) -> float               # metres / 1852
static func vmg_to(pos: Vector2, vel: Vector2, dest: Vector2) -> float # m/s toward the destination
static func eta_real_s(dist_m: float, vmg: float) -> float             # INF when vmg < 0.1 m/s
static func eta_game_time(eta_real_s: float) -> float                  # Clock.game_time + eta_real_s × Clock.day_rate
static func format_clock(game_time: float) -> String                   # "15:40", or "Day 3, 15:40" if not today
```

```gdscript
# ui/chart/full_chart.gd
signal opened()
signal closed()
var is_open: bool
var cursor_world: Vector2
var hovered: Dictionary          # the snapped symbol from ChartData.symbols, or {} for a free point
var chips_row: HBoxContainer     # bottom centre; ticket 55 fills it with ×2 ×4 ×8 ×16 chips
func open() -> void
func close() -> void
```

## 5. Behaviour

**Opening and closing.** `chart_open` opens it (View held 0.4 s, or G). It covers the full screen (1280 × 800) above the HUD; the HUD's objective pill, clock and weather pills stay visible on top (the chart reserves the top 70 px for them). Request the CHART context on open and release it on close. B or View closes. Both clocks keep running and the boat keeps its last control values or auto-sail (spec I19). Opening is instant; the base atlas is already baked.

**View.** North-up always. On open: centred on the boat at 4 m/px (the whole 8 km region is 10 m/px). Zoom: `chart_zoom()` changes `m_per_px` exponentially at ×2 per second at full trigger, clamped from 0.375 m/px (150 m from the centre to the top edge) to the region-fit value (`max(size.x / 1280, size.y / 800)`); zoom keeps the cursor's world point fixed on screen. Mouse wheel zooms by ×1.25 per notch around the mouse.

**Cursor.** A 28 px crosshair ring #1f2d3d with a white outline. The left stick moves it at 420 px/s × stick (with the router's dead zone); within 80 px of a screen edge the view pans instead, at up to 600 px/s, so pushing the stick against the edge pans. The mouse moves the cursor directly; dragging with the right mouse button pans. Snapping (spec I17): if a dock, anchorage or mark symbol is within 30 px of the cursor, the cursor jumps onto the nearest one and a label shows its name (docks: the island's name plus "dock"; anchorages: the anchorage's name; marks: kind and number, e.g. "Red nun 4", "Lighthouse"). Moving the stick more than 36 px away releases the snap.

**Selecting (A / left click).**
- On a dock: `autopilot.set_destination(dock approach point, &"dock", dock.id)`; on an anchorage: `(centre, &"anchorage", id)`; on a mark: `(p, &"mark", id)`; elsewhere: `(cursor_world, &"point")`. On land, refuse with a short shake of the cursor and "That's land" (info).
- A on the current destination clears it (`clear_destination()`).
- `Autopilot` is the one owner of the destination whether auto-sail is on or off; when auto-sail is off it only drives the course line and the objective pill.
- Message on set: "Destination: Palm Cay dock" (info).

**Info panel** (bottom-left, 300 px wide, dark translucent #10202ccc, white text 15 px): for the destination (or the cursor point when there is no destination): name, "Bearing 266°M", "Distance 1.8 nm", "ETA 14 min · 15:40" where the real minutes are `ceil(eta_real_s / 60)` at the current VMG toward the destination (`NavUtil.vmg_to` with the boat's velocity over ground) and the clock time is the game time of arrival; "ETA —" when VMG < 0.1 m/s. Also the boat's SOG and COG (°M).

**Wind lines.** `chart_tools` (Y) toggles them until ticket 38 replaces Y with the tool wheel (38 adds "Wind lines" as a wheel entry). Default on. On a 70 px screen grid covering the view, each cell draws a short arrow along `Wind.main.velocity_at(p)` from the cell centre: length 10–30 px (scaled from 0 to 25 kn), 1.5 px #2b4a6a at opacity 0.45, a 5 px arrowhead downwind. Gusts and shadows show because `velocity_at` includes them (ticket 22). Recompute positions every 0.5 s and when the view changes.

**Course line** (overlay on the full chart and the depth chart from 20): a 2 px dashed purple #7a4fd0 line from the boat to the destination, with the destination drawn as a purple chevron badge (the HUD's destination icon).

**Objective pill** (HUD `slot_objective`, under the compass tape): shown while a destination is set: purple chevron icon, destination name, distance ("Palm Cay · 1.8 nm", one decimal; under 0.2 nm in metres, "340 m"), and the ETA in real minutes ("14 min"). Hidden with no destination. Context banners (docking, anchoring, lessons) from later tickets replace it while they show.

**Magnetic headings** (spec I17): the compass tape (ticket 11), the info panel, and all bearing text show magnetic degrees with "M" ("266°M"); there is no deviation. Physics and code stay in true radians; convert only for display.

**Passage chips row** (bottom centre, empty here): ticket 55 fills it. `passage` (X) does nothing until 55.

**Learn mode:** the chart works the same, except no destinations for auto-sail exist in Learn (auto-sail is off there); A sets a course line only.

## 6. Steps

1. `NavUtil` with tests.
2. Full chart scene: open/close, context, zoom, pan, cursor, snapping.
3. Select, destinations, course line, info panel.
4. Wind lines overlay. Objective pill. Compass tape to magnetic.
5. Quality scenario.

## 7. Tests

- `test_nav_util.gd`: bearing from (0, 0) to (0, −100) is 0°, to (100, 0) is 90°; `to_magnetic_deg(254)` with variation −12 → 266; `distance_nm` 1852 m → 1.0; VMG straight at the target at 3 m/s → 3.0, perpendicular → 0; ETA 1852 m at 2.058 m/s (4 kn) → 900 s real; at `day_rate` 12 the game arrival is `game_time + 10,800 s` (3 game hours); at `day_rate` 24 it is `+ 21,600 s` (spec: formulas run at both rates).
- `test_full_chart.gd` (scene, headless where possible): open → context CHART and `boat_input_active()` false; close → SAILING. Cursor within 25 px of a dock symbol snaps to it; at 40 px it does not. A on a dock calls `set_destination` with kind `dock` and the dock id; A again clears it. A on a land point is refused. Zoom clamps at 0.375 m/px and at the region-fit value. While open, `Clock.game_time` keeps advancing.
- Objective pill text: destination 3,334 m away → "1.8 nm"; 300 m away → "300 m".

## 8. Quality gates

Extend the `charts` render scenario from 20 with stills `full_chart_region` (the full chart at region fit, wind lines on, destination Palm Cay set) and `full_chart_zoom` (zoomed to 1 m/px at Blue Lagoon's pass, cursor snapped to a mark). Rubric lines "Chart" (as in 20, plus: wind lines faint and readable, cursor and labels clear, nothing overlaps the info panel) and "HUD" (objective pill matches the reference `plans/issues/ref/hud_v3_sailing.png` placement under the compass tape).

## 9. Out of scope

- Passage mode and its chips: 55. Plotting tools and the Y tool wheel: 38. Wind shadows themselves: 22. Tide arrows: 39. Docking zone handling: 23.

## 10. Done when

- [x] Tests and the quality gate pass.
- [x] In the game: hold View, move to Palm Cay's dock, press A, close the chart; auto-sail heads there, the objective pill shows the distance and ETA, and the compass reads magnetic.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#21 Full chart, destinations, wind lines and objective pill".

## Build notes (2026-12-07)

- Layering: the chart's CanvasLayer is layer 9, just **under** the HUD (10), not above it; while it is open `Hud.chart_open` hides every HUD box except the top strip and the top-right pills (compass, mode chip, events, shelter banner, objective pill, clock, weather, gust), so those stay on top as section 5 asks. The chart draws a dark band over its top 70 px behind them, and the cursor stays below it (and 80 px in from every edge, where the stick pans instead).
- The compass tape stays visible over the chart (magnetic, with a small "M" at its right end); the HUD's `TOP_STRIP` now includes `objective`.
- Interfaces added: `FullChart.stick_move(stick, dt)`, `set_cursor_px(q)`, `zoom_at(q, factor)`, `pan_px(px)`, `region_fit_m_per_px()`, `target()`, `select()`, `hover_name()`, `info_lines()`, static `dock_target(id, fallback)` (the dock's `approach_point`, or 30 m off the T-head when the islands were not built); `wind_lines: WindLines` (`enabled`, `arrows(view)`), `course_line: CourseLine` (`autopilot`); `World.full_chart`. `NavUtil` also has `variation_deg()`, `magnetic_text(true_rad)` ("266°M"), `format_distance(m)`, `eta_minutes(eta)`, `place_name(kind, id, with_dock)` and `mark_name(kind, label)`.
- Region-fit uses the chart's own size (1280 x 800 in play), so the 8 km region is 10 m/px.
- Objective pill: the name on the first line, "1.8 nm · 14 min" under it (the reference mockup's layout); the ETA part is left out while the VMG toward the destination is under 0.1 m/s. On the round depth chart a destination outside the circle puts its badge on the ring (clear of the depth number).
- Selecting a dock / anchorage / mark sets kind `dock` / `anchorage` / `mark`; a mark of kind ANCHORAGE whose label is not an anchorage id counts as a mark. Only free points are checked for land (dock approach points and anchorages are water by construction).
- Quality: the tropical region has no marks until ticket 66, so `full_chart_zoom` snaps the cursor to Blue Lagoon's anchorage (centred on it at 1 m/px) instead of a mark. The `charts` scenario sets Palm Cay's dock as destination from the start, so its HUD stills now show the objective pill and course line. New stills use camera `chart` (no horizon check). Gate passed: judge Chart 3, HUD 4. The scenario still has no baseline: it needs Yoeun's `--accept`.
- "In the game" was checked through the scenario (destination, pill, course line, magnetic tape, chart stills) and the scene tests, not by hand with a controller.
