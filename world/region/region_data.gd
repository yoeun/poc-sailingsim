class_name RegionData
extends Resource
## One sailing area (#79): where it is, its weather and tide numbers, its islands, docks,
## anchorages and marks, and the baked depth, bottom and shelter images (tools/bake_region.gd).
## Later regions are new files like this, not new code (#73: data/regions/index.tres lists
## them; docs/making-a-region.md is the recipe). Everything regional is a field here: latitude
## (origin_lat_deg also sets the sun, #46), prevailing wind and weather mix, tides and
## currents, magnetic variation, markets, traffic, species, water colours, the start.

@export var id: StringName
@export var display_name: String
@export var generator_version: int = 1  # IslandShapes.VERSION at bake time; a mismatch warns
@export var origin_lat_deg: float = 15.0
@export var origin_lon_deg: float = -61.0
@export var size_m: Vector2 = Vector2(8000, 8000)  # centred on the origin
@export var magnetic_variation_deg: float = -12.0  # 12° W
@export var prevailing_from_deg: float = 75.0
@export var weather_mix: Dictionary = {}
## Issue #74: an afternoon sea breeze adds up to this much wind (kn) between 13:00 and 18:00
## local game time (a sine bump, strongest at 15:30); 0 = none.
@export var diurnal_boost_kn: float = 0.0
## [{ "name": "M2", "period_h": 12.42, "amp_m": 0.35, "phase_deg": 0 }] (#69 uses them)
@export var tide_harmonics: Array[Dictionary] = []
@export var islands: Array[IslandData] = []
@export var docks: Array[DockData] = []
@export var anchorages: Array[AnchorageData] = []
@export var marks: Array[MarkData] = []
@export var depth_path: String
@export var bottom_path: String
@export var shelter_path: String
## Issue #118: shelter from long waves by direction (tools/bake_swell.gd); "" = open sea everywhere.
@export var swell_shelter_path: String = ""
@export var wind_map_path: String = ""  # #54
@export var current_map_path: String = ""  # #69 (tools/bake_currents.gd)
## Issue #69: the tidal current at peak flood that tools/bake_currents.gd bakes (the ebb reverses
## it). Open water: current_flood_mps toward current_flood_toward_deg, fading linearly to 0 within
## current_land_fade_m of land. Each atoll pass: a jet into the lagoon of current_pass_mps on the
## centreline, Gaussian across (σ current_pass_sigma_m) and along (σ current_pass_along_m) the pass.
## Inside lagoons: current_lagoon_mps.
@export var current_flood_mps: float = 0.15
@export var current_flood_toward_deg: float = 300.0
@export var current_land_fade_m: float = 200.0
@export var current_pass_mps: float = 0.77
@export var current_pass_sigma_m: float = 25.0
@export var current_pass_along_m: float = 120.0
@export var current_lagoon_mps: float = 0.05
## Issue #73: extra current jets the bake adds to the atoll passes (narrows, fjord mouths):
## [{ "centre": Vector2 (world x, z), "into_deg": float (compass, the flood direction) }], with
## the current_pass_* speed and sigmas.
@export var current_passes: Array[Dictionary] = []
@export var px_m: float = 5.0
## Issue #74: the regional shelf the bake lays between the islands: shelf_top_m deep at the
## shore, dropping shelf_drop_m more over shelf_run_m from it (the defaults are #79's
## gentle warm-water shelf; a cold-water sound drops fast into deep channels).
@export var shelf_top_m: float = 4.0
@export var shelf_drop_m: float = 56.0
@export var shelf_run_m: float = 1500.0
## Issue #74: cold water: no coral (the bake turns any coral into rock), mud on the unmarked
## floor deeper than 15 m and sand above it, and no deep weed band (kelp comes from the shores).
@export var cold_water: bool = false
## Where a new game puts the boat (world x, z) and its heading (compass degrees).
@export var start_position: Vector2 = Vector2.ZERO
@export var start_heading_deg: float = 0.0
## Issue #73. Where a new game starts once docking exists (#55); empty = start_position.
@export var start_dock_id: StringName = &""
## Where a new game "Under sail" starts (#126): open water just outside the start harbour, the
## boat moving with sails up on this heading (compass degrees; chosen across the prevailing
## wind). Vector2.ZERO = no sea start: start_position and start_heading_deg are used.
@export var sea_start_position: Vector2 = Vector2.ZERO
@export var sea_start_heading_deg: float = 0.0
## The region's markets (#56's EconomyConfig, moved out of the global economy file); null
## until #56.
@export var economy: Resource
## Issue #66's fleet file; null until #66.
@export var traffic: Resource
## Which data/species/ rows appear here (#60, #61); empty = all of them.
@export var species_ids: PackedStringArray = PackedStringArray()
## Issue #74: species id -> seasons it appears in here, replacing the species row's (humpbacks
## in a northern "summer"); see MarineLife.seasons_now().
@export var species_seasons: Dictionary = {}
## Ocean shader colours by depth (#34): "deep", "mid", "shallow", "sand" -> Color; a
## missing key keeps the shader's default.
@export var water_palette: Dictionary = {}
## Issue #74: the sky keyframes (#47) mixed this far (0..1, key "grey") toward the
## overcast greys, so a northern sky and its fog read cooler and greyer; "fog_scale" multiplies
## the weather's fog density (clear northern air over a wide sound); {} = #47's.
@export var sky_palette: Dictionary = {}
## Issue #11: the text key (data/text/en.csv) of the harbour station that answers a VHF radio
## check here ("Port Harlow Harbour").
@export var vhf_station_key: String = "VHF_STATION_DEFAULT"
## Issue #17: the route buoys MarkPlacer.route_marks() bakes on the main routes; {} = none.
## {"weather": 1, "trap_strings": 3, "floats_per_string": Vector2i(3, 5), "float_style": "trap" or
## "crab_pot", "weather_perch": "booby" / "harbor_seal" / "", "float_perch": "gull" / ""}.
@export var route_buoys: Dictionary = {}
## Issue #106: sea floor shader knobs (shaders/seabed.gdshader uniform name -> value), e.g. a
## greyer sand and no seagrass for cold water; {} = the shader's (warm-water) defaults.
@export var seabed_look: Dictionary = {}
## Finer seabed for dive sites, wrecks and harbour detail (SeabedPatch).
@export var patches: Array[SeabedPatch] = []
## Issue #114: the layout's version (1 = as built before #114); tools/scale_region.gd raises
## it and appends one `layout_moves` entry per run, oldest first:
## {"to": 2, "factor": 0.6, "centre": Vector2, "attach_m": 600.0,
##  "islands": {"<island id>": {"from": Vector2, "to": Vector2}}} (centres after hand fixes).
## LayoutMap maps an old position to the current layout (saves, tests); never hand-edit these.
@export var layout_version: int = 1
@export var layout_moves: Array[Dictionary] = []


## Σ tide amplitudes: lowest astronomical tide (chart datum) is this far below mean sea level.
func datum_m() -> float:
	var s: float = 0.0
	for h: Dictionary in tide_harmonics:
		s += float(h.get("amp_m", 0.0))
	return s


## World rectangle (x, z of the north-west corner, size).
func rect() -> Rect2:
	return Rect2(-size_m * 0.5, size_m)


func island(island_id: StringName) -> IslandData:
	for d: IslandData in islands:
		if d.id == island_id:
			return d
	return null


func anchorage(anchorage_id: StringName) -> AnchorageData:
	for a: AnchorageData in anchorages:
		if a.id == anchorage_id:
			return a
	return null
