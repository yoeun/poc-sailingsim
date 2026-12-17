extends GutTest
## Issue #74: the second region, the Northern Sound (a cold-water archipelago): its data through
## the index, docks with marks and anchorages, the big tide and the Cedar Pass current, the cold
## bottoms (no coral, kelp along the rocky shores), the island builders, the sea breeze, the
## greyer sky, the region's species and seasons, and a snapshot that loads back into it.

const ID: StringName = &"northwest"
const WORLD_SCENE: String = "res://world/world.tscn"
const BOAT_CONFIG: String = "res://data/boats/sloop32_physics.tres"
const KN: float = 0.514444
const NM: float = 1852.0
const DT: float = 1.0 / 60.0
const SEED: int = 7
const ISLANDS: Array[StringName] = [&"harlow", &"cedar", &"otter", &"madrona", &"shaw", &"glacier"]
const DOCKS: Array[StringName] = [&"cedar_dock", &"otter_dock", &"ice_bay_dock"]
const CEDAR_PASS := Vector2(-557.0, -1399.0)  # #114: moved with Cedar and Otter

var _r: RegionData
var _clock: Dictionary
var _amp_saved: float


func before_all() -> void:
	_r = load(RegionIndex.path_for(ID)) as RegionData
	_amp_saved = Waves.cfg().amp_scale


func before_each() -> void:
	_clock = Clock.to_dict()


func after_each() -> void:
	Clock.from_dict(_clock)
	Waves.cfg().amp_scale = _amp_saved
	Seabed.tide_fn = Callable()
	Waves.current_fn = Callable()
	Waves.tide_m = 0.0
	Tide.clear()


func after_all() -> void:
	RegionLoader.clear()
	Wind.main = null
	RegionIndex.play_id = &""


func test_region_loads_through_the_index() -> void:
	var idx: RegionIndex = RegionIndex.main()
	assert_true(idx.ids().has(ID), "the index lists the Northern Sound")
	assert_true(idx.unlocked_ids().has(ID))
	assert_eq(idx.display_name(ID), "Northern Sound")
	assert_ne(idx.description(ID), "")
	assert_not_null(_r)
	assert_eq(_r.id, ID)
	assert_eq(_r.display_name, "Northern Sound")
	assert_eq(_r.size_m, Vector2(10000, 10000))
	assert_almost_eq(_r.origin_lat_deg, 48.5, 0.01)
	assert_almost_eq(_r.magnetic_variation_deg, 15.0, 0.01)
	assert_almost_eq(_r.prevailing_from_deg, 315.0, 0.01)
	assert_almost_eq(_r.diurnal_boost_kn, 4.0, 0.01)
	assert_eq(_r.generator_version, IslandShapes.VERSION)
	assert_eq(float(_r.weather_mix.get("hurricane", 0.0)), 0.0, "no hurricanes")
	for id: StringName in ISLANDS:
		assert_not_null(_r.island(id), "island %s" % id)
	assert_eq(_r.island(&"glacier").type, IslandData.Type.FJORD)
	assert_eq(_r.island(&"cedar").type, IslandData.Type.ROCKY_FIR)
	var islets: int = 0
	for d: IslandData in _r.islands:
		if str(d.id).begins_with("islet_"):
			islets += 1
			assert_between(d.radius_m, 40.0, 120.0)
	assert_eq(islets, 6, "six seeded islets")
	for id: StringName in DOCKS:
		assert_true(_dock(id) != null, "dock %s" % id)
	assert_eq(_r.anchorages.size(), 5)
	var light: bool = false
	for m: MarkData in _r.marks:
		if m.kind == MarkData.Kind.LIGHTHOUSE and m.light == "Fl W 6s":
			light = true
	assert_true(light, "Shaw Rocks lighthouse Fl W 6s")


func test_every_dock_has_a_light_an_anchorage_and_water_at_lowest_tide() -> void:
	RegionLoader.load_region(RegionIndex.path_for(ID))
	for dd: DockData in _r.docks:
		var lit: float = INF
		for m: MarkData in _r.marks:
			if m.light != "":
				lit = minf(lit, m.position.distance_to(dd.position))
		assert_lt(lit, NM, "%s: a lit mark within 1 nm (%.0f m)" % [dd.id, lit])
		var anch: float = INF
		for a: AnchorageData in _r.anchorages:
			anch = minf(anch, a.position.distance_to(dd.position))
		assert_lt(anch, NM * 0.5, "%s: an anchorage within 0.5 nm (%.0f m)" % [dd.id, anch])
		var d: float = Seabed.depth_below_lat(dd.position)
		assert_gte(d, 3.8, "%s: %.2f m at the T-head at the lowest tide" % [dd.id, d])
	for m: MarkData in _r.marks:
		if Mark.is_floating(m.kind):  # #91: day beacons stand on their rocks
			var d: float = Seabed.depth_below_lat(m.position)
			assert_gt(d, 2.0, "buoy %s %s in water (%.1f m)" % [m.label, m.position, d])
	for a: AnchorageData in _r.anchorages:
		var d: float = Seabed.depth_below_lat(a.position)
		assert_between(d, 2.0, 8.0, "anchorage %s %.1f m at LAT" % [a.id, d])
	RegionLoader.clear()


func test_spring_tide_range() -> void:
	Tide.set_harmonics(_r.tide_harmonics)
	assert_almost_eq(Tide.datum(), 2.2, 0.001, "chart datum 2.2 m below MSL")
	var hi: float = -INF
	var lo: float = INF
	for i: int in 365 * 24 * 10:  # a year at 6 game minutes
		var h: float = Tide.height(i * 360.0)
		hi = maxf(hi, h)
		lo = minf(lo, h)
	assert_almost_eq(hi - lo, 4.4, 0.1, "range %.2f m" % (hi - lo))


func test_cedar_pass_peak_current_drifts_the_boat() -> void:
	RegionLoader.load_region(RegionIndex.path_for(ID))
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Clock.game_time = _peak_flood()
	assert_gt(Tide.norm_rate(Clock.game_time), 0.97, "a strong flood in the first days")
	var into: Vector2 = Vector2(sin(deg_to_rad(135.0)), -cos(deg_to_rad(135.0)))
	var f: Vector2 = RegionLoader.current_field.field(CEDAR_PASS)
	assert_almost_eq(f.length(), 2.06, 0.05, "peak flood map %.2f m/s" % f.length())
	Wind.main = Wind.new(SEED, 0.0, 0.0, 0.0)
	var bp := BoatPhysics.new(load(BOAT_CONFIG) as BoatConfig)
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	bp.pos = CEDAR_PASS
	bp.heading = wrapf(atan2(into.x, -into.y) + PI * 0.5, 0.0, TAU)
	for i: int in roundi(240.0 / DT):
		bp.step(DT)
		bp.pos = CEDAR_PASS
	var sog: Vector2 = bp.world_velocity()
	assert_almost_eq(sog.length() / KN, 4.0, 0.2, "drift %.2f kn" % (sog.length() / KN))
	assert_gt(sog.normalized().dot(into), 0.97)
	var open_water: Vector2 = RegionLoader.current_field.field(Vector2(3000.0, -3000.0))
	assert_almost_eq(open_water.length(), 0.1, 0.02, "open water 0.1 m/s")
	Wind.main = null
	RegionLoader.clear()


func test_no_coral_and_kelp_along_rocky_shores() -> void:
	RegionLoader.load_region(RegionIndex.path_for(ID))
	var rc: Rect2 = _r.rect()
	var px: float = _r.px_m
	var w: int = roundi(rc.size.x / px)
	var kelp: int = 0
	var kelp_near_shore: int = 0
	var coral: int = 0
	var mud: int = 0
	for y: int in range(0, w, 2):
		for x: int in range(0, w, 2):
			var p: Vector2 = rc.position + Vector2(x + 0.5, y + 0.5) * px
			var c: int = Seabed.bottom_code(p)
			if c == Seabed.CODE_CORAL:
				coral += 1
			elif c == Seabed.CODE_MUD:
				mud += 1
			elif c == Seabed.CODE_WEED:
				kelp += 1
				if kelp % 25 == 0 and _near_rock_or_land(p, 70.0):
					kelp_near_shore += 1
	assert_eq(coral, 0, "no coral anywhere")
	assert_gt(kelp, 500, "kelp beds")
	assert_gt(kelp_near_shore, kelp / 25 * 9 / 10, "kelp lies along the shores")
	assert_gt(mud, kelp, "mud on the deeper floor")
	RegionLoader.clear()


func test_island_builders() -> void:
	RegionLoader.load_region(RegionIndex.path_for(ID))
	var root := Node3D.new()
	add_child_autofree(root)
	for id: StringName in [&"shaw", &"glacier"]:
		var isl := Island.new()
		isl.data = _r.island(id)
		root.add_child(isl)
	var shaw: Island = root.get_child(0) as Island
	var fjord: Island = root.get_child(1) as Island
	assert_not_null(shaw.get_node_or_null(^"Terrain"))
	var seals: int = 0
	for c: Node in shaw.get_children():
		if c.name.begins_with("Seal"):
			seals += 1
	assert_between(seals, 6, 14, "seals hauled out on Shaw Rocks")
	var s := IslandShapes.shape(_r.island(&"glacier")) as IslandShapes.FjordShape
	var head: Vector2 = Vector2(s.centre_x(s.face_t() + 80.0), -(s.face_t() + 80.0 - s.half_len))
	assert_true(s.on_glacier(head))
	assert_gt(s.height_local(head), 20.0, "the glacier tongue stands above the water")
	for c: Node in fjord.get_children():  # #18: the floating ice is IceField's, not the island's
		assert_false(c.name.begins_with("Ice"), "no decorative ice built into the fjord")
	assert_eq(fjord.docks().size(), 1, "the Ice Bay dock")
	var ridge: float = 0.0
	for k: int in 40:
		var q := Vector2(-900.0 + k * 45.0, 0.0)
		ridge = maxf(ridge, s.height_local(q))
	assert_between(ridge, 300.0, 650.0, "ridges 300-600 m")
	assert_lt(s.height_local(Vector2(s.centre_x(1500.0), 0.0)), -30.0, "the inlet is deep")
	RegionLoader.clear()


func test_afternoon_sea_breeze() -> void:
	assert_eq(RegionLoader.sea_breeze(12.0), 0.0)
	assert_eq(RegionLoader.sea_breeze(19.0), 0.0)
	assert_almost_eq(RegionLoader.sea_breeze(15.5), 1.0, 0.001)
	RegionLoader.load_region(RegionIndex.path_for(ID))
	var w := Wind.new(SEED, deg_to_rad(315.0), 10.0 * KN, 0.0)
	RegionLoader.attach_wind(w)
	var p := Vector2(3000.0, -3000.0)  # open water
	Clock.game_time = 10.0 * 3600.0
	var morning: float = w.velocity_at(p).length()
	Clock.game_time = 15.5 * 3600.0
	var afternoon: float = w.velocity_at(p).length()
	assert_almost_eq((afternoon - morning) / KN, 4.0 * morning / (10.0 * KN), 0.3, "+4 kn")
	RegionLoader.clear()
	assert_true(w.extra_fields.is_empty(), "the breeze detaches with the region")


func test_greyer_sky() -> void:
	var sky := SkyController.new()
	add_child_autofree(sky)
	var clear: Color = sky.colors_for(40.0, 0.0, 0.0)["horizon"]
	sky.grey = float(_r.sky_palette.get("grey", 0.0))
	var grey: Color = sky.colors_for(40.0, 0.0, 0.0)["horizon"]
	assert_gt(sky.grey, 0.1)
	assert_lt(grey.s, clear.s, "less saturated")
	assert_eq(sky.colors_for(40.0, 0.0, 0.0)["fog"], grey, "the fog follows")


func test_species_and_seasons() -> void:
	RegionLoader.load_region(RegionIndex.path_for(ID))
	for id: StringName in [&"harbor_seal", &"orca", &"humpback", &"gull"]:
		assert_true(MarineLife.region_allows(id), "%s here" % id)
	for id: StringName in [&"dolphin", &"sea_turtle", &"manta", &"reef_shark", &"fish_school"]:
		assert_false(MarineLife.region_allows(id), "no warm-water %s" % id)
	var hb := load("res://data/species/humpback.tres") as SpeciesData
	assert_eq(MarineLife.species_seasons(hb), PackedStringArray(["summer"]))
	var orca := load("res://data/species/orca.tres") as SpeciesData
	assert_gte(orca.min_boat_distance_m, 100.0)
	assert_gte(orca.depth_range_m.x, 30.0)
	var seal := load("res://data/species/harbor_seal.tres") as SpeciesData
	assert_eq(seal.group_size, Vector2i(3, 8))
	RegionLoader.clear()


func test_a_snapshot_loads_back_into_the_region() -> void:
	RegionIndex.play_id = ID
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	RegionIndex.play_id = &""
	add_child_autofree(w)
	var region: RegionData = w.get("region") as RegionData
	assert_eq(region.id, ID, "the F2 / --region choice loads the Northern Sound")
	var boat: PlayerBoat = w.call("boat")
	boat.physics.pos = Vector2(1000.0, -500.0)
	var snap: Dictionary = SimSnapshot.capture(w)
	assert_eq(snap["region"], String(ID))
	w.free()
	var w2: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w2.set("region_path", SimSnapshot.region_path(snap))
	add_child_autofree(w2)
	SimSnapshot.restore(w2, snap)
	assert_eq((w2.get("region") as RegionData).id, ID, "the save loads back into it")
	var b2: PlayerBoat = w2.call("boat")
	assert_almost_eq(b2.physics.pos.x, 1000.0, 0.01)
	assert_eq(w2.get("islands").size(), _r.islands.size())


func test_brash_is_drawn_at_the_glacier() -> void:
	# #18: the decorative ice is gone from the island; the field's brash (a plain World shows it,
	# with no contact ice) is what the glacier shows now.
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", RegionIndex.path_for(ID))
	add_child_autofree(w)
	w.set_physics_process(false)
	var f := w.get("ice_field") as IceField
	assert_not_null(f, "the glacier calves, so the World has a field")
	assert_false(f.contact_on, "a plain World: brash only")
	assert_gt(f.brash.size(), 20, "brash fills the water near the face")
	var v := w.find_child("IceVisuals", true, false) as IceVisuals
	assert_not_null(v)
	var face: Vector2 = f.face_point(0)
	v.set_process(false)
	v.set_camera_position(Vector3(face.x, 15.0, face.y))
	v.update(Vector3(face.x, 15.0, face.y), 1.0 / 60.0)
	assert_gt(v.drawn(IceVisuals.Slot.BRASH), 0, "brash is drawn from a camera at the face")
	assert_eq(v.drawn(IceVisuals.Slot.BERGY_NEAR) + v.drawn(IceVisuals.Slot.BERGY_FAR), 0)


func test_the_glacier_front_is_ice_and_the_side_walls_are_rock() -> void:
	# #18: the steep triangles of the ice cliff straddle the glacier's edge; each is ice when its
	# top is on the glacier. Real rock on the inlet's side walls stays rock.
	var s := IslandShapes.shape(_r.island(&"glacier")) as IslandShapes.FjordShape
	var tris: Array[Array] = []
	var color_fn: Callable = func(
		a: Vector3, b: Vector3, c: Vector3, r: RandomNumberGenerator
	) -> Color:
		var col: Color = FjordBuilder.ground_color(s, a, b, c, r)
		tris.append([a, b, c, col])
		return col
	var hw: float = IslandShapes.FjordShape.LAND_HALF_W + FjordBuilder.MARGIN_M
	var z0: float = s.half_len - (s.length() + FjordBuilder.UP_VALLEY_M)
	var z1: float = s.half_len + IslandShapes.FjordShape.LAND_BEHIND_M + FjordBuilder.MARGIN_M
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	RockyFirBuilder.grid_mesh(
		s.height_local, Rect2(-hw, z0, hw * 2.0, z1 - z0), FjordBuilder.CELL_M, color_fn, rng, -80.0
	)
	var wall: int = 0
	var wall_rock: int = 0
	var blue: int = 0
	var side_rock: int = 0
	for t: Array in tris:
		var pts: Array[Vector3] = [t[0], t[1], t[2]]
		pts.sort_custom(func(u: Vector3, v: Vector3) -> bool: return u.y > v.y)
		var col: Color = t[3]
		var top := Vector2(pts[0].x, pts[0].z)
		var along: float = s.along(top)
		var front_band: bool = along > s.face_t() and along < s.face_t() + 60.0
		if front_band and s.on_glacier(top) and pts[0].y > 2.0 and pts[2].y < pts[0].y - 6.0:
			wall += 1
			if col.b - col.r < 0.1 and col.r < 0.8:  # rock is dark grey; snow-white is ice too
				wall_rock += 1
			elif col.b - col.r > 0.25:
				blue += 1
		elif along < s.face_t() - 60.0 and pts[0].y > 4.0 and s.inlet_edge(top) < 60.0:
			if col.b <= col.r:
				side_rock += 1
	assert_gt(wall, 20, "the front wall has steep triangles above the water")
	assert_eq(wall_rock, 0, "no triangle of the front wall above the water is rock")
	assert_gt(blue, wall / 10, "blue facets among the white ones")
	assert_lt(blue, wall * 6 / 10, "mostly white, not a regular pattern of blue")
	assert_gt(side_rock, 20, "the inlet's side walls are still rock")


func _dock(id: StringName) -> DockData:
	for dd: DockData in _r.docks:
		if dd.id == id:
			return dd
	return null


func _peak_flood() -> float:
	Tide.set_harmonics(_r.tide_harmonics)
	var best: float = 0.0
	var best_t: float = 0.0
	for m: int in 3 * 24 * 60:
		var n: float = Tide.norm_rate(m * 60.0)
		if n > best:
			best = n
			best_t = m * 60.0
	return best_t


func _near_rock_or_land(p: Vector2, r: float) -> bool:
	for k: int in 16:
		for f: float in [0.25, 0.5, 1.0]:
			var c: int = Seabed.bottom_code(p + Vector2.from_angle(TAU * k / 16.0) * r * f)
			if c == Seabed.CODE_LAND or c == Seabed.CODE_ROCK:
				return true
	return false
