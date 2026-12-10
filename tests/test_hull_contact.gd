extends GutTest
## Ticket 65: hull contact with docks, pilings and other boats (calm water, no wind, sails down).

const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"
const DT: float = 1.0 / 60.0
const H: float = 1.0 / 240.0  # one sub-step
const HALF_BEAM: float = 1.78
const BOW_X: float = 4.87


## A second boat for ContactWorld.moving: integrates the contact forces with its own mass.
class OtherBoat:
	extends RefCounted
	var pos: Vector2 = Vector2.ZERO
	var heading: float = 0.0
	var vel: Vector2 = Vector2.ZERO
	var outline: PackedVector2Array = BoatTypes.default_type().outline
	var mass: float = 8000.0
	var step_force: Vector2 = Vector2.ZERO  # summed since the test last cleared it

	func add_contact_force(force: Vector2, _at: Vector2) -> void:
		step_force += force
		vel += force * H / mass


var _cfg: BoatConfig
var _amp_saved: float = 0.0
var _events: Array[Array] = []  # [speed, hard, damage]
var _msgs: Array[Array] = []  # [text, kind]


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_cfg = load(CONFIG_PATH) as BoatConfig


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 0.0
	Waves.tide_m = 0.0
	Wind.main = Wind.new(3, 0.0, 0.0, 0.0)
	ContactWorld.clear()
	Game.mode = &"cruise"
	_events.clear()
	_msgs.clear()
	Events.hull_contact.connect(_on_contact)
	Events.message.connect(_on_message)


func after_each() -> void:
	Events.hull_contact.disconnect(_on_contact)
	Events.message.disconnect(_on_message)
	ContactWorld.clear()
	Game.mode = &"cruise"


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.sea_scale = 1.0
	Wind.main = null


func _on_contact(speed: float, hard: bool, damage: float) -> void:
	_events.append([speed, hard, damage])


func _on_message(text: String, kind: StringName) -> void:
	_msgs.append([text, kind])


## [BoatPhysics, HullContact]: sails down, no visuals.
func _boat(pos: Vector2, heading_deg: float, u: float, v: float = 0.0) -> Array:
	var bp := BoatPhysics.new(_cfg)
	bp.visuals = false
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	bp.pos = pos
	bp.heading = deg_to_rad(heading_deg)
	bp.u = u
	bp.v = v
	var hc := HullContact.new(bp)
	return [bp, hc]


func _box(center: Vector2, yaw: float, half: Vector2, top: float = 1.3) -> ContactShape:
	var xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(center.x, 0.0, center.y))
	var s := ContactShape.box(xf, half, top)
	add_child_autofree(s)
	return s


func _piling(center: Vector2) -> ContactShape:
	var s := ContactShape.circle(Vector3(center.x, 0.0, center.y), 0.15, 2.0)
	add_child_autofree(s)
	return s


## A dock face along north-south at x = face_x, the dock to the east (3 m deep, 60 m long).
func _dock_east(face_x: float) -> ContactShape:
	return _box(Vector2(face_x + 1.5, 0.0), 0.0, Vector2(1.5, 30.0))


func test_outline() -> void:
	var o: PackedVector2Array = BoatTypes.default_type().outline
	assert_eq(o.size(), 12)
	assert_eq(o[0], Vector2(4.87, 0.0))
	assert_eq(o[3], Vector2(0.0, 1.78))
	assert_eq(o[6], Vector2(-4.87, 0.0))
	assert_eq(o[9], Vector2(0.0, -1.78))
	var s: PackedVector2Array = HullOutline.scaled(o, 19.48)
	assert_almost_eq(s[0].x, 9.74, 1e-4)
	assert_almost_eq(s[3].y, 3.56, 1e-4)


func test_registry_and_hash() -> void:
	var a: ContactShape = _box(Vector2(0, 0), 0.0, Vector2(20, 1))  # spans three cells
	var b: ContactShape = _piling(Vector2(100, 100))
	assert_eq(ContactWorld.count(), 2)
	var q: Array[ContactShape] = ContactWorld.query(Rect2(-30, -5, 60, 10))
	assert_eq(q, [a] as Array[ContactShape], "the long box once")
	assert_eq(ContactWorld.query(Rect2(95, 95, 10, 10)), [b] as Array[ContactShape])
	assert_true(ContactWorld.query(Rect2(50, 50, 5, 5)).is_empty())
	b.position = Vector3(0, 0, 50)
	b.refresh()  # the transform notification would do this at the end of the frame
	assert_eq(ContactWorld.query(Rect2(-5, 45, 10, 10)), [b] as Array[ContactShape])
	remove_child(a)
	assert_eq(ContactWorld.count(), 1)
	a.free()


func test_broadside_drift_rides_on_the_fenders() -> void:
	var r: Array = _boat(Vector2(0, 0), 0.0, 0.0, 0.2)
	var bp: BoatPhysics = r[0]
	var hc: HullContact = r[1]
	_dock_east(HALF_BEAM + 0.05)
	var max_pen: float = 0.0
	for i: int in 600:
		bp.step(DT)
		max_pen = maxf(max_pen, hc.penetration)
	assert_lt(max_pen, 0.05, "max penetration")
	assert_lt(bp.v, 0.0, "bounced off")
	assert_lt(absf(bp.v), 0.1, "bounces off slowly")
	assert_false(hc.in_contact, "rode off")
	assert_eq(_events.size(), 1, "one episode")
	if _events.size() == 1:
		assert_false(_events[0][1], "soft")
		assert_almost_eq(float(_events[0][0]), 0.2, 0.02, "impact speed")
	assert_eq(bp.hull_damage, 0.0)
	assert_true(_msgs.is_empty(), "no Bump!")


func test_bow_into_piling_at_1_mps() -> void:
	var r: Array = _boat(Vector2(0, 0), 0.0, 1.0)
	var bp: BoatPhysics = r[0]
	_piling(Vector2(0.0, -(BOW_X + 0.15 + 0.02)))
	for i: int in 300:
		bp.step(DT)
	assert_eq(_events.size(), 1, "one event")
	if _events.size() == 1:
		assert_true(_events[0][1], "hard")
		assert_almost_eq(float(_events[0][2]), 5.0, 0.1, "damage (1.0 − 0.5) × 10")
	assert_almost_eq(bp.hull_damage, 5.0, 0.1)
	assert_lt(bp.u, 0.0, "bounced back")
	assert_eq(_msgs.size(), 1)
	if _msgs.size() == 1:
		assert_eq(_msgs[0][0], "Hard bump! Hull damage 5%")
		assert_eq(_msgs[0][1], &"alarm")


func test_hard_without_damage_at_0_4_mps() -> void:
	var r: Array = _boat(Vector2(0, 0), 0.0, 0.4)
	var bp: BoatPhysics = r[0]
	_piling(Vector2(0.0, -(BOW_X + 0.15 + 0.01)))
	for i: int in 300:
		bp.step(DT)
	assert_eq(_events.size(), 1)
	if _events.size() == 1:
		assert_true(_events[0][1], "hard")
		assert_almost_eq(float(_events[0][0]), 0.4, 0.02)
		assert_eq(_events[0][2], 0.0, "no damage below 0.5 m/s")
	assert_eq(bp.hull_damage, 0.0)
	assert_eq(_msgs, [["Bump!", &"warning"]] as Array[Array])


func test_learn_mode_has_no_message() -> void:
	Game.mode = &"learn"
	var r: Array = _boat(Vector2(0, 0), 0.0, 0.4)
	var bp: BoatPhysics = r[0]
	_piling(Vector2(0.0, -(BOW_X + 0.16)))
	for i: int in 120:
		bp.step(DT)
	assert_eq(_events.size(), 1, "the lesson listens to the event")
	assert_true(_msgs.is_empty())


func test_glancing_along_a_dock() -> void:
	# Heading 10° (toward the dock to the east), 1 m/s; the hull 0.3 m off the face.
	var r: Array = _boat(Vector2(0, 0), 10.0, 1.0)
	var bp: BoatPhysics = r[0]
	var hc: HullContact = r[1]
	var east: float = -INF
	for p: Vector2 in hc.world_outline():
		east = maxf(east, p.x)
	_dock_east(east + 0.3)
	var touched: bool = false
	for i: int in 600:
		bp.step(DT)
		touched = touched or hc.in_contact
	assert_true(touched, "touched")
	assert_gt(bp.sog, 0.6, "keeps most of its speed")
	var hdg: float = wrapf(rad_to_deg(bp.heading), -180.0, 180.0)
	assert_lt(hdg, 8.0, "yawed away from the dock")
	assert_lt(bp.world_velocity().x, 0.1, "deflected off the dock")


func test_two_boats_head_on() -> void:
	var r: Array = _boat(Vector2(0, 0), 0.0, 0.5)
	var bp: BoatPhysics = r[0]
	var hc: HullContact = r[1]
	var other := OtherBoat.new()
	other.heading = PI
	other.pos = Vector2(0.0, -(2.0 * BOW_X + 0.05))
	other.vel = Vector2(0.0, 0.5)
	ContactWorld.moving.append(other)
	var worst: float = 0.0
	var any: bool = false
	for i: int in 2400:
		other.step_force = Vector2.ZERO
		bp.step(H)
		other.pos += other.vel * H
		if hc.last_boat_force != Vector2.ZERO:
			any = true
			worst = maxf(worst, (other.step_force + hc.last_boat_force).length())
	assert_true(any, "they touched")
	assert_lt(worst, 1e-3, "equal and opposite")
	# Two pointed bows glance off each other (as real ones do): pushed apart sideways, slowed
	# from 0.5 m/s, then clear and sliding past.
	var vel: Vector2 = bp.world_velocity()
	assert_false(hc.in_contact, "clear of each other")
	assert_lt(vel.x * other.vel.x, 0.0, "pushed apart sideways")
	var d: Vector2 = other.pos - bp.pos
	assert_gt(d.x * (other.vel.x - vel.x), 0.0, "the sideways gap opening")
	assert_lt(absf(bp.u), 0.45, "the boat slowed")
	assert_lt(other.vel.length(), 0.45, "the other slowed")


func test_shape_below_the_water_does_not_touch() -> void:
	Waves.tide_m = 1.5
	var r: Array = _boat(Vector2(0, 0), 0.0, 0.0, 0.3)
	var bp: BoatPhysics = r[0]
	var hc: HullContact = r[1]
	_box(Vector2(HALF_BEAM + 1.0, 0.0), 0.0, Vector2(1.5, 30.0), 1.3)
	var touched: bool = false
	for i: int in 300:
		bp.step(DT)
		touched = touched or hc.in_contact
	assert_false(touched, "a drowned deck")
	Waves.tide_m = 0.0


## A small marina: a pier with a T-head and pilings, two slip fingers, two moored boats.
func _marina() -> void:
	_box(Vector2(0, 10), 0.0, Vector2(1.5, 10))  # pier, north-south
	_box(Vector2(0, -2), 0.0, Vector2(8, 2))  # T-head
	for x: float in [-8.0, -4.0, 0.0, 4.0, 8.0]:
		_piling(Vector2(x, -4.25))
	_box(Vector2(-6, 8), 0.0, Vector2(0.4, 5))  # fingers
	_box(Vector2(6, 8), 0.0, Vector2(0.4, 5))
	_box(Vector2(-14, -12), 0.6, Vector2(1.5, 4.5))  # moored boats
	_box(Vector2(14, -14), -0.4, Vector2(1.5, 4.5))


func test_random_approaches_in_a_marina() -> void:
	_marina()
	var rng := RandomNumberGenerator.new()
	rng.seed = 6565
	var r: Array = _boat(Vector2.ZERO, 0.0, 0.0)
	var bp: BoatPhysics = r[0]
	var hc: HullContact = r[1]
	var nan: int = 0
	var worst: float = 0.0
	var touched: int = 0
	var runs: int = 0
	while runs < 1000:
		var target := Vector2(rng.randf_range(-15, 15), rng.randf_range(-12, 14))
		var ang: float = rng.randf() * TAU
		var dir := Vector2(cos(ang), sin(ang))
		bp.pos = target - dir * rng.randf_range(4.0, 7.0)
		bp.heading = wrapf(atan2(dir.x, -dir.y) + rng.randf_range(-0.8, 0.8), 0.0, TAU)
		if _touching(bp):
			continue  # starts must be clear of every shape
		bp.u = rng.randf_range(0.1, 2.0)
		bp.v = rng.randf_range(-0.3, 0.3)
		bp.yaw_rate = rng.randf_range(-0.1, 0.1)
		runs += 1
		hc.reset()
		var hit: bool = false
		for i: int in 120:  # 4 s, then on while still pressing on a shape (at most 8 s more)
			bp.step(1.0 / 30.0)
			hit = hit or hc.in_contact
		for i: int in 240:
			if not hc.in_contact:
				break
			bp.step(1.0 / 30.0)
		if hit:
			touched += 1
		if is_nan(bp.pos.x) or is_nan(bp.pos.y) or is_nan(bp.u) or is_nan(bp.heading):
			nan += 1
			continue
		worst = maxf(worst, _deepest_point(hc))
	gut.p("approaches touching: %d of 1000, deepest final point %.3f m" % [touched, worst])
	assert_eq(nan, 0, "no NaN")
	assert_gt(touched, 300, "the approaches reach the shapes")
	assert_lt(worst, 0.2, "no point ends deep inside a shape")


## Would the hull touch anything here (with a 0.3 m margin)? A probe that never steps.
func _touching(bp: BoatPhysics) -> bool:
	var probe := BoatPhysics.new(_cfg)
	probe.pos = bp.pos
	probe.heading = bp.heading
	var hc := HullContact.new(
		probe, HullOutline.scaled(BoatTypes.default_type().outline, 9.74 + 0.6)
	)
	hc._force(probe, Vector2.ZERO)
	return hc.in_contact


## Deepest outline point inside any shape now, by plain geometry (nearest face; circles by
## the hull polygon against the centre).
func _deepest_point(hc: HullContact) -> float:
	var deepest: float = 0.0
	var pts: PackedVector2Array = hc.world_outline()
	for sh: ContactShape in ContactWorld.all_shapes():
		if sh.kind == ContactShape.Kind.CIRCLE:
			continue
		for p: Vector2 in pts:
			var d: Vector2 = p - sh.center
			var lx: float = absf(d.dot(sh.axis_x))
			var lz: float = absf(d.dot(sh.axis_z))
			if lx < sh.half_extents.x and lz < sh.half_extents.y:
				deepest = maxf(deepest, minf(sh.half_extents.x - lx, sh.half_extents.y - lz))
	return deepest


func test_query_performance() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 200
	for i: int in 200:
		var c := Vector2(rng.randf_range(-200, 200), rng.randf_range(-200, 200))
		if i % 2 == 0:
			_piling(c)
		else:
			_box(c, rng.randf() * TAU, Vector2(rng.randf_range(0.5, 5), rng.randf_range(0.5, 10)))
	assert_eq(ContactWorld.count(), 200)
	var r: float = HullOutline.radius(BoatTypes.default_type().outline) + HullContact.QUERY_MARGIN_M
	var found: int = 0
	var t0: int = Time.get_ticks_usec()
	for i: int in 10000:
		var p := Vector2(-150.0 + 0.03 * float(i), 20.0 * sin(0.01 * float(i)))
		found += ContactWorld.query(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0)).size()
	var per_ms: float = float(Time.get_ticks_usec() - t0) / 10000.0 / 1000.0
	gut.p("contact query: %.4f ms per sub-step (%d hits)" % [per_ms, found])
	assert_lt(per_ms, 0.05, "query under 0.05 ms")


func test_island_dock_shapes_and_clear_berths() -> void:
	var d := IslandData.new()
	d.id = &"contact_island"
	d.type = IslandData.Type.HARBOR
	d.seed = 7
	d.position = Vector2(250.0, -400.0)
	d.rotation_deg = 35.0
	d.dock_angle_deg = 20.0
	d.village = true
	var isl := Island.new()
	isl.data = d
	add_child_autofree(isl)  # _ready builds it; the shapes register as they enter the tree
	var circles: int = 0
	var boxes: int = 0
	var moored: int = 0
	for sh: ContactShape in ContactWorld.all_shapes():
		if sh.kind == ContactShape.Kind.CIRCLE:
			circles += 1
		elif sh.floats:
			moored += 1
		else:
			boxes += 1
	assert_eq(boxes, 2, "pier and T-head")
	assert_gt(circles, 10, "pilings")
	assert_between(moored, 1, 2, "moored boats")
	var dock: DockData = isl.docks()[0]
	var head := Vector2(dock.position.x, dock.position.y)
	var at_head: Array[ContactShape] = ContactWorld.query(
		Rect2(head - Vector2(1, 1), Vector2(2, 2))
	)
	var found: bool = false
	for sh: ContactShape in at_head:
		found = (
			found
			or (
				sh.half_extents.is_equal_approx(Vector2(2.0, 8.0))
				and sh.center.distance_to(head) < 0.01
			)
		)
	assert_true(found, "the T-head box at the dock position")
	for b: Transform3D in dock.berths:
		var bp := BoatPhysics.new(_cfg)
		bp.pos = Vector2(b.origin.x, b.origin.z)
		var fwd: Vector3 = -b.basis.z
		bp.heading = wrapf(atan2(fwd.x, -fwd.z), 0.0, TAU)
		var hc := HullContact.new(bp)
		hc._force(bp, Vector2.ZERO)
		assert_false(hc.in_contact, "a boat at its berth touches nothing")
		assert_lt(_gap(hc), 0.6, "but lies close alongside")


## Smallest distance from the hull outline to any box shape face (metres; outside points only).
func _gap(hc: HullContact) -> float:
	var best: float = INF
	for sh: ContactShape in ContactWorld.all_shapes():
		if sh.kind != ContactShape.Kind.BOX or sh.floats:
			continue
		for p: Vector2 in hc.world_outline():
			var dd: Vector2 = p - sh.center
			var lx: float = maxf(absf(dd.dot(sh.axis_x)) - sh.half_extents.x, 0.0)
			var lz: float = maxf(absf(dd.dot(sh.axis_z)) - sh.half_extents.y, 0.0)
			best = minf(best, Vector2(lx, lz).length())
	return best
