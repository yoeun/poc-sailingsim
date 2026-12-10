extends GutTest
## Issue #114: LayoutMap's mapping rule, tools/scale_region.gd (LayoutScaler) on copies, and the
## shipped layouts: gaps, jets, wind at the harbours, leg lengths, satellite points, deep water
## down the middle of every Calder main route.

const PLANS: String = "res://tools/layout_plans/"
const TMP: String = "user://test_scale_region/"
const NM: float = 1852.0


func after_all() -> void:
	Seabed.unload()


## The default region (the Calder Islands); no region id in code (test_region_format).
static func _calder() -> String:
	return String(RegionIndex.default_id())


func _region(id: String) -> RegionData:
	return (
		ResourceLoader.load(
			RegionIndex.path_for(StringName(id)), "", ResourceLoader.CACHE_MODE_IGNORE_DEEP
		)
		as RegionData
	)


func _plan(id: String) -> Dictionary:
	return LayoutScaler.read_plan(PLANS + id + "_v2.json")


# --- LayoutMap ---


func test_owned_point_keeps_its_offset() -> void:
	var r: RegionData = _region(_calder())
	var m: LayoutMap = LayoutMap.for_region(r, 1)
	var old_palm := Vector2(2600, -1800)
	var dock_old: Vector2 = old_palm + Vector2(-80, 0)
	assert_eq(m.owner_of(dock_old), &"palm_cay")
	var palm: Vector2 = r.island(&"palm_cay").position
	assert_lt(m.map_point(dock_old).distance_to(palm + Vector2(-80, 0)), 0.01, "offset kept")


func test_open_water_scales() -> void:
	var m: LayoutMap = LayoutMap.for_region(_region(_calder()), 1)
	assert_eq(m.owner_of(Vector2(1354, 278)), &"")
	assert_lt(m.map_point(Vector2(1354, 278)).distance_to(Vector2(812.4, 166.8)), 0.01)


func test_group_and_hand_moves() -> void:
	var r: RegionData = _region("northwest")
	var m: LayoutMap = LayoutMap.for_region(r, 1)
	var old_vec: Vector2 = Vector2(-300, -2680) - Vector2(-2200, -1500)
	var new_vec: Vector2 = r.island(&"otter").position - r.island(&"cedar").position
	assert_lt(new_vec.distance_to(old_vec), 0.01, "Cedar and Otter keep their vector")
	assert_lt(r.island(&"cedar").position.distance_to(Vector2(-1700, -664)), 1.0)
	var mv: Array = _plan("northwest")["moves"]["islet_6"]
	assert_eq(r.island(&"islet_6").position, Vector2(mv[0], mv[1]), "a moves entry wins")
	assert_eq(m.island_delta(&"islet_6"), Vector2(mv[0], mv[1]) - Vector2(2129, 1233))


func test_two_entries_compose_and_identity() -> void:
	var r := RegionData.new()
	var d := IslandData.new()
	d.id = &"a"
	d.position = Vector2(1000, 0)
	d.radius_m = 100.0
	r.islands = [d]
	var e1: Dictionary = {
		"to": 2,
		"factor": 0.5,
		"centre": Vector2.ZERO,
		"attach_m": 200.0,
		"islands": {"a": {"from": Vector2(1000, 0), "to": Vector2(500, 0)}},
	}
	var e2: Dictionary = {
		"to": 3,
		"factor": 0.5,
		"centre": Vector2.ZERO,
		"attach_m": 200.0,
		"islands": {"a": {"from": Vector2(500, 0), "to": Vector2(250, 0)}},
	}
	r.layout_moves = [e1, e2]
	r.layout_version = 3
	var m: LayoutMap = LayoutMap.for_region(r, 1)
	assert_eq(m.map_point(Vector2(1150, 0)), Vector2(400, 0), "owned twice: +(-500) then +(-250)")
	assert_eq(m.map_point(Vector2(0, 4000)), Vector2(0, 1000), "free twice: x 0.25")
	assert_eq(LayoutMap.for_region(r, 2).map_point(Vector2(0, 4000)), Vector2(0, 2000), "from 2")
	assert_true(LayoutMap.for_region(r, 3).is_identity())
	assert_eq(LayoutMap.for_region(r, 3).map_point(Vector2(7, 9)), Vector2(7, 9))


# --- the tool ---


## A copy of the shipped region set back to layout 1 (positions as they are now).
func _copy_as_v1(id: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TMP))
	var r: RegionData = _region(id).duplicate(true) as RegionData
	r.layout_version = 1
	r.layout_moves = []
	var path: String = TMP + id + ".tres"
	assert_eq(ResourceSaver.save(r, path), OK)
	return path


func test_tool_on_copies() -> void:
	for id: String in [_calder(), "northwest"]:
		var path: String = _copy_as_v1(id)
		var before: String = FileAccess.get_file_as_string(path)
		var dry := LayoutScaler.new()
		assert_eq(dry.run(path, _plan(id), true, []), "", id + " dry run")
		assert_eq(FileAccess.get_file_as_string(path), before, id + ": a dry run writes nothing")
		var sc := LayoutScaler.new()
		assert_eq(sc.run(path, _plan(id), false, []), "", id + " run")
		var after: RegionData = (
			ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as RegionData
		)
		assert_eq(after.layout_version, 2)
		assert_eq(after.layout_moves.size(), 1)
		_assert_owned_kept(_region(id), after, sc.map)
		var again := LayoutScaler.new()
		assert_string_contains(
			again.run(path, _plan(id), false, []), "refusing", id + ": not twice"
		)


## Every anchorage, hand mark and patch keeps its distance to its owner island within 1 cm.
func _assert_owned_kept(was: RegionData, now: RegionData, m: LayoutMap) -> void:
	var pairs: Array = []
	for a: AnchorageData in was.anchorages:
		pairs.append([a.position, now.anchorage(a.id).position])
	for k: int in was.marks.size():
		if not was.marks[k].generated:
			pairs.append([was.marks[k].position, now.marks[k].position])
	for k: int in was.patches.size():
		var rc: Rect2 = now.patches[k].rect
		var corner: Vector2 = rc.position - now.rect().position
		assert_almost_eq(fposmod(corner.x, 40.0), 0.0, 1e-3, "patch on the 40 m grid")
		assert_almost_eq(fposmod(corner.y, 40.0), 0.0, 1e-3, "patch on the 40 m grid")
	for pr: Array in pairs:
		var p0: Vector2 = pr[0]
		var p1: Vector2 = pr[1]
		var own: StringName = m.owner_of(p0)
		if own == &"":
			continue
		var d0: float = p0.distance_to(was.island(own).position)
		var d1: float = p1.distance_to(now.island(own).position)
		assert_almost_eq(d1, d0, 0.01, "%s keeps its distance to %s" % [p0, own])


# --- the shipped layouts ---


func test_shipped_gaps_and_jets() -> void:
	for id: String in [_calder(), "northwest"]:
		var r: RegionData = _region(id)
		assert_eq(r.layout_version, 2, id)
		var fp: Dictionary = LayoutChecks.footprints(r)
		for row: Dictionary in LayoutChecks.gap_rows(r, _plan(id), fp):
			assert_true(row["ok"], "%s %s-%s gap %.0f m" % [id, row["a"], row["b"], row["gap_m"]])
		for row: Dictionary in LayoutChecks.jet_rows(r, fp):
			assert_true(row["ok"], "%s jet %d" % [id, row["i"]])
	var nw: RegionData = _region("northwest")
	var cedar_pass: Array[Dictionary] = LayoutChecks.gap_rows(nw, _plan("northwest"))
	var seen: bool = false
	for row: Dictionary in cedar_pass:
		if row["a"] == "cedar" and row["b"] == "otter":
			seen = true
			assert_between(float(row["gap_m"]), 300.0, 420.0, "Cedar Pass")
	assert_true(seen, "Cedar Pass measured")


func test_northwest_jets() -> void:
	var r: RegionData = _region("northwest")
	var m: LayoutMap = LayoutMap.for_region(r, 1)
	var moves: Dictionary = _plan("northwest")["moves"]
	var old: Array[Vector2] = [Vector2(-1200, -700), Vector2(-150, -1300), Vector2(-900, 1300)]
	for k: int in 3:
		var i: int = k + 2
		var key: String = "current_passes/%d" % i
		var want: Vector2 = old[k] * 0.6
		if moves.has(key):
			want = LayoutScaler.vec(moves[key])
		assert_lt((r.current_passes[i]["centre"] as Vector2).distance_to(want), 0.01, key)
	var c0: Vector2 = r.current_passes[0]["centre"]
	assert_lt(
		c0.distance_to(Vector2(-1057, -2235) + m.island_delta(&"cedar")), 0.01, "Cedar Pass jet"
	)
	var c1: Vector2 = r.current_passes[1]["centre"]
	assert_lt(
		c1.distance_to(Vector2(2533, 2557) + m.island_delta(&"glacier")), 0.01, "Inlet Narrows"
	)


func test_shipped_wind_and_entrances() -> void:
	for id: String in [_calder(), "northwest"]:
		var r: RegionData = _region(id)
		Seabed.load_region(r, false)
		for row: Dictionary in LayoutChecks.wind_rows(r, _plan(id)):
			assert_true(row["ok"], "%s wind at %s %.2f" % [id, row["id"], row["factor"]])
		for row: Dictionary in LayoutChecks.entrance_depth_rows(r):
			assert_true(row["ok"], "%s depth at %s's entrance" % [id, row["id"]])
		Seabed.unload()


func test_neighbouring_harbours_close() -> void:
	var legs: Dictionary = {}
	for id: String in [_calder(), "northwest"]:
		for row: Dictionary in LayoutScaler.legs(_region(id), LayoutMap.new()):
			legs[row["a"] + "|" + row["b"]] = row["new_nm"]
			legs[row["b"] + "|" + row["a"]] = row["new_nm"]
			gut.p("%s - %s %.2f nm" % [row["a"], row["b"], row["new_nm"]])
	var pairs: Array = [
		["port_calder_cargo", "palm_cay_dock"],
		["port_calder_cargo", "isla_verde_dock"],
		["port_calder_cargo", "coral_bay_dock"],
		["port_calder_cargo", "saltwind_dock"],
		["palm_cay_dock", "saltwind_dock"],
		["isla_verde_dock", "coral_bay_dock"],
		["harlow_cargo", "cedar_dock"],
		["harlow_cargo", "otter_dock"],
		["cedar_dock", "otter_dock"],
	]
	for pr: Array in pairs:
		var key: String = str(pr[0]) + "|" + str(pr[1])
		assert_true(legs.has(key), key)
		assert_lte(float(legs.get(key, 99.0)), 1.5, key)


func test_satellite_points() -> void:
	var r: RegionData = _region(_calder())
	Seabed.load_region(r, false)
	var sc := LayoutScaler.new()
	var plan: Dictionary = _plan(_calder())
	var files: Array = plan["also"]
	for f: Variant in files:
		var text: String = FileAccess.get_file_as_string(str(f))
		var re := RegEx.create_from_string(
			"Vector2\\(\\s*(-?[0-9.e+-]+)\\s*,\\s*(-?[0-9.e+-]+)\\s*\\)"
		)
		for mt: RegExMatch in re.search_all(text):
			var p := Vector2(float(mt.get_string(1)), float(mt.get_string(2)))
			if p == Vector2.ZERO or _on_purpose_ashore(r, p):
				continue
			assert_false(Seabed.is_land(p), "%s %s in water" % [f, p])
	var spots: LessonSpots = load("res://data/lessons/spots.tres") as LessonSpots
	var pc: Vector2 = spots.spots["pc_clear"]["pos"]
	var k8: Dictionary = (load("res://data/lessons/keelboat/K8.tres") as LessonData).checker_params
	assert_lt((k8["mark1"] as Vector2 - pc).distance_to(Vector2(-136.9, -376.2)), 0.01, "K8 mark1")
	assert_lt((k8["mark2"] as Vector2 - pc).distance_to(Vector2(-273.9, -752.2)), 0.01, "K8 mark2")
	assert_almost_eq((k8["mark1"] as Vector2).distance_to(pc), 400.3, 0.5)
	assert_almost_eq((k8["mark2"] as Vector2).distance_to(pc), 800.5, 0.5)
	assert_not_null(sc)
	Seabed.unload()


## Points meant to be on land: a mark (the quiz's lighthouse) or near an island's centre (C13's
## grounding target, 50 m from Palm Cay's).
static func _on_purpose_ashore(r: RegionData, p: Vector2) -> bool:
	for m: MarkData in r.marks:
		if m.position.distance_to(p) < 1.0:
			return true
	for d: IslandData in r.islands:
		if d.position.distance_to(p) < d.radius_m * 0.5:
			return true
	return false


func test_calder_deep_channels() -> void:
	var r: RegionData = _region(_calder())
	assert_eq(r.shelf_run_m, 800.0)
	Seabed.load_region(r, false)
	var rows: Array[Dictionary] = LayoutChecks.deep_route_rows(r)
	assert_gt(rows.size(), 0, "some main routes")
	for row: Dictionary in rows:
		var at: Vector2 = row["at"]
		gut.p(
			"%s - %s: %.1f m at (%.0f, %.0f)" % [row["a"], row["b"], row["deepest_m"], at.x, at.y]
		)
		assert_true(row["ok"], "%s - %s deep mid-route" % [row["a"], row["b"]])
	Seabed.unload()
