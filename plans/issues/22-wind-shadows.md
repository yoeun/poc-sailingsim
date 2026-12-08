# 22 Wind shadows, acceleration and eddies around islands

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

Islands bend the wind the way sailors expect: it drops in the lee of land (a lot behind the high island, a little behind a low cay), speeds up around headlands and through gaps between islands, and swirls in shifting eddies behind them. The effect is baked once per region into a small wind map for 16 wind directions and read through the one wind query every system already uses, so the boat, auto-sail, sails, the chart's wind lines and the sea state all feel it with no changes of their own.

## 2. Depends on

- 03: `Wind` (`main`, `base_from`, `t`, `velocity_at(p)`, `extra_fields: Array[Callable]` of `func(p, t, v) -> Vector2`).
- 54: `RegionData` (`islands`, `size_m`, `wind_map_path`), `Seabed.is_land(p)`, `IslandShapes.height(type, data, p)`, the bake tool pattern (`tools/bake_region.gd`).
- 18 / 66: island types and heights (HIGH peak 110 m; others from their `IslandData`).

## 3. Files

- `tools/bake_wind.gd` (headless: `godot --headless -s tools/bake_wind.gd -- --region=tropical`; also called at the end of `bake_region.gd`)
- `data/regions/tropical/wind.exr` (baked, committed)
- `sim/wind_map.gd` (class `WindMap`, RefCounted): loads the map, samples it, provides the `extra_fields` Callable
- `world/region/region_loader.gd`: load the map and append its field to `Wind.main.extra_fields` first (before squalls)
- `tests/test_wind_map.gd`

## 4. Interfaces

```gdscript
class_name WindMap extends RefCounted
const CELL_M := 64.0
const DIRS := 16                                  # every 22.5°, index 0 = wind FROM north (0°), clockwise
const EDDY_DEG := 10.0
const EDDY_SCALE_M := 200.0
func load(path: String, region: RegionData) -> bool
func sample(p: Vector2, from_rad: float) -> Vector3    # (speed factor, direction offset rad, lee weight 0..1)
func field(p: Vector2, t: float, v: Vector2) -> Vector2 # the extra_fields Callable
```

## 5. Behaviour

**Map layout.** One EXR image, format RGF (two 32-bit floats) or RGBF: width = cells_x × 16, height = cells_y (8 km / 64 m = 125 → 2,000 × 125). Direction k occupies columns `k × cells_x … (k + 1) × cells_x − 1`. Channels: R = speed factor (0.4–1.2), G = direction offset in radians (from gap and headland steering, ±0.2), B = lee weight 0–1 (how deep in a wind shadow the cell is; drives eddies). Cell (0, 0) is the north-west corner, same orientation as the depth image.

**Bake** (for each cell centre c and each direction k with wind from `θ_k = k × 22.5°`; `u` = unit vector pointing upwind = `(sin θ, −cos θ)`, `n` = perpendicular):
- Precompute a land mask at 32 m from `Seabed.is_land` to keep the bake fast.
- **Shadow.** March from c upwind along `u` in 32 m steps up to 3,000 m. At the first land cell at distance `d`: obstacle height `H` = the maximum of `IslandShapes.height` for the island whose shore that is (the nearest island), over the next 300 m upwind (minimum 3 m, so a low sandy cay still gives a little shadow). `speed factor = 1 − 0.6 × exp(−d / (8 × H))`; lee weight `= (1 − speed factor) / 0.6`. No land within 3 km: factor 1, lee 0. Reefs do not count as land.
  *As built (fixed while building, see Decisions):* `H` is the maximum over the next **1,200 m** upwind (a ray across a high island's middle meets its peak; 300 m stopped at the shoulder, H ≈ 67 m for Mount Ashby, and the lee test failed), plus a **15 m canopy** for islands with palms (`palm_count > 0`; a 3 m cay with its palms; without it the cay's shadow is gone in 25 m and the low-cay test fails), minimum 3 m. Each direction slot marches **5 rays spread across its 22.5° width** and keeps the deepest shadow, so a small cay still shades a point that lies between two slots.
- **Headlands and gaps** (only when no land is hit within 1,000 m upwind): march along `+n` and `−n` up to 300 m in 16 m steps; `w± = clamp(1 − dist_to_land± / 300, 0, 1)` (0 if no land). Headland (one side sees land) or gap (both sides): `factor = 1 + 0.2 × max(w+, w−)`, so a cell right beside the shore or in a narrow gap gets the full ×1.2. Direction offset: wind bends away from the nearer land, `offset = 0.1 × (w− − w+)` radians (sign so the flow turns parallel to the shore). Clamp the factor to 0.4–1.2.
- Land cells themselves: factor 1, offset 0, lee 0 (nothing sails there).
- Write `wind.exr` and set `region.wind_map_path`. Print the time; up to 2 minutes offline is acceptable. The game never bakes. *As built:* `wind.exr` is imported as an `Image` resource (`wind.exr.import`, importer `image`), because the EXR loader exists only in editor builds; `WindMap.load` reads that resource. After a re-bake, run the Godot import so the game sees the new map. The tropical bake takes about 35 s.

**Runtime field** (`WindMap.field(p, t, v)`):
- `from = atan2(−v.x, v.y)` wrapped to 0..2π is where the incoming wind comes FROM (v is where the air goes; check sign with the test below). Find the two nearest directions `k0`, `k1` and the blend `a` between them; sample each bilinearly in space at p (clamp at the edges; outside the region return v unchanged); blend R, G and B linearly by `a` (G as plain numbers; offsets are small).
- Eddies: `eddy = deg_to_rad(EDDY_DEG) × lee × n(p / EDDY_SCALE_M, t × 0.02)`, where `n` is a 2-D curl-like noise (FastNoiseLite simplex, frequency 1, seed `Game.rng_seed(Game.RNG_WIND) + 10`, sampled at `(p.x/200 + t×0.02, p.y/200)`), so eddies drift slowly and only exist in the lee.
- Return `v.rotated(offset + eddy) × factor`.
- Cost: under 2 µs per call on the Mac (pre-convert the image to a PackedFloat32Array). *As built:* about 2.5 µs per call in GDScript (test_field_cost prints it; the test bound is a generous 20 µs).
- *As built:* `RegionLoader.load_region` loads the map (`RegionLoader.wind_map`) and seeds its eddy noise; `World` calls `RegionLoader.attach_wind(Wind.main)` right after creating the wind (the region loads before `Wind.main` exists), which inserts the field at index 0, before squalls. `RegionLoader.clear()` detaches it. Open-water worlds (the triangle races) get no field.

**Everything reads it.** Because `Wind.velocity_at` applies `extra_fields`, the boat's sails, auto-sail, the HUD wind rose, the chart's wind lines (21), the gust pill (17) and `Waves.update_sea_state` (at the boat) all see the shadows. Squalls (17) are added after this field.

## 6. Steps

1. `bake_wind.gd`; bake the tropical region; commit `wind.exr`.
2. `WindMap` load, sample, field; hook it up in the region loader.
3. Tests; quality scenario.

## 7. Tests

`tests/test_wind_map.gd` (uses the real baked tropical map; wind gustiness 0 so only the map changes speed):
- **Lee of the high island** (spec acceptance): wind from 075° at 15 kn; a point 300 m from Mount Ashby's shore on its downwind side (bearing 255° from its centre, at 600 + 300 m): TWS from `Wind.main.velocity_at` ≤ 60% of the open-water TWS (a drop of at least 40%).
- **Low cay shadow is small:** 300 m in the lee of Little Cay: drop between 5% and 40%.
- **Open water:** a point 3 km upwind of all land: factor 1.0 ± 0.01, offset 0.
- **Direction blend:** wind from 80° (between the 67.5° and 90° slots) gives a factor between the two slots' values at that point.
- **Eddies:** at a lee point, the direction varies by 3–10° over 120 s of `t`; in open water by under 0.5° (gustiness 0).
- **Gap or headland speed-up:** find (in the test) any cell whose baked factor is > 1.1 for the 075° slot; `velocity_at` there is > 1.1 × open water.
- **Sign check:** wind from 090° (east) with a point due west of Mount Ashby shows the shadow; a point due east does not.

## 8. Quality gates

*As built:* the open-water leg is a reach (TWA ≈ 127°) south from the start, and the lee leg passes 200–250 m off the lee shore (bearings 235–275° from the centre), also a reach (TWA ≈ 112°), so boat speeds compare like with like (on a run the boat is near hull speed in 15 kn and the STW ratio stays above 0.8). The lee leg is the time the boat is within 600 m of the shore on the lee side (bearing within 40° of 255°). Result: TWS ratio 0.60, STW ratio 0.79, no grounding; judge Chart 3.

Behaviour scenario `lee_sail` (new): tropical region, 15 kn from 075°, auto-sail route from 1.5 km east of Mount Ashby around its south side to 600 m west of it and on to 2 km west. Telemetry targets: TWS at the boat in the 600 m lee leg ≤ 0.65 × the open-water leg; boat speed drops accordingly (STW ≤ 0.8 × open-water STW); no grounding. Render still `chart_wind_lee` (full chart zoomed over Mount Ashby with wind lines): rubric "Chart" line also checks that the wind lines visibly shorten and swirl in the lee.

## 9. Out of scope

- Squall wind fields: 17. Sea-state reduction in the lee from shelter: already in 54 (`Waves.shelter_fn`). Katabatic or thermal winds: not in v1. Second region's map: 44 (runs the same bake).

## 10. Done when

- [x] Tests and the quality gate pass.
- [x] In the game, sailing past Mount Ashby's west side the wind rose and boat speed drop clearly and the wind direction wanders. (Checked in the lee_sail telemetry: TWS 15.5 → 9.3 kn, STW 6.6 → 5.2 kn; the eddies move the direction about 6° over 2 minutes in the lee.)
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#22 Wind shadows, acceleration and eddies around islands".

## Decisions

- Obstacle height scan 1,200 m (not 300 m), a 15 m palm canopy, and 5 rays per direction slot: without them the spec's own acceptance tests (40% drop 300 m behind Mount Ashby, 5–40% behind Little Cay) fail. Constants are at the top of `tools/bake_wind.gd`.
- The EXR is imported as an Image resource (exported builds have no EXR loader).
- The scenarios that sail in the region (harbor_visit, charts, region_tour, birds) now feel island wind; their baselines may move and may need re-accepting. The triangle races sail in open water and are unchanged.
- The rubric's Wind line has an older bullet tagged (22), "Gusts are visible as darker cat's-paws before they hit", which this ticket does not build; now that 22 is done the judge will see it on Wind-scored scenarios. The planning thread should retag it.
