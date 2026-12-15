extends GutTest
## Issue #17: the route buoys baked on the main routes of both regions: the route list, the
## weather buoy and the float strings, their places, lights and chart, the perches.

const NORTH: String = "res://data/regions/northwest.tres"

var _calder: RegionData
var _north: RegionData
var _cfg: EncounterConfig
## region id -> {routes, marks (fresh from RouteMarks)}
var _made: Dictionary = {}


func before_all() -> void:
	_calder = load(RegionIndex.default_path()) as RegionData
	_north = load(NORTH) as RegionData
	_cfg = load(RouteMarks.CONFIG_PATH) as EncounterConfig
	for r: RegionData in [_calder, _north]:
		Seabed.load_region(r, false)
		var rm := RouteMarks.new()
		var routes: Array[Dictionary] = rm.main_routes(
			r, _cfg.route_max_nm, _cfg.route_shore_clear_m
		)
		_made[r.id] = {"routes": routes, "marks": rm.marks(r), "rm": rm}
		gut.p("%s main routes:\n%s" % [r.id, RouteMarks.describe(routes)])
	Seabed.unload()


func after_each() -> void:
	Seabed.unload()


func _pairs(r: RegionData) -> Array[String]:
	var out: Array[String] = []
	for rt: Dictionary in _made[r.id]["routes"]:
		var ids: Array[String] = [String(rt["a"]), String(rt["b"])]
		ids.sort()
		out.append("%s|%s" % ids)
	return out


func _route_marks(r: RegionData, kind: MarkData.Kind) -> Array[MarkData]:
	var out: Array[MarkData] = []
	for m: MarkData in r.marks:
		if m.kind == kind:
			out.append(m)
	return out


func _line_distance(rt: Dictionary, p: Vector2) -> float:
	return Geometry2D.get_closest_point_to_segment(p, rt["from"], rt["to"]).distance_to(p)


func test_main_routes_follow_the_rule() -> void:
	var calder: Array[String] = _pairs(_calder)
	assert_true(calder.has("isla_verde_dock|port_calder_cargo"), "Port Calder - Isla Verde")
	assert_true(calder.has("port_calder_cargo|saltwind_dock"), "Port Calder - Saltwind")
	assert_true(calder.has("coral_bay_dock|port_calder_cargo"), "Port Calder - Coral Bay")
	assert_false(calder.has("isla_verde_dock|palm_cay_dock"), "Palm Cay - Isla Verde skims Ashby")
	assert_false(
		calder.has("palm_cay_dock|port_calder_cargo"), "Port Calder - Palm Cay: Little Cay"
	)
	var north: Array[String] = _pairs(_north)
	assert_true(north.has("harlow_cargo|ice_bay_dock"), "Harlow - Ice Bay")
	assert_true(north.has("cedar_dock|harlow_cargo"), "Harlow - Cedar")
	assert_true(north.has("harlow_cargo|otter_dock"), "Harlow - Otter")
	for r: RegionData in [_calder, _north]:
		assert_gte((_made[r.id]["routes"] as Array).size(), 4, "%s: four main routes" % r.id)
		for rt: Dictionary in _made[r.id]["routes"]:
			assert_lte(float(rt["nm"]), _cfg.route_max_nm, "%s at most 2 nm" % rt["a"])
			assert_gte(float(rt["clear_m"]), _cfg.route_shore_clear_m, "%s clears" % rt["a"])


func test_baked_marks_match_a_fresh_bake() -> void:
	for r: RegionData in [_calder, _north]:
		var baked: Array[MarkData] = _route_marks(r, MarkData.Kind.SPECIAL)
		baked.append_array(_route_marks(r, MarkData.Kind.FLOAT))
		var fresh: Array = _made[r.id]["marks"]
		assert_eq(baked.size(), fresh.size(), "%s: as many as a fresh bake" % r.id)
		for i: int in mini(baked.size(), fresh.size()):
			assert_eq(baked[i].id, (fresh[i] as MarkData).id, "same ids")
			assert_almost_eq(baked[i].position, (fresh[i] as MarkData).position, Vector2.ONE * 0.01)
		# And a second fresh bake gives the same again.
		Seabed.load_region(r, false)
		var again: Array[MarkData] = RouteMarks.new().marks(r)
		for i: int in again.size():
			assert_eq(again[i].id, (fresh[i] as MarkData).id)
			assert_eq(again[i].position, (fresh[i] as MarkData).position)
		Seabed.unload()


func test_weather_buoy_and_float_strings() -> void:
	for r: RegionData in [_calder, _north]:
		var routes: Array = _made[r.id]["routes"]
		var wb: Array[MarkData] = _route_marks(r, MarkData.Kind.SPECIAL)
		assert_eq(wb.size(), 1, "%s: one weather buoy" % r.id)
		assert_eq(wb[0].id, StringName("%s_weather_buoy_1" % r.id))
		assert_eq(wb[0].light, "Fl(5) Y 20s")
		var longest: Dictionary = routes[routes.size() - 1]
		var d: float = _line_distance(longest, wb[0].position)
		assert_between(d, 149.0, 251.0, "%s: 150-250 m off the longest route" % r.id)
		var t: float = (wb[0].position - longest["from"]).dot(
			((longest["to"] as Vector2) - longest["from"]).normalized()
		)
		var len_m: float = (longest["from"] as Vector2).distance_to(longest["to"])
		assert_between(t / len_m, 0.32, 0.68, "in the middle third")
		var floats: Array[MarkData] = _route_marks(r, MarkData.Kind.FLOAT)
		var strings: Dictionary = {}
		for m: MarkData in floats:
			assert_eq(m.light, "", "floats are unlit")
			if not strings.has(m.label):
				strings[m.label] = []
			(strings[m.label] as Array).append(m)
		var want: int = int(r.route_buoys["trap_strings"])
		assert_eq(strings.size(), want, "%s: %d strings" % [r.id, want])
		var used: Dictionary = {}
		for label: String in strings:
			var s: Array = strings[label]
			assert_between(s.size(), 3, 5, "3-5 floats")
			for i: int in range(1, s.size()):
				var gap: float = (s[i] as MarkData).position.distance_to(
					(s[i - 1] as MarkData).position
				)
				assert_almost_eq(gap, 15.0, 0.1, "15 m apart")
			var best: int = -1
			var best_d: float = INF
			for k: int in routes.size():
				var dd: float = _line_distance(routes[k], (s[0] as MarkData).position)
				if dd < best_d:
					best_d = dd
					best = k
			assert_between(best_d, 55.0, 155.0, "60-150 m off a main route")
			assert_ne(best, routes.size() - 1, "not on the weather buoy's route")
			used[best] = int(used.get(best, 0)) + 1
		if want <= routes.size() - 1:
			for k: Variant in used:
				assert_eq(int(used[k]), 1, "each string on a different route")


func test_places_are_clear_and_in_their_depths() -> void:
	for r: RegionData in [_calder, _north]:
		Seabed.load_region(r, false)
		var fleet := r.traffic as TrafficFleet
		for m: MarkData in r.marks:
			if m.kind != MarkData.Kind.SPECIAL and m.kind != MarkData.Kind.FLOAT:
				continue
			var weather: bool = m.kind == MarkData.Kind.SPECIAL
			var clear: float = _cfg.quiet_m + (200.0 if weather else 0.0)
			for dd: DockData in r.docks:
				assert_gte(m.position.distance_to(dd.position), clear, "%s from %s" % [m.id, dd.id])
			for an: AnchorageData in r.anchorages:
				assert_gte(m.position.distance_to(an.position), clear, "%s from %s" % [m.id, an.id])
			var dep: float = Seabed.depth_below_lat(m.position)
			if weather:
				assert_gte(dep, 25.0, "%s at least 25 m deep" % m.id)
			else:
				assert_between(dep, 8.0, 40.0, "%s 8-40 m" % m.id)
			if fleet != null:
				for d: AiBoatData in fleet.boats:
					for line: PackedVector2Array in d.routes:
						for i: int in range(1, line.size()):
							var q: Vector2 = Geometry2D.get_closest_point_to_segment(
								m.position, line[i - 1], line[i]
							)
							assert_gte(q.distance_to(m.position), 100.0, "%s off traffic" % m.id)
			for g: MarkData in r.marks:
				if g.channel_id != &"":
					assert_gte(g.position.distance_to(m.position), 100.0, "%s off gates" % m.id)
		Seabed.unload()


func test_chart_and_channels() -> void:
	Seabed.load_region(_calder, false)
	var cd := ChartData.new()
	cd.build(_calder)
	var special: int = 0
	for e: Dictionary in cd.symbols:
		assert_ne(e["kind"], &"float", "floats are not charted")
		if e["kind"] == &"special":
			special += 1
	assert_eq(special, 1, "the weather buoy is charted (and so snappable)")
	var wb: MarkData = _route_marks(_calder, MarkData.Kind.SPECIAL)[0]
	assert_eq(
		MarkInfo.text(wb),
		"Special mark · Fl(5) Y 20s: five yellow flashes every 20 seconds · Weather buoy: keep clear"
	)
	for m: MarkData in Channels.lateral_marks():
		assert_true(
			m.kind != MarkData.Kind.SPECIAL and m.kind != MarkData.Kind.FLOAT,
			"ChannelChecker ignores the route buoys"
		)
	var ch: Dictionary = LightChar.parse("Fl(5) Y 20s")
	assert_eq((ch["pattern"] as PackedFloat32Array).size(), 10, "five flashes")
	assert_eq(ch["color"], LightChar.COLORS["Y"])


func test_perches_match_the_region() -> void:
	var wb_c: MarkData = _route_marks(_calder, MarkData.Kind.SPECIAL)[0]
	assert_eq(wb_c.perch, &"booby", "Calder: boobies on the weather buoy")
	var wb_n: MarkData = _route_marks(_north, MarkData.Kind.SPECIAL)[0]
	assert_eq(wb_n.perch, &"harbor_seal", "the Sound: a seal on the weather buoy")
	for r: RegionData in [_calder, _north]:
		var gulls: int = 0
		for m: MarkData in _route_marks(r, MarkData.Kind.FLOAT):
			if m.perch == &"gull":
				gulls += 1
		assert_eq(gulls, 1, "%s: one float with a gull" % r.id)
	# Without harbour seals in the region's list, no seal.
	var copy: RegionData = _north.duplicate()
	copy.species_ids = PackedStringArray(["orca", "gull"])
	Seabed.load_region(copy, false)
	var ms: Array[MarkData] = RouteMarks.new().marks(copy)
	Seabed.unload()
	for m: MarkData in ms:
		if m.kind == MarkData.Kind.SPECIAL:
			assert_eq(m.perch, &"", "no seal where harbor_seal is not listed")


func test_meshes_and_mark_perches() -> void:
	var cfg := load(MarksLayer.CONFIG_PATH) as MarksConfig
	Seabed.load_region(_north, false)
	var wb: Mark = Mark.new().setup(_route_marks(_north, MarkData.Kind.SPECIAL)[0], cfg, 0.0)
	add_child_autofree(wb)
	assert_true(wb.has_seal() and wb.seal_out(), "the seal hauled out")
	wb.set_seal_out(false)
	assert_false(wb.seal_out())
	assert_gt(wb.lit_range_m, 0.0, "lit")
	var fl: Mark = Mark.new().setup(_route_marks(_north, MarkData.Kind.FLOAT)[0], cfg, 0.0)
	add_child_autofree(fl)
	assert_eq(fl.lit_range_m, 0.0, "a float is unlit")
	Seabed.unload()
	Seabed.load_region(_calder, false)
	var wc: Mark = Mark.new().setup(_route_marks(_calder, MarkData.Kind.SPECIAL)[0], cfg, 0.0)
	add_child_autofree(wc)
	assert_eq(wc.perch_points().size(), 3, "three boobies")
	for k: MarkData.Kind in [MarkData.Kind.SPECIAL, MarkData.Kind.FLOAT]:
		var d := MarkData.new()
		d.kind = k
		var tris: int = LowPoly.triangle_count(Mark.mesh_for(d))
		assert_between(tris, 4, 300, "%s: %d triangles" % [MarkData.Kind.keys()[k], tris])
