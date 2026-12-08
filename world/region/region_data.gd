class_name RegionData
extends Resource
## One sailing area (ticket 54): where it is, its weather and tide numbers, its islands, docks,
## anchorages and marks, and the baked depth, bottom and shelter images (tools/bake_region.gd).
## Later regions are new files like this, not new code (ticket 43: data/regions/index.tres lists
## them; docs/making-a-region.md is the recipe). Everything regional is a field here: latitude
## (origin_lat_deg also sets the sun, ticket 14), prevailing wind and weather mix, tides and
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
## [{ "name": "M2", "period_h": 12.42, "amp_m": 0.35, "phase_deg": 0 }] (ticket 39 uses them)
@export var tide_harmonics: Array[Dictionary] = []
@export var islands: Array[IslandData] = []
@export var docks: Array[DockData] = []
@export var anchorages: Array[AnchorageData] = []
@export var marks: Array[MarkData] = []
@export var depth_path: String
@export var bottom_path: String
@export var shelter_path: String
@export var wind_map_path: String = ""  # ticket 22
@export var current_map_path: String = ""  # ticket 39 (tools/bake_currents.gd)
## Ticket 39: the tidal current at peak flood that tools/bake_currents.gd bakes (the ebb reverses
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
## Ticket 43: extra current jets the bake adds to the atoll passes (narrows, fjord mouths):
## [{ "centre": Vector2 (world x, z), "into_deg": float (compass, the flood direction) }], with
## the current_pass_* speed and sigmas.
@export var current_passes: Array[Dictionary] = []
@export var px_m: float = 5.0
## Where a new game puts the boat (world x, z) and its heading (compass degrees).
@export var start_position: Vector2 = Vector2.ZERO
@export var start_heading_deg: float = 0.0
## Ticket 43. Where a new game starts once docking exists (ticket 23); empty = start_position.
@export var start_dock_id: StringName = &""
## The region's markets (ticket 24's EconomyConfig, moved out of the global economy file); null
## until ticket 24.
@export var economy: Resource
## Ticket 36's fleet file; null until ticket 36.
@export var traffic: Resource
## Which data/species/ rows appear here (tickets 28, 29); empty = all of them.
@export var species_ids: PackedStringArray = PackedStringArray()
## Ocean shader colours by depth (ticket 02): "deep", "mid", "shallow", "sand" -> Color; a
## missing key keeps the shader's default.
@export var water_palette: Dictionary = {}
## Finer seabed for dive sites, wrecks and harbour detail (SeabedPatch).
@export var patches: Array[SeabedPatch] = []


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
