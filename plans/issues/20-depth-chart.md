# 20 Chart renderer, round depth chart and shallow alarms

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

One chart renderer draws a nautical chart of the region from region data only: depth bands, contour lines, soundings, land, reefs, marks, anchorages, docks and names. This ticket builds that renderer and its first user, the round depth chart at the bottom of the HUD's left column (the "minimap"), with the depth number under the keel and the two shallow-water alarms. The full chart (ticket 21) and the anchoring view reuse the same renderer at other zoom levels, so a shoal always shows at the same place everywhere.

## 2. Depends on

- 54: `Seabed` (depth image, bottom image, `region`), `RegionData` (islands, docks, anchorages, marks, `px_m` 5.0, `size_m`, `magnetic_variation_deg`).
- 11: HUD frame, `slot_depth_chart` (200 px; the left column widens to 200 px at this row), event bar, `Events.message`.
- 09: `CameraRig.view_mode` (BOAT_UP / NORTH_UP) and `view_mode_changed`.
- 07: `Anchor` (state, anchor position, `rode_out`, swing radius), for the anchoring zoom.
- 04: `BoatPhysics` (`pos`, `psi`, `world_velocity()`).
- 01: `Settings.get_value`.

## 3. Files

- `ui/chart/chart_style.gd` (class `ChartStyle`, constants: colours, fonts, sizes)
- `ui/chart/chart_base_baker.gd` (class `ChartBaseBaker`): renders the static base layer once per region load into a texture atlas
- `shaders/chart_base.gdshader` (depth bands, land, contours, reef and rock crosses, run once in the baker's SubViewport)
- `ui/chart/chart_data.gd` (class `ChartData`, RefCounted): soundings levels, symbol list, island labels, built once per region load
- `ui/chart/chart_view.gd` (class `ChartView`, Control): draws the base texture and live layers for a given centre, scale and rotation
- `ui/chart/chart_symbols.gd` (draw functions for each mark kind, anchorage, dock, boat icon)
- `ui/chart/track_recorder.gd` (class `TrackRecorder`, RefCounted)
- `ui/hud/depth_chart.gd`, `ui/hud/depth_chart.tscn` (the round 200 px chart in `slot_depth_chart`)
- `ui/hud/shallow_alarm.gd` (class `ShallowAlarm`, RefCounted)
- `tests/test_chart_data.gd`, `tests/test_shallow_alarm.gd`, `tests/test_track.gd`
- `tests/quality/scenarios/charts.tres` (render scenario, see Quality gates)

## 4. Interfaces

```gdscript
class_name ChartBaseBaker extends RefCounted
const ATLAS_M_PER_PX := 4.0                       # spec M10: 8 km → 2,000 × 2,000
static func bake(region: RegionData, host: Node) -> ImageTexture   # needs a rendering server; ~one frame
static var last_bake_ms: float
```

```gdscript
class_name ChartData extends RefCounted
func build(region: RegionData) -> void
# soundings: three levels; each entry { "p": Vector2, "depth": float } = shallowest water depth in that cell
var soundings_60m: Array[Dictionary]
var soundings_240m: Array[Dictionary]
var soundings_960m: Array[Dictionary]
var symbols: Array[Dictionary]      # { "kind": StringName, "p": Vector2, "label": String, "id": StringName }
var labels: Array[Dictionary]       # island names: { "text": String, "p": Vector2, "size": int }
```

```gdscript
class_name ChartView extends Control
var center: Vector2                 # world x, z at the view centre
var m_per_px: float = 4.0           # metres per screen pixel
var rotation_rad: float = 0.0       # 0 = north up; boat-up uses −psi so the bow points up
var circular: bool = false          # mask to a circle (depth chart)
var show_wind_lines: bool = false   # ticket 21 draws them
var overlays: Array[Callable] = []  # func(view: ChartView) -> void, called in _draw after the built-in live layers
func world_to_view(p: Vector2) -> Vector2
func view_to_world(q: Vector2) -> Vector2
```

```gdscript
class_name TrackRecorder extends RefCounted
const SPACING_M := 20.0
const MAX_M := 9260.0               # last 5 nm
var points: PackedVector2Array
func update(pos: Vector2) -> void   # appends when 20 m from the last point; drops the oldest beyond 5 nm of track
func clear() -> void
```

```gdscript
class_name ShallowAlarm extends RefCounted
signal changed(kind: StringName, active: bool)    # &"under_keel", &"ahead"
var under_keel_active: bool
var ahead_active: bool
func tick(physics: BoatPhysics) -> void           # call 4 times a second from world sim_step (every 15 ticks)
func depth_under_keel(physics: BoatPhysics) -> float
```

## 5. Behaviour

**Base layer (baked once per region load).** A SubViewport of 2,000 × 2,000 px (4 m per pixel for the 8 km region; size = `region.size_m / 4`) renders one full-screen quad with `chart_base.gdshader`, reading the depth image as an R16 texture (with the datum formula from 54: `depth_lat = value_cm / 100 − 10`) and the bottom image. Use charted depth (below LAT), never the live tide.
- Depth bands by charted depth: under 2 m #8cc6dc, 2–5 m #a1d1e3, 5–10 m #b5dbe8, 10–20 m #c2e0eb, over 20 m #cfe6ee.
- Land (bottom code 0): sand #f1e2b8 where the land height is under 2 m above MSL (from depth_lat < −(2 + 0.47)), vegetation #7fb27a above. Coastline: 1.5 px #5a4a30 line where land meets water.
- Contours at 2, 5, 10 and 20 m: a 1 px #5d8fa8 line (0.8 alpha) where the depth crosses the contour value between neighbouring texels (sample the depth at ±0.5 texel in x and y; draw where the band index differs). This is the shader equivalent of marching squares; it must give one continuous line along each contour.
- Coral (code 3) and rock (code 4): a small "+" cross in #3d5560 every 12 px where the bottom is coral or rock, centred on a 12 px grid.
- Read the viewport texture back once (`get_image()`), keep it as an `ImageTexture` with mipmaps (compress to BC1 on desktop with `Image.compress(Image.COMPRESS_S3TC)`; skip compression where unsupported). Free the SubViewport. Print `last_bake_ms`. Budget: under 500 ms for 8 × 8 km.

**ChartData (CPU, built at region load, no rendering).**
- Soundings: for each level (cell 60 m, 240 m, 960 m), the shallowest charted depth over 0.3 m in each cell that is not land, at the position where it occurs. `ChartView` picks the level whose cell size in pixels is closest to 60 px (`cell_m / m_per_px`), and draws only soundings inside the view. Text: italic, 11 px, #33505e, one decimal under 10 m ("4.2"), integer above ("23").
- Symbols from `region.marks` (kinds from `MarkData.Kind`), `region.anchorages` (kind `anchorage`) and `region.docks` (kind `dock`).
- Labels: each island's `display_name` at its position, 13 px bold #3a3020, 16 px for HIGH, ATOLL and MARINA.

**ChartView drawing order** (`_draw`): base texture (using `draw_set_transform` for centre, scale and rotation; texture filtering linear with mipmaps), soundings, symbols, labels (labels and text stay upright whatever the rotation), then live layers: track (1.5 px #e05a2a dots every point, 60% opacity), course line (if `overlays` from 21 add it), anchor (drop spot ⚓ symbol and swing circle 1.5 px dashed #6a3fa0, while the anchor is not UP), boat icon (a 14 × 22 px dark navy #1f2d3d hull shape with a white outline, pointing along `psi`, drawn at the boat position), then `overlays`. Symbol shapes (12–16 px): red nun = red #d33 triangle with the number; green can = green #2a2 square with the number; safe water = red/white circle; isolated danger = black circle with two dots; day beacon = small black triangle on a stick; lighthouse = magenta #c0c teardrop with a star; mooring = small white circle with a blue ring; anchorage = anchor glyph #6a3fa0; practice mark = yellow circle; breakwater light = small magenta flare; dock = dark brown "T" along the dock heading. Lights also show their characteristic in 10 px text next to the symbol when `m_per_px` < 6 (e.g. "Fl R 4s").

**Round depth chart (HUD).** `depth_chart.tscn` in `slot_depth_chart`: a `ChartView` 200 × 200 px, `circular = true` (circle mask with 1 px anti-aliased edge), no panel background, a 2 px #1f2d3d ring. Centre = boat position. Radius 400 m normally, so `m_per_px = 400 / 100 = 4.0`; 150 m (`m_per_px = 1.5`) while the anchor is not UP, centred on the anchor (or the boat while dropping). The zoom eases over 0.5 s. Rotation follows the camera: BOAT_UP → `rotation_rad = −psi` (bow up); NORTH_UP → 0. A red N badge (18 px circle #d33 with white "N") sits on the rim at north. Depth number: inside the bottom of the circle, centred 22 px above the bottom edge, white 20 px bold with a dark outline: depth under the keel, one decimal under 10 m ("3.4 m"), integer above ("23 m"); it turns amber while the ahead alarm is on and red while the under-keel alarm is on.

**Depth under the keel** = `Seabed.depth(pos) − 1.70` (still-water depth at the current tide; waves are ignored for the display). Updated 4 times a second.

**Alarms** (spec section 13 and M4; three depth rules differ on purpose: auto-sail avoids 5 m at 60 m ahead, the HUD alarm is 4 m within 150 m, passage mode uses its own rule):
- Under-keel alarm: depth under the keel below `Settings.get_value("hud", "shallow_alarm_m", 3.0)` (Settings range 1–10 m, ticket 52 adds the control). Message `"Shallow! %.1f m under the keel"`, kind alarm.
- Ahead alarm: any water shallower than 4.0 m (charted depth plus current tide, i.e. `Seabed.depth`) within 150 m ahead: sample every 10 m along the course over ground (heading when SOG < 0.5 m/s) from 10 m to 150 m, on three lines (centre and ±15 m to either side). Message `"Shallow water ahead"`, kind warning.
- Each alarm fires once when it becomes true and re-arms only after its condition has been false for 3 s (spec I16: the event bar hides on any input; the sender re-arms). Both are silent while the anchor is SET (the boat is meant to sit in shallow water there) and while docked.

**Track.** `World` owns one `TrackRecorder`, updated every physics tick. The depth chart draws it; ticket 21 reuses it. A new game or a tow clears it.

**Performance.** The depth chart redraws every frame; it must take under 0.5 ms on the Deck (draw only soundings and symbols inside the circle).

## 6. Steps

1. `ChartStyle`, `chart_base.gdshader`, `ChartBaseBaker`; render the tropical base to a PNG in a debug command to check it by eye.
2. `ChartData`; `ChartView` with base, soundings, symbols, labels, boat.
3. `TrackRecorder`, anchor layer.
4. HUD depth chart, depth number, `ShallowAlarm`.
5. Tests and the quality scenario.

## 7. Tests

- `test_chart_data.gd` (headless): with a synthetic 40 × 40 px region (5 m/px) holding a single 1.2 m shoal pixel in 30 m water, the 60 m sounding level has an entry with depth 1.2 at that pixel's centre ± 2.5 m; land pixels never produce soundings; every `region.marks` entry becomes a symbol with its label; `world_to_view(view_to_world(q)) == q` within 0.01 px for rotation 0 and 1.0 rad.
- Same place everywhere (spec acceptance): a shoal placed in the depth image shows at the same world position in the depth chart view, the full chart (a `ChartView` at 20 m/px) and the anchoring zoom (1.5 m/px): `view_to_world` of the shoal's drawn centre is within 1 atlas pixel (4 m) of the true position in all three.
- `test_shallow_alarm.gd`: `depth_override` a 3.5 m shelf starting 100 m ahead: the ahead alarm fires within 0.25 s, once; it doesn't fire again while still true; it re-arms 3 s after the boat turns away. Depth under the keel 2.9 m with the setting at 3.0 → under-keel alarm; at 3.1 → none. With the anchor SET: neither fires.
- `test_track.gd`: a boat moving 1,000 m in a straight line leaves 50 points ± 1; after 12 km only the last 9,260 m (± 20 m) are kept.

## 8. Quality gates

New render scenario `charts` (add to `tests/quality/scenarios/`): tropical region, boat 300 m west of Port Calder heading 250°, stills: `hud_depth_chart` (chase camera, BOAT_UP) and `hud_depth_chart_north` (NORTH_UP), plus a full-resolution PNG of the baked base atlas (`base_atlas.png`) and a `ChartView` render at 20 m/px of the whole region (`chart_full.png`). Image checks: the base atlas has all five depth-band colours and both land colours present (each ≥ 0.5% of pixels). Bake time from the run log under 500 ms (Mac; record the Deck value in the report when run there). Rubric lines "Chart" (reads like a real nautical chart: clean contours, readable soundings, no clutter, island names legible) and "HUD" (the depth chart sits in the left column like the reference `plans/issues/ref/hud_v3_sailing.png`, round, legible depth number).

## 9. Out of scope

- Full chart screen, cursor, destinations, wind lines, objective pill, ETA, passage chips: 21. Plotting tools: 38. Tide arrow: 39. Squalls and AI boats on the chart: their own tickets add `overlays`. Battery-off "—" for depth: 60.

## 10. Done when

- [x] Tests pass; the quality gate passes.
- [x] In the game, the round chart turns with the boat in boat-up view, stays north-up in north-up view, zooms to the anchorage when anchoring, and the depth number goes amber, then red, when sailing toward a reef.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#20 Chart renderer, round depth chart and shallow alarms".

## Build notes (2026-12-07)

- Interface deviations: `BoatPhysics` has `heading`, not `psi`. `ShallowAlarm` also has `anchor` (silent while SET), `docked` (set from `Events.docked` / `cast_off`, ticket 23) and `depth_m` (the depth under the keel at the last tick, shown by the depth chart). `ChartView` draws on an inner canvas: overlays (`func(view: ChartView)`) draw on `view.canvas()`; `circular` masks it with `clip_children`. `ChartView` also takes `physics`, `anchor` and `track` for the live layers, and `base_transform()` (atlas px -> view) is what the same-place test checks. Caches: `ChartBaseBaker.atlas_for(region, host)` and `ChartData.for_region(region)`, cleared by `RegionLoader.clear()`; `ChartBaseBaker.save_png()` (F2 debug menu "Save chart base PNG").
- Soundings: a 60 m cell that holds any land gives no sounding (otherwise every shore is ringed with "0.3"); text never overlaps (labels, symbols and the boat reserve space, soundings placed shallowest first). Island names go just below the island. The ahead alarm counts its 3 s re-arm in 0.25 s ticks.
- Headless runs have no atlas (no rendering device): the charts then draw the live layers on the over-20 m band colour.
- Quality: new scenario `charts` (no baseline yet: Yoeun's `--accept`), rubric lines Chart and HUD (`tests/quality/reference/HUD/`), atlas colour and bake-time checks in `tools/quality/image_checks.py`, `QualityScript.render_extras()` and the still option `north_up`. Gate passed with judge Chart 3, HUD 4; bake 220-260 ms on the Mac (one run after a shader change took 1.9 s: the first compile; reruns pass). The judge's main Chart complaint is the octagonal contours, which come from the island generator's depth falloff in the baked region (ticket 54 data), not the renderer.
