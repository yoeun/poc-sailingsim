extends GutTest
## Ticket 20: ChartData soundings, symbols and labels from region data; ChartView's world/view
## mapping, and a shoal in the same place in every chart view.

const W: int = 40
const PX: float = 5.0
const SHOAL := Vector2i(17, 22)  # pixel of the single 1.2 m shoal
const LAND := Rect2i(2, 2, 8, 8)  # land pixels (code 0, stored 5 m deep: the code decides)

var _r: RegionData


func before_each() -> void:
	ChartData.clear_cache()
	_r = RegionData.new()
	_r.size_m = Vector2(W, W) * PX
	_r.px_m = PX
	var depth := PackedByteArray()
	var bottom := PackedByteArray()
	for y: int in W:
		for x: int in W:
			var d: float = 30.0
			var code: int = Seabed.CODE_SAND
			if Vector2i(x, y) == SHOAL:
				d = 1.2
			elif LAND.has_point(Vector2i(x, y)):
				d = 5.0
				code = Seabed.CODE_LAND
			var cm: int = roundi((d + Seabed.DEPTH_OFFSET_M) * 100.0)
			depth.append_array(PackedByteArray([cm >> 8, cm & 0xff]))
			bottom.append(code)
	Seabed.set_maps(_r, W, W, depth, bottom, 1, 1, PackedByteArray([255]))


func after_all() -> void:
	Seabed.unload()
	ChartData.clear_cache()


## World position of a pixel's centre.
func _px_centre(p: Vector2i) -> Vector2:
	return _r.rect().position + (Vector2(p) + Vector2(0.5, 0.5)) * PX


func test_shoal_sounding() -> void:
	var cd := ChartData.new()
	cd.build(_r)
	var want: Vector2 = _px_centre(SHOAL)
	var found: bool = false
	for e: Dictionary in cd.soundings_60m:
		if absf(float(e["depth"]) - 1.2) < 0.01 and (e["p"] as Vector2).distance_to(want) <= 2.5:
			found = true
	assert_true(found, "a 1.2 m sounding at the shoal pixel's centre")
	# the coarser levels keep the shoal as their cell's shallowest
	for lv: int in [1, 2]:
		var hit: bool = false
		for e: Dictionary in cd.soundings(lv):
			hit = hit or absf(float(e["depth"]) - 1.2) < 0.01
		assert_true(hit, "level %d keeps the shoal" % lv)


func test_land_has_no_soundings() -> void:
	var cd := ChartData.new()
	cd.build(_r)
	var land := Rect2(_r.rect().position + Vector2(LAND.position) * PX, Vector2(LAND.size) * PX)
	for lv: int in 3:
		for e: Dictionary in cd.soundings(lv):
			assert_false(land.has_point(e["p"]), "no sounding on land at %s" % e["p"])
			assert_gt(float(e["depth"]), ChartStyle.SOUNDING_MIN_M)
	# 4 x 4 cells of 60 m over 200 m: one sounding each, except the cell that holds land
	# (pixels 0-11 hold the land block; no soundings crowd the shore), less the one inner cell of
	# flat deep water that ChartData thins out (ticket 100: FLAT_EVERY)
	assert_eq(cd.soundings_60m.size(), 14)


func test_marks_become_symbols() -> void:
	var labels: Array[String] = ["2", "3", "Calder Light"]
	var kinds: Array[MarkData.Kind] = [
		MarkData.Kind.RED_NUN, MarkData.Kind.GREEN_CAN, MarkData.Kind.LIGHTHOUSE
	]
	for i: int in 3:
		var m := MarkData.new()
		m.kind = kinds[i]
		m.label = labels[i]
		m.position = Vector2(10.0 * i, -20.0)
		_r.marks.append(m)
	var a := AnchorageData.new()
	a.id = &"bay"
	a.display_name = "The Bay"
	_r.anchorages.append(a)
	var isl := IslandData.new()
	isl.display_name = "Test Cay"
	isl.type = IslandData.Type.HIGH
	_r.islands.append(isl)
	var cd := ChartData.new()
	cd.build(_r)
	for i: int in 3:
		var e: Dictionary = cd.symbols[i]
		assert_eq(e["kind"], ChartData.mark_kind(kinds[i]))
		assert_eq(e["label"], labels[i])
		assert_eq(e["p"], Vector2(10.0 * i, -20.0))
	assert_eq(cd.symbols[0]["kind"], &"red_nun")
	assert_eq(cd.symbols[3]["kind"], &"anchorage")
	assert_eq(cd.labels[0]["text"], "Test Cay")
	assert_eq(cd.labels[0]["size"], ChartStyle.LABEL_BIG_PX)


func _view(m_per_px: float, rot: float, center: Vector2) -> ChartView:
	var v := ChartView.new()
	v.size = Vector2(200, 200)
	v.m_per_px = m_per_px
	v.rotation_rad = rot
	v.center = center
	autofree(v)
	return v


func test_world_view_round_trip() -> void:
	for rot: float in [0.0, 1.0]:
		var v := _view(4.0, rot, Vector2(-37.0, 12.5))
		for q: Vector2 in [Vector2(0, 0), Vector2(13.3, 187.0), Vector2(100, 100), Vector2(199, 3)]:
			assert_almost_eq(v.world_to_view(v.view_to_world(q)), q, Vector2(0.01, 0.01))
	var n := _view(4.0, 0.0, Vector2.ZERO)
	# north up: north (-z) is up, east (+x) is right
	assert_almost_eq(n.world_to_view(Vector2(0, -40)), Vector2(100, 90), Vector2(1e-4, 1e-4))
	assert_almost_eq(n.world_to_view(Vector2(40, 0)), Vector2(110, 100), Vector2(1e-4, 1e-4))
	# boat-up: rotation -psi puts the bow up
	var psi: float = deg_to_rad(250.0)
	var b := _view(4.0, -psi, Vector2.ZERO)
	var bow := Vector2(sin(psi), -cos(psi)) * 40.0
	assert_almost_eq(b.world_to_view(bow), Vector2(100, 90), Vector2(1e-3, 1e-3))


## Spec acceptance: the shoal is drawn (base layer texel, sounding) at its true position in the
## depth chart (boat-up, 4 m/px), the full chart (20 m/px) and the anchoring zoom (1.5 m/px).
func test_shoal_same_place_everywhere() -> void:
	var cd := ChartData.new()
	cd.build(_r)
	var truth: Vector2 = _px_centre(SHOAL)
	var atlas_px: Vector2 = (truth - Seabed.rect().position) / ChartBaseBaker.ATLAS_M_PER_PX
	var sounding: Vector2 = Vector2.INF
	for e: Dictionary in cd.soundings_60m:
		if absf(float(e["depth"]) - 1.2) < 0.01:
			sounding = e["p"]
	var views: Array[ChartView] = [
		_view(4.0, -deg_to_rad(250.0), Vector2(-20.0, 30.0)),
		_view(20.0, 0.0, Vector2.ZERO),
		_view(1.5, -0.4, truth + Vector2(30.0, -20.0)),
	]
	for v: ChartView in views:
		var drawn: Vector2 = v.base_transform() * atlas_px
		assert_lt(
			v.view_to_world(drawn).distance_to(truth),
			ChartBaseBaker.ATLAS_M_PER_PX,
			"base layer at %.1f m/px" % v.m_per_px
		)
		var sq: Vector2 = v.world_to_view(sounding)
		assert_lt(v.view_to_world(sq).distance_to(truth), ChartBaseBaker.ATLAS_M_PER_PX)


func test_sounding_level_and_text() -> void:
	assert_eq(ChartData.level_for(4.0), 1, "depth chart: 240 m cells")
	assert_eq(ChartData.level_for(1.5), 0, "anchoring zoom: 60 m cells")
	assert_eq(ChartData.level_for(20.0), 2, "full chart: 960 m cells")
	assert_eq(ChartStyle.sounding_text(4.23), "4.2")
	assert_eq(ChartStyle.sounding_text(23.7), "23")


func test_culling_lookup() -> void:
	var cd := ChartData.new()
	cd.build(_r)
	var truth: Vector2 = _px_centre(SHOAL)
	var idx: PackedInt32Array = cd.soundings_in(0, Rect2(truth - Vector2(5, 5), Vector2(10, 10)))
	assert_eq(idx.size(), 1)
	assert_almost_eq(float(cd.soundings_60m[idx[0]]["depth"]), 1.2, 0.01)
	assert_eq(cd.soundings_in(0, _r.rect()).size(), cd.soundings_60m.size())
