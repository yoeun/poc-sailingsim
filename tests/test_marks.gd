extends GutTest
## Issue #91: the navigation marks of the default region, the Calder Islands (MarkPlacer, baked
## into the region file), their meshes, and their lights (Mark, MarksLayer).

const NM: float = 1852.0
const ATOLLS: Array[StringName] = [&"blue_lagoon", &"turtle_reef"]

var _r: RegionData
var _clock: Dictionary


func before_all() -> void:
	_r = RegionLoader.load_region(RegionIndex.default_path())


func after_all() -> void:
	RegionLoader.clear()


func before_each() -> void:
	_clock = Clock.to_dict()


func after_each() -> void:
	Clock.from_dict(_clock)
	Waves.tide_m = 0.0


func _marks(island: StringName, kind: MarkData.Kind) -> Array[MarkData]:
	var out: Array[MarkData] = []
	var prefix: String = "%s_%s_" % [island, String(MarkData.Kind.keys()[kind]).to_lower()]
	for m: MarkData in _r.marks:
		if m.kind == kind and String(m.id).begins_with(prefix):
			out.append(m)
	return out


func _atoll(id: StringName) -> IslandShapes.AtollShape:
	return IslandShapes.shape(_r.island(id)) as IslandShapes.AtollShape


## World point of the pass centreline at d metres outside the ring line, and the unit
## direction out to sea.
func _pass_at(s: IslandShapes.AtollShape, d: float) -> Array[Vector2]:
	var l: Vector2 = s.pass_dir * (s.radius_at(s.pass_phi) + d)
	var w: Vector3 = s.world * Vector3(l.x, 0.0, l.y)
	var o: Vector3 = s.world.basis * Vector3(s.pass_dir.x, 0.0, s.pass_dir.y)
	return [Vector2(w.x, w.z), Vector2(o.x, o.z).normalized()]


func test_blue_lagoon_pass_red_right_returning() -> void:
	var reds: Array[MarkData] = _marks(&"blue_lagoon", MarkData.Kind.RED_NUN)
	var greens: Array[MarkData] = _marks(&"blue_lagoon", MarkData.Kind.GREEN_CAN)
	assert_eq(reds.size(), 2, "two red nuns")
	assert_eq(greens.size(), 2, "two green cans")
	for id: StringName in ATOLLS:
		var s: IslandShapes.AtollShape = _atoll(id)
		var pv: Array[Vector2] = _pass_at(s, s.REEF_OUT)
		var fwd: Vector2 = -pv[1]  # entering from sea
		var stb: Vector2 = MarkPlacer.starboard(fwd)
		for m: MarkData in _marks(id, MarkData.Kind.RED_NUN):
			assert_gt((m.position - pv[0]).dot(stb), 15.0, "%s to starboard entering" % m.id)
			assert_true(int(m.label) % 2 == 0, "red marks are even")
			assert_eq(m.light, "Fl R 4s")
		for m: MarkData in _marks(id, MarkData.Kind.GREEN_CAN):
			assert_lt((m.position - pv[0]).dot(stb), -15.0, "%s to port entering" % m.id)
			assert_true(int(m.label) % 2 == 1, "green marks are odd")
			assert_eq(m.light, "Fl G 4s")


func test_pass_buoys_22_m_off_the_centreline() -> void:
	var s: IslandShapes.AtollShape = _atoll(&"blue_lagoon")
	var pv: Array[Vector2] = _pass_at(s, 0.0)
	var across := Vector2(-pv[1].y, pv[1].x)
	for kind: MarkData.Kind in [MarkData.Kind.RED_NUN, MarkData.Kind.GREEN_CAN]:
		for m: MarkData in _marks(&"blue_lagoon", kind):
			assert_almost_eq(absf((m.position - pv[0]).dot(across)), 22.0, 0.5, str(m.id))


func test_safe_water_outside_each_pass() -> void:
	for id: StringName in ATOLLS:
		var s: IslandShapes.AtollShape = _atoll(id)
		var pv: Array[Vector2] = _pass_at(s, s.REEF_OUT)
		var safe: Array[MarkData] = _marks(id, MarkData.Kind.SAFE_WATER)
		assert_eq(safe.size(), 1, "%s safe water" % id)
		for m: MarkData in safe:
			var out: float = (m.position - pv[0]).dot(pv[1])
			assert_between(out, 0.0, 300.0, "%s within 300 m outside the pass" % id)
			assert_eq(m.light, "Mo(A) W 8s")


func test_one_lighthouse_on_the_northern_motu() -> void:
	var lights: Array[MarkData] = []
	for m: MarkData in _r.marks:
		if m.kind == MarkData.Kind.LIGHTHOUSE:
			lights.append(m)
	assert_eq(lights.size(), 1, "exactly one lighthouse")
	var bl: IslandData = _r.island(&"blue_lagoon")
	var m: MarkData = lights[0]
	assert_eq(m.light, "Fl W 10s")
	assert_true(String(m.id).begins_with("blue_lagoon_"))
	assert_lt(m.position.y, bl.position.y - bl.radius_m * 0.8, "north of the lagoon")
	assert_lt(absf(m.position.x - bl.position.x), bl.radius_m * 0.3, "on the north side")
	assert_gt(IslandShapes.height(bl.type, bl, m.position), 0.5, "on a dry motu")
	assert_eq(_marks(&"turtle_reef", MarkData.Kind.ISOLATED_DANGER).size(), 1, "Turtle Reef danger")
	assert_eq(_marks(&"turtle_reef", MarkData.Kind.ISOLATED_DANGER)[0].light, "Fl(2) W 5s")


func test_moorings_practice_and_anchorage_marks() -> void:
	var moorings: Array[MarkData] = _marks(&"blue_lagoon", MarkData.Kind.MOORING)
	assert_eq(moorings.size(), 9)
	for i: int in moorings.size():
		assert_eq(moorings[i].id, StringName("blue_lagoon_mooring_%d" % (i + 1)))
		var d: float = Seabed.depth_below_lat(moorings[i].position)
		assert_between(d, 4.0, 9.0, "%s depth %.1f" % [moorings[i].id, d])
		assert_eq(moorings[i].light, "", "unlit")
	var practice: Array[MarkData] = _marks(&"blue_lagoon", MarkData.Kind.PRACTICE)
	assert_eq(practice.size(), 3)
	for i: int in 3:
		var side: float = practice[i].position.distance_to(practice[(i + 1) % 3].position)
		assert_almost_eq(side, 200.0, 0.5, "a 200 m triangle")
	assert_eq(_marks(&"turtle_reef", MarkData.Kind.PRACTICE).size(), 0, "Blue Lagoon only")
	var anchor: Array[MarkData] = _marks(&"blue_lagoon", MarkData.Kind.ANCHORAGE)
	assert_eq(anchor.size(), 1)
	assert_eq(anchor[0].position, _r.anchorage(&"blue_lagoon_inside").position)


func test_docks_have_a_lit_mark_and_an_anchorage() -> void:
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


func test_harbour_approach_pairs() -> void:
	for d: IslandData in _r.islands:
		if d.type != IslandData.Type.HARBOR:
			continue
		assert_eq(_marks(d.id, MarkData.Kind.RED_NUN).size(), 1, "%s red" % d.id)
		assert_eq(_marks(d.id, MarkData.Kind.GREEN_CAN).size(), 1, "%s green" % d.id)
	var calder: Array[MarkData] = _marks(&"port_calder", MarkData.Kind.BREAKWATER_LIGHT)
	assert_eq(calder.size(), 2, "the two breakwater lights")
	var lights: Array[String] = [calder[0].light, calder[1].light]
	lights.sort()
	assert_eq(lights, ["Fl G 3s", "Fl R 3s"] as Array[String])


func test_ids_unique_and_floating_marks_in_deep_water() -> void:
	for path: String in [RegionIndex.default_path(), RegionIndex.path_for(&"northwest")]:
		var r: RegionData = RegionLoader.load_region(path)
		var seen: Dictionary = {}
		for m: MarkData in r.marks:
			assert_ne(m.id, &"", "every mark has an id")
			assert_false(seen.has(m.id), "%s unique" % m.id)
			seen[m.id] = true
			if Mark.is_floating(m.kind):
				var d: float = Seabed.depth_below_lat(m.position)
				assert_gte(d, 2.0, "%s %s: %.1f m at the lowest tide" % [r.id, m.id, d])
	RegionLoader.load_region(RegionIndex.default_path())


func test_mark_meshes_under_300_triangles() -> void:
	for k: int in MarkData.Kind.size():
		var d := MarkData.new()
		d.kind = k as MarkData.Kind
		d.light = "Fl R 4s"
		var tris: int = LowPoly.triangle_count(Mark.mesh_for(d))
		assert_between(tris, 4, 300, "%s: %d triangles" % [MarkData.Kind.keys()[k], tris])


func _layer() -> MarksLayer:
	var layer := MarksLayer.new()
	add_child_autofree(layer)
	layer.setup(_r, func(_p: Vector2) -> float: return 1.0)
	return layer


func test_layer_makes_every_mark() -> void:
	var layer: MarksLayer = _layer()
	assert_eq(layer.marks.size(), _r.marks.size())
	var lh: Mark = null
	for m: Mark in layer.marks:
		if m.data.kind == MarkData.Kind.LIGHTHOUSE:
			lh = m
	assert_not_null(lh)
	assert_almost_eq(lh.position.y, 1.0, 1e-6, "a fixed mark stands on the ground")
	assert_almost_eq(lh.lit_range_m, 12.0 * NM, 1.0, "lighthouse 12 nm")
	assert_not_null(lh.get_node_or_null(^"Omni"), "only the lighthouse has a real light")
	var reds: int = 0
	for m: Mark in layer.marks:
		if m.data.kind == MarkData.Kind.RED_NUN:
			reds += 1
			assert_null(m.get_node_or_null(^"Omni"))
			assert_almost_eq(m.lit_range_m, 3.0 * NM, 1.0, "buoys 3 nm")
	assert_gt(reds, 4)


func test_lights_flash_at_night_only() -> void:
	var layer: MarksLayer = _layer()
	var lh: Mark = null
	for m: Mark in layer.marks:
		if m.data.kind == MarkData.Kind.LIGHTHOUSE:
			lh = m
	Clock.game_time = 12.0 * 3600.0
	var on_noon: int = 0
	for i: int in 100:
		Clock.sim_time = i * 0.1
		layer.update(0.1)
		on_noon += 1 if lh.light_on else 0
	assert_eq(on_noon, 0, "dark at noon")
	Clock.game_time = 0.5 * 3600.0
	var on: int = 0
	var n: int = 2000
	for i: int in n:
		Clock.sim_time = 100.0 + i * 0.01
		layer.update(0.01)
		on += 1 if lh.light_on else 0
		var want: bool = LightChar.is_on(lh.data.light, Clock.sim_time + lh.phase_s)
		assert_eq(lh.light_on, want, "follows Fl W 10s at %.2f" % Clock.sim_time)
		if lh.light_on != want:
			break
	assert_almost_eq(on * 0.01, 2.0, 0.05, "1 s of light every 10 s")
	layer.force_lit = 0
	layer.update(0.0)
	assert_false(lh.light_on)


func test_neighbouring_buoys_do_not_flash_together() -> void:
	var phases: Array[float] = []
	for m: MarkData in _marks(&"blue_lagoon", MarkData.Kind.RED_NUN):
		phases.append(Mark.phase_for(m))
	for m: MarkData in _marks(&"blue_lagoon", MarkData.Kind.GREEN_CAN):
		phases.append(Mark.phase_for(m))
	var distinct: Dictionary = {}
	for p: float in phases:
		assert_between(p, 0.0, 4.0)
		distinct[snappedf(p, 0.01)] = true
	assert_gt(distinct.size(), 2, "seeded phases differ")


func test_buoys_bob_and_fixed_marks_stand() -> void:
	var layer: MarksLayer = _layer()
	Waves.tide_m = 0.3
	var buoy: Mark = null
	var fixed: Mark = null
	for m: Mark in layer.marks:
		if m.data.kind == MarkData.Kind.SAFE_WATER and buoy == null:
			buoy = m
		if m.data.kind == MarkData.Kind.BREAKWATER_LIGHT:
			fixed = m
	for i: int in 240:
		Waves.time = i / 60.0
		layer.update(1.0 / 60.0)
	var h: float = Waves.height(buoy.data.position)
	assert_almost_eq(buoy.position.y, h, 0.6, "the buoy rides the sea (tide included)")
	assert_gt(buoy.position.y, 0.3 - 2.0)
	assert_almost_eq(fixed.position.y, 1.0, 1e-6, "a breakwater light does not move")
