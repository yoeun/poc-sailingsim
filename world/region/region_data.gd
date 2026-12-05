class_name RegionData
extends Resource
## One sailing area (ticket 54): where it is, its weather and tide numbers, its islands, docks,
## anchorages and marks, and the baked depth, bottom and shelter images (tools/bake_region.gd).
## Later regions are new files like this, not new code.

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
@export var current_map_path: String = ""  # ticket 39
@export var px_m: float = 5.0
## Where a new game puts the boat (world x, z) and its heading (compass degrees).
@export var start_position: Vector2 = Vector2.ZERO
@export var start_heading_deg: float = 0.0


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
