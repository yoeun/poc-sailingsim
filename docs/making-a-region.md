# Making a region

A region is a sailing area described entirely by data (ticket 43). No code names a region:
`data/regions/index.tres` lists them, `RegionIndex` resolves an id to `data/regions/<id>.tres`,
and everything else reads the `RegionData` in that file. The first region in the index is the
default (the game, tests and bake tools use it when given no id).

## What a region file holds

| Field | What it is |
|---|---|
| `id`, `display_name` | The id is also the file name and the folder of baked images. |
| `origin_lat_deg`, `origin_lon_deg` | Where the region's (0, 0) is on Earth. Also the sun's latitude and the time zone (`round(lon / 15)` hours), so sunrise and sunset follow the region (ticket 14). |
| `size_m` | Up to 16 x 16 km in v1, centred on the origin. Positions are local metres (x east, z south). |
| `magnetic_variation_deg` | East positive (12 W = -12). |
| `prevailing_from_deg`, `weather_mix` | Prevailing wind and weather mix (ticket 13); `data/weather/weather_config.tres` keeps only the tuning. |
| `diurnal_boost_kn` | An afternoon sea breeze: up to this many knots more wind between 13:00 and 18:00, strongest at 15:30 (ticket 44); 0 = none. |
| `tide_harmonics` | `[{name, period_h, amp_m, phase_deg}]` (ticket 39). Their amplitudes sum to the chart datum (lowest astronomical tide below mean sea level); empty = no tide. |
| `current_*` | Tidal current numbers the current bake uses (flood speed and direction, land fade, pass jets, lagoon). |
| `current_passes` | Extra pass jets for narrows and fjord mouths: `[{centre: Vector2, into_deg: float}]`. Atoll passes are found from the islands; anything else must be listed here. An entry may give its own `mps`, `sigma_m` and `along_m` (ticket 44): a wide, slow jet makes a channel current. |
| `shelf_top_m`, `shelf_drop_m`, `shelf_run_m` | The regional sea floor between the islands: this deep at the shore, dropping this much more over this distance (default 4, 56, 1500 m: a gentle tropical shelf; the Northern Sound drops 5 + 55 m within 450 m into deep channels). |
| `cold_water` | No coral (the bake turns it into rock), mud on the unmarked floor below 15 m, sand above; kelp comes from the island shapes along rocky shores (ticket 44). |
| `islands`, `docks`, `anchorages`, `marks` | The layout (tickets 18, 54, 66). The bake fills the harbour docks and the marks from the island builders. |
| `start_position`, `start_heading_deg` | Where a new game puts the boat. |
| `start_dock_id` | A dock id to start at once docking exists (ticket 23); empty = `start_position`. |
| `economy` | The region's markets (ticket 24): an `EconomyConfig` sub-resource of which only `markets` is read, `[{id: &"<market_id>", produces: ["fruit", ...], consumes: [...]}]`; the ids match the docks' `market_id`. Goods (`data/goods/*.tres`, listed in `data/economy.tres`) and every price and contract number are global. Contracts run between docks with the `cargo` service on different islands. |
| `traffic` | The region's fleet (ticket 36). |
| `species_ids` | Which species appear (marine life in `data/species/`, birds in `world/wildlife/species/`); empty = all. A bird kind that is not listed is replaced by gulls. |
| `species_seasons` | Species id -> seasons here, replacing the species row's (`"dry"`, `"wet"`, `"summer"`, `"winter"`; ticket 44: humpbacks in a northern summer). |
| `water_palette` | Ocean colours by depth, `deep` / `mid` / `shallow` / `sand` (Color), and `visibility_m` (water clarity). A missing key keeps the shader default. |
| `sky_palette` | `grey` (0..1): the clear-sky colours mixed this far toward the overcast greys, the fog with them; `fog_scale`: the weather's fog density times this (ticket 44); {} = ticket 15's sky. |
| `patches` | `SeabedPatch` list: finer seabed (default 0.5 m per pixel) for dive sites, wrecks and harbour detail. |
| `depth_path`, `bottom_path`, `shelter_path`, `wind_map_path`, `current_map_path`, `generator_version` | Written by the bake. |

## Recipe

1. Copy an existing region file to `data/regions/<id>.tres`; set `id`, `display_name`, the
   origin, size, variation, wind, weather mix, tides and current numbers.
2. Edit the islands, docks, anchorages and marks; set the start, species, water palette,
   economy and traffic. Add `current_passes` for any narrows or channel the current should jet
   through (atoll passes are automatic).
3. Add seabed patches if the region has dive sites or detailed harbours: `id`, `rect` (world
   x, z of the north-west corner and size, metres; align it to 40 m from the region's corner so
   every sea floor level of detail leaves a clean hole), `px_m`, `kind`, `coral_heads`.
4. Bake everything in one run (depth, bottom, shelter, patches, wind map, currents; about a
   minute for 8 km):

   ```
   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s tools/bake_region.gd -- --region=<id>
   ```

   The bake writes `data/regions/<id>/{depth,bottom,shelter}.png`, `patches/<patch>_*.png`,
   `wind.exr` and `currents.exr`, gives every PNG a "keep" `.import` file (the game reads their
   bytes) and saves the region file with the paths, docks, marks and generator version.
5. Run the Godot import (`... --headless --path . --import`) so the game sees the new files: the
   EXR maps are imported as Image resources, because exported builds have no EXR reader.
6. Review the chart (F2 debug menu, "Save chart base PNG") and a `region_tour`-style quality
   scenario for the new region (sail its harbours, a top-down still over a reef or patch).
7. To sail in it: the main menu's Cruise > New game region picker (once it is in the index, step
   8), the F2 debug menu "Sail in region: <name>", or `-- --region=<id>` (skips the menu and
   starts the World there, `RegionIndex.play_path()`; an F2 pick also preselects the picker). Set the
   region's `start_dock_id` to the dock a new game starts at (ticket 51).
8. Add the region to `data/regions/index.tres` (`id`, `name_key`, `description_key`,
   `unlocked`) and its name and one-line description to `data/text/en.csv`. The new game
   picker (`RegionPicker`) and the loading screen read them from there.

## Island types for other climates (ticket 44)

- `ROCKY_FIR`: a granite island (radius up to 1000 m, peak up to 120 m) with pebble beaches,
  meadows, firs (`palm_count` is the fir count) and madrones; `dock_ids` gives it a dock facing
  `dock_angle_deg`. `palm_count = 0` makes bare rocks, with hauled-out seals where the region
  lists `harbor_seal`.
- `FJORD`: a block of mountains (`peak_height_m` 300-800) cut by an inlet: `position` is the
  block's centre, `rotation_deg` the inlet's heading from its mouth to its head, `radius_m` half
  its length. A 500 m narrows at the mouth (list a `current_passes` jet there), a glacier at the
  head with floating ice, and a village dock on the wall `dock_angle_deg` names (90 right, 270 left).
- `dredge_m` (any island): extra depth at the T-head and the marina basin for a big tide.
- Both are built from a grid terrain (RockyFirBuilder, FjordBuilder) and have no impostor.

## Harbours, atolls and marks (ticket 66)

- `MARINA` (a harbour town): the bake writes three docks, `<island>_cargo` (cargo, market),
  `<island>_fuel` (fuel, repair) and `<island>_visitor` (its 6 free slips), from
  `IslandShapes.MarinaShape`'s layout: a 40 m breakwater entrance facing `dock_angle_deg`, a basin
  dredged flat to 4 m below chart datum (`dredge_m` more), 20 floating slips, a fuel pontoon and
  a cargo quay. Give it an anchorage within 0.5 nm.
- `ATOLL`: `lighthouse = true` puts a lighthouse (Fl W 10s) on the northern motu, otherwise an
  isolated-danger mark goes off the reef's most exposed point; `practice_marks = true` adds the
  three yellow practice marks. Every atoll gets pass buoys, a safe-water buoy and 9 moorings.
- Marks: `MarkPlacer` makes the marks of every MARINA, ATOLL and HARBOR island and the day
  beacons (rocks under 2 m within 1 km of a harbour approach line); the bake replaces every
  `generated` mark and keeps the hand-listed ones (give them a unique `id`). Lights flash with
  `LightChar` characteristics ("Fl R 4s", "Fl(2) W 5s", "Mo(A) W 8s", "F G", "Q W").
- Docks, quays and breakwaters stand above the region's highest tide (Σ tide amplitudes) plus
  freeboard (`IslandShapes.high_water_m`, set by `RegionLoader` and the bake); marina pontoons
  float with the tide.

## Notes

- The game never bakes: a region that changes its islands must be re-baked. A
  `generator_version` that differs from `IslandShapes.VERSION` warns at load.
- The wind map and the current map are region-scale: they are baked from the region's images,
  not from its patches.
- Chart caches (`ChartData.for_region`, `ChartBaseBaker.atlas_for`) are per region and are
  cleared by `RegionLoader.clear()`.
- Seabed patches keep the region's datum and bottom codes. Inside a patch `Seabed.depth` and
  `Seabed.bottom` read the patch (bilinear and nearest); the sea floor mesh draws it at 1 m.
