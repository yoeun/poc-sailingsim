extends GutTest
## Issue #120: docking and anchoring still work with the wind pattern and the islands' flow on
## (World.varied_wind).

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const WORLD_SCENE: String = "res://world/world.tscn"
const FROM_DEG: float = 75.0
const ANCHOR_DT: float = 0.1
const ANCHOR_HOLD_S: float = 120.0
const ANCHOR_OFF := Vector2(140.0, 0.0)  # from the anchorage marker, m: 8 m deep

var _mode: StringName
var _clock: Dictionary
var _world: Node
var _boat: PlayerBoat
var _p: BoatPhysics
var _grounded: int = 0


func before_each() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_grounded = 0


func after_each() -> void:
	if Events.grounded.is_connected(_on_grounded):
		Events.grounded.disconnect(_on_grounded)
	if is_instance_valid(_world):
		_world.free()
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func _on_grounded(_severity: float) -> void:
	_grounded += 1


func _build() -> void:
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", RegionIndex.default_path())
	_world.set("varied_wind", true)
	add_child(_world)
	_world.set_physics_process(false)
	_boat = _world.call("boat")
	_p = _boat.physics
	assert_not_null(Wind.main.pattern, "the wind pattern is on")
	assert_not_null(_world.get("island_flow"), "the islands' flow is on")
	if not Events.grounded.is_connected(_on_grounded):
		Events.grounded.connect(_on_grounded)


## Weather and wind at once, kind fixed for the test, the swirls matching the new direction.
func _set_weather(kind: StringName, from_deg: float = FROM_DEG, gustiness: float = -1.0) -> void:
	var w: Weather = _world.call("get_weather")
	w.locked = true
	w.set_kind_now(kind, from_deg)
	if gustiness >= 0.0:
		Wind.main.set_now(Wind.main.base_from, Wind.main.base_speed, gustiness)
	var flow: IslandFlow = _world.get("island_flow")
	if flow != null:
		flow.skip_ahead()


func _place(pos: Vector2, psi: float, kn: float) -> void:
	_p.sleeping = false
	_p.pos = pos
	_p.heading = wrapf(psi, 0.0, TAU)
	_p.u = kn * KN
	_p.v = 0.0
	_p.yaw_rate = 0.0
	_p.sog = kn * KN
	_boat.controls.cmd_lower_main(50.0)
	_boat.controls.cmd_furl_all()
	_p.jib_furl = 0.0
	_boat.snap_visual()


## The spot just outside a dock zone with the shortest docking curve, as test_docking finds it.
func _zone_entry(zone: DockZone, dock: DockData) -> Array:
	var c: Vector2 = zone.center
	var best: Array = []
	var best_len: float = INF
	for k: int in 36:
		var a: float = TAU * k / 36.0
		var pos: Vector2 = c + DockPath.heading_vec(a) * (zone.radius() + 0.6)
		var psi: float = DockPath.bearing(pos, c)
		if QualityScript.min_depth(pos, pos + DockPath.heading_vec(psi) * 20.0) < 4.0:
			continue
		var b: Transform3D = dock.berths[0]
		if absf(angle_difference(psi, DockPath.berth_heading(b))) > deg_to_rad(70.0):
			continue
		var curve: Curve2D = DockPath.approach(pos, psi, dock, b)
		if DockPath.clearance(DockPath.sample(curve)) < 1.0:
			continue
		if curve.get_baked_length() < best_len:
			best_len = curve.get_baked_length()
			best = [pos, psi]
	return best


func _docked_within(max_s: float) -> float:
	var seq: DockingSequence = _world.get("docking")
	var t: float = 0.0
	while t < max_s:
		_world.call("sim_step", DT)
		t += DT
		if seq.state == DockingSequence.State.DOCKED:
			return t
	return -1.0


## Enters Palm Cay's dock zone slowly; the docking takes over and berths the boat.
func _dock_at_palm_cay() -> void:
	var seq: DockingSequence = _world.get("docking")
	var dock: DockData = seq.dock_by_id(&"palm_cay_dock")
	var zone: DockZone
	for z: Node in seq.zones:
		if z is DockZone and (z as DockZone).dock == dock:
			zone = z
	var e: Array = _zone_entry(zone, dock)
	assert_false(e.is_empty(), "an open-water entry spot at Palm Cay")
	_place(e[0], e[1], 2.0)
	var wind_here: Vector2 = Wind.main.speed_from_at(_p.pos)
	var t: float = _docked_within(240.0)
	gut.p(
		(
			"Palm Cay: wind %.1f kn from %.0f deg at the entry, docked after %.1f s"
			% [wind_here.x / KN, rad_to_deg(wind_here.y), t]
		)
	)
	assert_gt(t, 0.0, "docked at Palm Cay")


## Anchors in Ashby Bay, in the strongest settled weather, and holds for ANCHOR_HOLD_S.
func _anchor_in_ashby_bay() -> void:
	var anchorage: AnchorageData = RegionLoader.region().anchorage(&"ashby_bay")
	# Near the edge of the charted circle, where the anchorage's calm only half applies and the
	# island's swirls reach the boat.
	var spot: Vector2 = anchorage.position + ANCHOR_OFF
	assert_lt(ANCHOR_OFF.length(), anchorage.radius_m, "inside the charted anchorage")
	var calm: float = (_world.get("island_flow") as IslandFlow).harbour_fade(spot)
	assert_between(calm, 0.3, 0.9, "the island flow partly reaches the spot")
	_place(spot, Wind.main.speed_from_at(spot).y, 0.0)  # head to the wind there
	_p.u = -0.5
	var a: Anchor = _boat.anchor
	a.cmd_tap()
	var t: float = 0.0
	while t < 240.0 and a.state != Anchor.State.SET:
		_world.call("sim_step", ANCHOR_DT)
		t += ANCHOR_DT
	assert_eq(a.state, Anchor.State.SET, "the anchor sets")
	var far: float = 0.0
	var dragged: bool = false
	for i: int in roundi(ANCHOR_HOLD_S / ANCHOR_DT):
		_world.call("sim_step", ANCHOR_DT)
		far = maxf(far, _p.pos.distance_to(a.anchor_pos))
		dragged = dragged or a.dragging
	var w: Vector2 = Wind.main.speed_from_at(_p.pos)
	(
		gut
		. p(
			(
				"Ashby Bay: island flow %.2f, wind %.1f kn from %.0f deg, farthest from the anchor %.1f m, rode %.1f m"
				% [calm, w.x / KN, rad_to_deg(w.y), far, a.rode_out]
			)
		)
	)
	assert_false(dragged, "never drags (strayed %.1f m)" % far)


func test_docks_and_anchors_with_varied_wind() -> void:
	_build()
	_set_weather(&"sunny", FROM_DEG, 0.0)
	_dock_at_palm_cay()
	var seq: DockingSequence = _world.get("docking")
	seq.cast_off()
	var t: float = 0.0
	while t < 180.0 and seq.is_busy():
		_world.call("sim_step", DT)
		t += DT
	assert_false(seq.is_busy(), "cast off from Palm Cay")
	_set_weather(&"cloudy")
	_anchor_in_ashby_bay()
	assert_eq(_grounded, 0, "no grounding")
