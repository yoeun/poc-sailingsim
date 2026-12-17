class_name RegionLoader
extends RefCounted
## Loads a region into the running game (#79): Seabed maps, the island wind map (ticket
## #54), the GeoUtil origin, the Waves shelter mask, the ocean shader's depth and shelter
## textures, one Island per IslandData and the visible sea floor. The loading screen (ticket
## #78) shows progress; for now World prints the time.

const PALETTE_KEYS: Array[String] = ["deep", "mid", "shallow", "sand"]
## Island terrain below this is left to the SeabedMesh (no overlapping floors).
const ISLAND_TRIM_M: float = -0.1
const KN: float = 0.514444
const BREEZE_HOURS := Vector2(13.0, 18.0)  # the afternoon sea breeze (#74)

## The loaded region's island wind map (#54); null when none is loaded.
static var wind_map: WindMap
## The loaded region's tidal current map (#69); null when none is loaded.
static var current_field: CurrentField
static var _current_region: RegionData  # the region current_field was read for
static var _wind_field: Callable = Callable()
static var _flow: IslandFlow  # #120: the island flow attached to _wind, or null
static var _breeze_field: Callable = Callable()  # #74: the afternoon sea breeze
static var _wind: Wind  # the wind the map's field is attached to
static var _region: RegionData  # the region load_data last loaded


## Loads r's maps into Seabed (skipped when r is already loaded) and points the sim at them.
static func load_region(path: String) -> RegionData:
	var r: RegionData = load(path) as RegionData
	if r == null:
		push_error("RegionLoader: no region at " + path)
		clear()
		return null
	return load_data(r)


## load_region for a region already in memory (tests may pass a modified copy).
static func load_data(r: RegionData) -> RegionData:
	if r.generator_version != IslandShapes.VERSION:
		push_warning(
			(
				"Region %s was baked with island generator %d, the code is at %d: run tools/bake_region.gd"
				% [r.id, r.generator_version, IslandShapes.VERSION]
			)
		)
	IslandShapes.set_high_water(r.datum_m())  # #91: decks and quays above the highest tide
	if Seabed.region != r or not Seabed.has_region():
		Seabed.load_region(r)
	_region = r
	apply_geo(r)
	Waves.shelter_fn = Seabed.shelter
	Waves.swell_shelter_fn = Seabed.swell_shelter
	_load_wind_map(r)
	_load_tide(r)
	return r


## The region's place on Earth: GeoUtil's origin, which also sets the sun's latitude and time
## zone (#46).
static func apply_geo(r: RegionData) -> void:
	GeoUtil.origin_lat_deg = r.origin_lat_deg
	GeoUtil.origin_lon_deg = r.origin_lon_deg


## Issue #69: the region's tide harmonics (Seabed.depth follows the tide from now on) and its
## baked current map (Waves.current; a missing map warns and the water stays still).
static func _load_tide(r: RegionData) -> void:
	Tide.set_harmonics(r.tide_harmonics)
	Seabed.tide_fn = (
		(func(t: float) -> float: return Tide.height(t)) if Tide.has_tide() else Callable()
	)
	if current_field == null or _current_region != r:
		_current_region = r
		current_field = CurrentField.new()
		if r.current_map_path == "" or not current_field.load(r.current_map_path, r):
			current_field = null
	if current_field == null:
		push_warning("Region %s has no current map: run tools/bake_currents.gd" % r.id)
		Waves.current_fn = Callable()
		return
	var cf: CurrentField = current_field
	Waves.current_fn = func(p: Vector2) -> Vector2: return cf.current(p, Clock.game_time)


## Issue #54: reads the region's baked wind map (a missing map warns; the wind stays plain).
static func _load_wind_map(r: RegionData) -> void:
	detach_wind()
	wind_map = WindMap.new()
	wind_map.set_seed(Game.rng_seed(Game.RNG_WIND))
	if r.wind_map_path == "" or not wind_map.load(r.wind_map_path, r):
		push_warning("Region %s has no wind map: run tools/bake_wind.gd" % r.id)
		wind_map = null


## Puts the wind map's field first in w.extra_fields (before squalls), and the region's
## afternoon sea breeze (#74) after it. World calls it once Wind.main exists.
static func attach_wind(w: Wind) -> void:
	detach_wind()
	if w == null:
		return
	_wind = w
	if wind_map != null:
		_wind_field = wind_map.field
		w.extra_fields.insert(0, _wind_field)
	if _region != null and _region.diurnal_boost_kn > 0.0:
		var boost_mps: float = _region.diurnal_boost_kn * KN
		_breeze_field = func(_p: Vector2, _t: float, v: Vector2) -> Vector2:
			var b: float = boost_mps * sea_breeze(Clock.time_of_day())
			return v * (1.0 + b / maxf(w.base_speed, 1.0))
		w.extra_fields.insert(1 if _wind_field.is_valid() else 0, _breeze_field)


## Issue #120: adds the bends and swirls of the region's islands to w, right after the wind map's
## field and before the sea breeze (so after attach_wind). The caller steps it; null without a region.
static func attach_island_flow(w: Wind) -> IslandFlow:
	if w == null or _region == null:
		return null
	if _wind != w:
		attach_wind(w)
	if _flow != null:
		w.extra_fields.erase(_flow.field)
	_flow = IslandFlow.new(_region, w)
	var at: int = 1 if w.pattern != null else 0
	if _wind_field.is_valid():
		at = w.extra_fields.find(_wind_field) + 1
	w.extra_fields.insert(at, _flow.field)
	return _flow


static func detach_wind() -> void:
	if _wind != null and _wind_field.is_valid():
		_wind.extra_fields.erase(_wind_field)
	if _wind != null and _breeze_field.is_valid():
		_wind.extra_fields.erase(_breeze_field)
	if _wind != null and _flow != null:
		_wind.extra_fields.erase(_flow.field)
	_wind = null
	_flow = null
	_wind_field = Callable()
	_breeze_field = Callable()


## The region load_data last loaded (null in open water).
static func region() -> RegionData:
	return _region


## Issue #74: the afternoon sea breeze's share (0..1) at local game hour h: a sine bump from
## BREEZE_HOURS.x to BREEZE_HOURS.y, strongest half way (15:30). The breeze scales the local
## wind (island shadows stay shadows) by its share of RegionData.diurnal_boost_kn.
static func sea_breeze(h: float) -> float:
	if h <= BREEZE_HOURS.x or h >= BREEZE_HOURS.y:
		return 0.0
	return sin(PI * (h - BREEZE_HOURS.x) / (BREEZE_HOURS.y - BREEZE_HOURS.x))


## Open water: no region maps, no shelter.
static func clear() -> void:
	detach_wind()
	_region = null
	wind_map = null
	current_field = null
	_current_region = null
	Waves.current_fn = Callable()
	Waves.tide_m = 0.0
	Seabed.tide_fn = Callable()
	Tide.clear()
	Seabed.unload()
	ChartData.clear_cache()  # #52: the charts rebuild for the next region load
	ChartBaseBaker.clear_cache()
	Waves.shelter_fn = Callable()
	Waves.swell_shelter_fn = Callable()
	IslandShapes.set_high_water(0.0)


## One Island per IslandData under parent; the region's DockData get the builder's T-head,
## berths and approach point.
static func build_islands(parent: Node3D, r: RegionData) -> Array[Island]:
	var out: Array[Island] = []
	for d: IslandData in r.islands:
		out.append_array(build_island(parent, r, d))
	return out


## One island of r (#78: the loading screen builds them one per frame); [the Island].
static func build_island(parent: Node3D, r: RegionData, d: IslandData) -> Array[Island]:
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
				dd.berth_max = built.berth_max
				dd.approach_point = built.approach_point
				dd.entrance_point = built.entrance_point
	return [isl]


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
		"tide_m": Seabed.tide_m(),
		"shelter_tex": Seabed.shelter_texture(),
		"shelter_rect": Vector4(sr.position.x, sr.position.y, sr.size.x, sr.size.y),
		"shelter_tex_enabled": true,
		"visibility_m": Waves.cfg().visibility_m,
		"alpha_min": Waves.cfg().alpha_min,
	}


## ocean_params with the region's water palette (#73): its colours, and its visibility_m
## when it has one.
static func ocean_params_for(r: RegionData) -> Dictionary:
	var out: Dictionary = ocean_params()
	if r == null or not out["depth_tex_enabled"]:
		return out
	for key: String in PALETTE_KEYS:
		if r.water_palette.has(key):
			out[key + "_color"] = r.water_palette[key]
	if r.water_palette.has("visibility_m"):
		out["visibility_m"] = float(r.water_palette["visibility_m"])
	return out
