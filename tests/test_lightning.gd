extends GutTest
## Issue #48: lightning strikes (Poisson rate, seeded, distances, thunder delay, flash timing and
## the photosensitivity limits) and the rain (drop counts, tilt, rings).

const DT: float = 1.0 / 60.0

var _lightning: Lightning
var _lightning_events: Array[float] = []
var _thunder_events: Array[float] = []
var _saved_reduced: Variant


func before_each() -> void:
	_saved_reduced = null
	if Settings.cfg.has_section_key("accessibility", "reduced_flashes"):
		_saved_reduced = Settings.cfg.get_value("accessibility", "reduced_flashes")
	_lightning = Lightning.new()
	add_child_autofree(_lightning)
	_lightning_events.clear()
	_thunder_events.clear()
	Events.lightning.connect(_on_lightning)
	Events.thunder.connect(_on_thunder)


func after_each() -> void:
	Events.lightning.disconnect(_on_lightning)
	Events.thunder.disconnect(_on_thunder)
	if _saved_reduced == null:
		if Settings.cfg.has_section_key("accessibility", "reduced_flashes"):
			Settings.cfg.erase_section_key("accessibility", "reduced_flashes")
	else:
		Settings.cfg.set_value("accessibility", "reduced_flashes", _saved_reduced)


func _on_lightning(d: float) -> void:
	_lightning_events.append(d)


func _on_thunder(d: float) -> void:
	_thunder_events.append(d)


func _run(l: Lightning, minutes: float, rate: float) -> void:
	l.rate_override = rate
	var steps: int = int(minutes * 60.0 / DT)
	for _i in steps:
		l.tick(DT)


func test_strike_count_over_an_hour_at_three_per_minute() -> void:
	_run(_lightning, 60.0, 3.0)
	assert_between(_lightning.strike_count, 140, 220, "180 +- 40 strikes in 60 min at 3/min")


func test_same_seed_same_strike_times() -> void:
	var b := Lightning.new()
	add_child_autofree(b)
	_run(_lightning, 20.0, 3.0)
	_run(b, 20.0, 3.0)
	assert_gt(_lightning.history.size(), 10)
	assert_eq(_lightning.history.size(), b.history.size())
	for i in _lightning.history.size():
		assert_eq(_lightning.history[i]["t"], b.history[i]["t"], "strike %d time" % i)
		assert_eq(_lightning.history[i]["distance"], b.history[i]["distance"])


func test_no_strikes_without_rate() -> void:
	_run(_lightning, 10.0, 0.0)
	assert_eq(_lightning.strike_count, 0)


func test_strike_distance_is_1_to_6_km() -> void:
	var boat := Node3D.new()
	add_child_autofree(boat)
	boat.position = Vector3(250.0, 0.0, -400.0)
	_lightning.boat = boat
	_run(_lightning, 60.0, 6.0)
	assert_gt(_lightning.history.size(), 100)
	for h: Dictionary in _lightning.history:
		var d: float = h["distance"]
		assert_between(d, 999.9, 6000.1, "strike distance")


func test_thunder_follows_the_flash_by_distance_over_343() -> void:
	_lightning.strike(Vector2(3430.0, 0.0))
	assert_eq(_lightning_events.size(), 1, "the lightning event fires at the flash")
	assert_almost_eq(_lightning_events[0], 3430.0, 0.01)
	var steps: int = 0
	while _thunder_events.is_empty() and steps < 2000:
		_lightning.tick(DT)
		steps += 1
	assert_eq(_thunder_events.size(), 1)
	assert_almost_eq(float(steps) * DT, 10.0, DT * 1.5, "3430 m is 10 s of thunder")


func test_flash_pattern_on_off_on_and_sky_flash() -> void:
	var sky := SkyController.new()
	add_child_autofree(sky)
	Settings.cfg.set_value("accessibility", "reduced_flashes", false)
	_lightning.strike(Vector2(2000.0, 0.0))
	assert_true(_lightning.light.visible, "on at the strike")
	assert_almost_eq(SkyController.main.flash, 1.0, 0.01, "sky flash at 1")
	assert_almost_eq(_lightning.light.light_energy, 12.0, 0.01)
	assert_almost_eq(_lightning.light.omni_range, 4000.0, 0.01)
	var on: Array[bool] = []
	for _i in int(0.25 / DT):
		_lightning.tick(DT)
		on.append(_lightning.light.visible)
	# on 0.04, off 0.03, on 0.08, then dark
	var changes: int = 0
	for i in range(1, on.size()):
		if on[i] != on[i - 1]:
			changes += 1
	assert_eq(changes, 3, "on, off, on, off: three changes after the first on")
	assert_false(on[on.size() - 1], "dark at 0.25 s")
	assert_almost_eq(SkyController.main.flash, 0.0, 0.01, "sky flash decayed")
	assert_false(_lightning.bolt.visible, "bolt gone after 0.2 s")


func test_bolt_is_a_ribbon_of_6_to_9_segments_for_0_2_s() -> void:
	_lightning.strike(Vector2(1500.0, 0.0))
	assert_true(_lightning.bolt.visible)
	var arr: Array = _lightning.bolt.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var segments: int = verts.size() / 2 - 1
	assert_between(segments, 6, 9)
	assert_almost_eq(verts[0].y - verts[1].y, 0.0, 0.001, "a ribbon: the top pair at one height")
	assert_almost_eq(maxf(verts[0].y, verts[1].y), 700.0, 0.01, "from the cloud base 700 m")
	assert_almost_eq(minf(verts[verts.size() - 1].y, verts[verts.size() - 2].y), 0.0, 0.01)
	for _i in int(0.1 / DT):
		_lightning.tick(DT)
	assert_true(_lightning.bolt.visible, "still shown at 0.1 s")
	for _i in int(0.15 / DT):
		_lightning.tick(DT)
	assert_false(_lightning.bolt.visible, "gone by 0.25 s")


func test_far_bolt_is_drawn_inside_the_cameras_far_plane() -> void:
	_lightning.strike(Vector2(0.0, 6000.0))
	var verts: PackedVector3Array = _lightning.bolt.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for v in verts:
		assert_lt(Vector2(v.x, v.z).length(), 3600.0, "inside the 4 km far plane")


func test_reduced_flashes_dims_the_light_and_drops_the_sky_flash() -> void:
	var sky := SkyController.new()
	add_child_autofree(sky)
	Settings.cfg.set_value("accessibility", "reduced_flashes", true)
	_lightning.strike(Vector2(1500.0, 0.0))
	assert_almost_eq(_lightning.light.light_energy, 3.6, 0.01, "12 x 0.3")
	assert_eq(SkyController.main.flash, 0.0, "no sky flash")


func test_at_most_three_flashes_in_any_second() -> void:
	# a flood of strikes: the minimum gap keeps two flashes per strike under 3 per second
	_run(_lightning, 30.0, 600.0)
	var times: Array[float] = []
	for h: Dictionary in _lightning.history:
		times.append(h["t"])
	assert_gt(times.size(), 10)
	for i in range(1, times.size()):
		assert_gte(times[i] - times[i - 1], Lightning.MIN_GAP_S - 0.02, "strike gap")
	assert_gte(
		Lightning.MIN_GAP_S, 1.0, "2 flashes per strike, 1 s apart or more: at most 3 in a second"
	)


# --- rain ---


func _rain() -> Rain:
	var r := preload("res://world/weather/rain.tscn").instantiate() as Rain
	add_child_autofree(r)
	return r


func test_rain_amount_follows_rain_and_preset() -> void:
	var r: Rain = _rain()
	r.set_rain(0.0)
	assert_eq(r.drop_count(), 0, "no rain, no drops")
	assert_eq(r.amount_ratio, 0.0)
	assert_false(r.emitting)
	assert_eq(r.max_drops, 6000, "default preset 6,000")
	r.set_rain(0.6)
	assert_eq(r.drop_count(), 3600, "0.6 at the 6,000 preset")
	assert_eq(Rain.drops_for_preset(&"high"), 6000)
	assert_eq(Rain.drops_for_preset(&"medium"), 4000)
	assert_eq(Rain.drops_for_preset(&"low"), 2000)
	assert_eq(Rain.drops_for_preset(&"deck"), 3000)
	assert_eq(Rain.drops_for(0.6, 3000), 1800)


func test_drops_tilt_with_the_apparent_wind() -> void:
	var v: Vector3 = Rain.drop_velocity(Vector2(10.0, -5.0))
	assert_almost_eq(v.y, -9.0, 0.001)
	assert_almost_eq(v.x, 8.0, 0.001, "wind x 0.8")
	assert_almost_eq(v.z, -4.0, 0.001)
	assert_eq(Rain.drop_velocity(Vector2.ZERO), Vector3(0.0, -9.0, 0.0))


func test_rings_appear_with_rain_and_stay_near_the_boat() -> void:
	var r: Rain = _rain()
	r.set_rain(1.0)
	for _i in 90:
		r._update_rings(DT)
	assert_between(r.ring_count, 20, 44, "about 36 rings alive at rain 1")
	for i in Rain.RING_SLOTS:
		if r._ring_age[i] >= 0.0:
			assert_lte(r._ring_pos[i].length(), Rain.RING_AREA_M + 0.01)
	r.set_rain(0.0)
	for _i in 60:
		r._update_rings(DT)
	assert_eq(r.ring_count, 0, "rings die out when the rain stops")
