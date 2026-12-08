class_name RegionLoader
extends RefCounted
## Loads a region into the running game (ticket 54): Seabed maps, the GeoUtil origin, the
## Waves shelter mask, the ocean shader's depth and shelter textures, one Island per
## IslandData and the visible sea floor. The loading screen (ticket 53) shows progress; for now
## World prints the time.

const DEFAULT_PATH: String = "res://data/regions/tropical.tres"
## Island terrain below this is left to the SeabedMesh (no overlapping floors).
const ISLAND_TRIM_M: float = -0.1


## Loads r's maps into Seabed (skipped when r is already loaded) and points the sim at them.
static func load_region(path: String) -> RegionData:
	var r: RegionData = load(path) as RegionData
	if r == null:
		push_error("RegionLoader: no region at " + path)
		clear()
		return null
	if r.generator_version != IslandShapes.VERSION:
		push_warning(
			(
				"Region %s was baked with island generator %d, the code is at %d: run tools/bake_region.gd"
				% [r.id, r.generator_version, IslandShapes.VERSION]
			)
		)
	if Seabed.region != r or not Seabed.has_region():
		Seabed.load_region(r)
	GeoUtil.origin_lat_deg = r.origin_lat_deg
	GeoUtil.origin_lon_deg = r.origin_lon_deg
	Waves.shelter_fn = Seabed.shelter
	return r


## Open water: no region maps, no shelter.
static func clear() -> void:
	Seabed.unload()
	ChartData.clear_cache()  # ticket 20: the charts rebuild for the next region load
	ChartBaseBaker.clear_cache()
	Waves.shelter_fn = Callable()


## One Island per IslandData under parent; the region's DockData get the builder's T-head,
## berths and approach point.
static func build_islands(parent: Node3D, r: RegionData) -> Array[Island]:
	var out: Array[Island] = []
	for d: IslandData in r.islands:
		var isl := Island.new()
		isl.name = str(d.id)
		isl.trim_below_m = ISLAND_TRIM_M
		isl.data = d
		parent.add_child(isl)  # builds in _ready
		for built: DockData in isl.docks():
			for dd: DockData in r.docks:
				if dd.id == built.id:
					dd.position = built.position
					dd.heading_deg = built.heading_deg
					dd.berths = built.berths
					dd.approach_point = built.approach_point
		out.append(isl)
	return out


## Shader parameters for the ocean (both backends' shaders take the same names).
static func ocean_params() -> Dictionary:
	if not Seabed.has_region():
		return {"depth_tex_enabled": false, "shelter_tex_enabled": false}
	var dr: Rect2 = Seabed.rect()
	var sr: Rect2 = Seabed.shelter_rect()
	return {
		"depth_tex": Seabed.depth_texture(),
		"depth_rect": Vector4(dr.position.x, dr.position.y, dr.size.x, dr.size.y),
		"depth_tex_enabled": true,
		"datum_m": Seabed.datum_m(),
		"tide_m": 0.0,
		"shelter_tex": Seabed.shelter_texture(),
		"shelter_rect": Vector4(sr.position.x, sr.position.y, sr.size.x, sr.size.y),
		"shelter_tex_enabled": true,
		"visibility_m": Waves.cfg().visibility_m,
		"alpha_min": Waves.cfg().alpha_min,
	}
