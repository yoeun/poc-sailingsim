extends GutTest
## Ticket 64: every lesson spot (data/lessons/spots.tres) meets its constraint in the lessons'
## region: depths sampled on a 50 m grid, distances to land, reefs, islands and marks.

const GRID_M: float = 50.0

var _r: RegionData


func before_all() -> void:
	var lesson := load("res://data/lessons/keelboat/K2.tres") as LessonData  # the lessons' region
	_r = load(RegionIndex.path_for(lesson.region)) as RegionData
	Seabed.load_region(_r, false)
	Seabed.tide_fn = Callable()


func after_all() -> void:
	Seabed.unload()


## Least depth below chart datum within radius of c, or -INF on coral or land.
func _least_depth(c: Vector2, radius: float) -> float:
	var least: float = INF
	var n: int = ceili(radius / GRID_M)
	for i: int in range(-n, n + 1):
		for j: int in range(-n, n + 1):
			var o := Vector2(i * GRID_M, j * GRID_M)
			if o.length() > radius:
				continue
			var b: Seabed.Bottom = Seabed.bottom(c + o)
			if b == Seabed.Bottom.CORAL or b == Seabed.Bottom.LAND:
				return -INF
			least = minf(least, Seabed.depth_below_lat(c + o))
	return least


func _nearest_mark(c: Vector2) -> float:
	var d: float = INF
	for m: MarkData in _r.marks:
		d = minf(d, m.position.distance_to(c))
	return d


func _nearest_island_edge(c: Vector2) -> float:
	var d: float = INF
	for isl: IslandData in _r.islands:
		d = minf(d, isl.position.distance_to(c) - isl.radius_m)
	return d


func _mark(id: StringName) -> MarkData:
	for m: MarkData in _r.marks:
		if m.id == id:
			return m
	return null


func _anchorage(id: StringName) -> AnchorageData:
	for a: AnchorageData in _r.anchorages:
		if a.id == id:
			return a
	return null


func _entrance() -> Vector2:
	var s := IslandShapes.shape(_r.islands[0]) as IslandShapes.MarinaShape
	return MarinaBuilder.docks(s)[0].entrance_point


static func _bearing(a: Vector2, b: Vector2) -> float:
	return fposmod(rad_to_deg(atan2(b.x - a.x, -(b.y - a.y))), 360.0)


static func _hv(deg: float) -> Vector2:
	return Vector2(sin(deg_to_rad(deg)), -cos(deg_to_rad(deg)))


func test_every_spot_is_listed() -> void:
	for id: String in [
		"open_south",
		"open_east",
		"bl_outside_pass",
		"pc_clear",
		"pc_inside",
		"palm_bay_approach",
		"bl_moor_approach",
		"lee_shore_start",
		"lee_shore_line"
	]:
		assert_false(LessonSpots.get_spot(StringName(id)).is_empty(), id)


func test_open_south() -> void:
	var c: Vector2 = LessonSpots.pos(&"open_south")
	var e: Vector2 = _entrance()
	var d: float = c.distance_to(e)
	assert_between(d, 2500.0, 3500.0, "about 3 km from the entrance")
	assert_between(_bearing(e, c), 170.0, 215.0, "south of it")
	assert_gte(_least_depth(c, 800.0), 40.0, "40 m within 800 m")
	assert_gte(_least_depth(c, 1100.0), 20.0, "20 m within 1.1 km")
	assert_gte(_nearest_mark(c), 1100.0, "no mark within 1.1 km")
	assert_gte(_nearest_island_edge(c), 1100.0, "no island within 1.1 km")


func test_open_east() -> void:
	var c: Vector2 = LessonSpots.pos(&"open_east")
	var gate: Vector2 = (
		(_mark(&"blue_lagoon_red_nun_1").position + _mark(&"blue_lagoon_green_can_1").position)
		* 0.5
	)
	# Ticket 100: the islands moved closer, so 1.5 km west of the pass is Port Calder now: 700 m,
	# in the channel between them (10 m within 250 m, no mark within 400 m).
	assert_almost_eq(gate.x - c.x, 700.0, 50.0, "700 m west of the pass")
	assert_almost_eq(c.y, gate.y, 50.0)
	assert_gte(_least_depth(c, 250.0), 10.0, "10 m within 250 m")
	assert_gte(_nearest_mark(c), 400.0)
	assert_gte(_nearest_island_edge(c), 400.0)


func test_bl_outside_pass() -> void:
	var c: Vector2 = LessonSpots.pos(&"bl_outside_pass")
	var g1: Vector2 = (
		(_mark(&"blue_lagoon_red_nun_1").position + _mark(&"blue_lagoon_green_can_1").position)
		* 0.5
	)
	var g2: Vector2 = (
		(_mark(&"blue_lagoon_red_nun_2").position + _mark(&"blue_lagoon_green_can_2").position)
		* 0.5
	)
	var inward: float = _bearing(g1, g2)
	assert_almost_eq(c.distance_to(g1), 600.0, 10.0, "600 m outside the pass")
	assert_almost_eq(
		angle_difference(deg_to_rad(_bearing(c, g1)), deg_to_rad(inward)),
		0.0,
		0.03,
		"on the centreline"
	)
	assert_almost_eq(LessonSpots.heading_deg(&"bl_outside_pass"), 80.0, 1.0)
	assert_almost_eq(inward, 80.0, 2.0, "the pass leads in at 080")
	assert_gte(_least_depth(c, 150.0), 10.0, "open water around the start")


func test_pc_clear() -> void:
	var c: Vector2 = LessonSpots.pos(&"pc_clear")
	var e: Vector2 = _entrance()
	assert_almost_eq(c.distance_to(e), 400.0, 5.0, "400 m outside the entrance point")
	assert_almost_eq(_bearing(e, c), 250.0, 1.0, "on the entrance line")
	assert_almost_eq(LessonSpots.heading_deg(&"pc_clear"), 250.0, 0.5)
	assert_gte(_least_depth(c, 100.0), 10.0)


func test_pc_inside() -> void:
	var c: Vector2 = LessonSpots.pos(&"pc_inside")
	var s := IslandShapes.shape(_r.islands[0]) as IslandShapes.MarinaShape
	var visitor: DockData = MarinaBuilder.docks(s)[2]
	assert_almost_eq(c.distance_to(visitor.position), 60.0, 3.0, "60 m from the visitor slips")
	var to_slips: float = _bearing(c, visitor.position)
	assert_almost_eq(
		angle_difference(deg_to_rad(to_slips), deg_to_rad(LessonSpots.heading_deg(&"pc_inside"))),
		0.0,
		0.05,
		"heading toward them"
	)
	assert_gte(Seabed.depth_below_lat(c), 3.0, "in the dredged basin")


func test_palm_bay_approach() -> void:
	var c: Vector2 = LessonSpots.pos(&"palm_bay_approach")
	var lee: Vector2 = _anchorage(&"palm_cay_lee").position
	assert_almost_eq(c.distance_to(lee), 900.0, 5.0, "900 m from the anchorage")
	assert_almost_eq(_bearing(lee, c), 255.0, 1.0, "downwind (WSW) of it")
	assert_almost_eq(LessonSpots.heading_deg(&"palm_bay_approach"), 75.0, 1.0, "heading toward it")
	assert_gte(_least_depth(c, 100.0), 5.0)


func test_bl_moor_approach() -> void:
	var c: Vector2 = LessonSpots.pos(&"bl_moor_approach")
	var nearest: MarkData = null
	for m: MarkData in _r.marks:
		if m.kind == MarkData.Kind.MOORING and String(m.id).begins_with("blue_lagoon"):
			if nearest == null or m.position.distance_to(c) < nearest.position.distance_to(c):
				nearest = m
	assert_almost_eq(c.distance_to(nearest.position), 150.0, 3.0, "150 m from the nearest ball")
	var h: float = LessonSpots.heading_deg(&"bl_moor_approach")
	assert_almost_eq(
		angle_difference(deg_to_rad(_bearing(c, nearest.position)), deg_to_rad(h)),
		0.0,
		0.05,
		"heading to it (into the C9 wind, from 255)"
	)
	var lagoon: IslandData = null
	for isl: IslandData in _r.islands:
		if isl.id == &"blue_lagoon":
			lagoon = isl
	assert_lt(c.distance_to(lagoon.position), lagoon.radius_m, "inside the lagoon")
	for k: int in 31:  # clear water on the way in
		var q: Vector2 = c.lerp(nearest.position, k / 30.0)
		assert_gte(Seabed.depth_below_lat(q), 4.0)
		assert_ne(Seabed.bottom(q), Seabed.Bottom.CORAL)


func test_lee_shore() -> void:
	var line: Dictionary = LessonSpots.get_spot(&"lee_shore_line")
	var a: Vector2 = line["a"]
	var b: Vector2 = line["b"]
	assert_almost_eq(a.distance_to(b), 1000.0, 10.0, "1 km apart")
	for q: Vector2 in [a, b]:  # on the 5 m contour: 5 m here, shallower 10 m toward the island
		assert_almost_eq(Seabed.depth_below_lat(q), 5.0, 0.6)
	var start: Vector2 = LessonSpots.pos(&"lee_shore_start")
	var seg: Vector2 = Geometry2D.get_closest_point_to_segment(start, a, b)
	assert_between(start.distance_to(seg), 1000.0, 1300.0, "about 1 km off that coast")
	var downwind: Vector2 = _hv(75.0 + 180.0)
	var toward: Vector2 = (seg - start).normalized()
	assert_gt(downwind.dot(toward), 0.9, "the 075 wind blows her toward it: a lee shore")
	assert_gte(_least_depth(start, 300.0), 20.0)
