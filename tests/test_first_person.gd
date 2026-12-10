extends GutTest
## Ticket 33: first-person helm view, close-up level of detail and the look indicator.

const DT: float = 1.0 / 60.0
const RigScene: PackedScene = preload("res://boat/camera_rig.tscn")
const VIEWPORT := Vector2i(1280, 800)


class DummyBoat:
	extends Node3D
	var physics: BoatPhysics
	var heading: float = 0.0


const CAMERA_KEYS: Array[String] = ["first_person_roll", "sensitivity", "invert_x", "invert_y"]

var _saved: Dictionary = {}
var _amp_saved: float = 0.0


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	_saved.clear()
	for k: String in CAMERA_KEYS:
		if Settings.cfg.has_section_key("camera", k):
			_saved[k] = Settings.cfg.get_value("camera", k)
	# Written to the ConfigFile only (not saved), so the player's settings file is untouched.
	Settings.cfg.set_value("camera", "first_person_roll", 0.5)
	Settings.cfg.set_value("camera", "sensitivity", 1.0)
	Settings.cfg.set_value("camera", "invert_x", false)
	Settings.cfg.set_value("camera", "invert_y", false)


func after_each() -> void:
	for k: String in CAMERA_KEYS:
		if _saved.has(k):
			Settings.cfg.set_value("camera", k, _saved[k])
		elif Settings.cfg.has_section_key("camera", k):
			Settings.cfg.erase_section_key("camera", k)
	InputRouter.reset()


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 0.0


func _boat(heel_deg: float = 0.0) -> DummyBoat:
	var b := DummyBoat.new()
	var cfg := load("res://data/boats/sloop32_physics.tres") as BoatConfig
	b.physics = BoatPhysics.new(cfg)
	b.physics.heel = deg_to_rad(heel_deg)
	add_child_autofree(b)
	return b


func _fp(b: DummyBoat) -> FirstPersonRig:
	var fp := FirstPersonRig.new()
	fp.boat = b
	add_child_autofree(fp)
	return fp


func _run(fp: FirstPersonRig, seconds: float, stick: Vector2 = Vector2.ZERO) -> void:
	for i in roundi(seconds / DT):
		fp.step(DT, stick)


# --- spec acceptance ---


func test_stick_never_moves_the_eye() -> void:
	var b: DummyBoat = _boat(12.0)
	var fp: FirstPersonRig = _fp(b)
	fp.step(DT, Vector2.ZERO)
	var eye: Vector3 = fp.eye_local()
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	var moved: float = 0.0
	for i in 30 * 60:
		var s := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		if i % 7 == 0:
			s = Vector2.ZERO
		fp.step(DT, s)
		if i % 50 == 0:
			fp.mouse_look(Vector2(rng.randf_range(-40.0, 40.0), rng.randf_range(-40.0, 40.0)))
		if i % 300 == 0:
			fp.reset_look()
		moved = maxf(moved, fp.eye_local().distance_to(eye))
	assert_eq(moved, 0.0, "eye moved %s m with stick input only" % moved)
	assert_ne(fp.look_yaw, 0.0, "the fuzz did turn the head")
	# A tack (heel to the other side) does move it.
	b.physics.heel = deg_to_rad(-12.0)
	_run(fp, 2.0)
	assert_gt(fp.eye_local().distance_to(eye), 1.0, "the eye crossed after the tack")


func test_hard_left_clamps_at_160() -> void:
	var fp: FirstPersonRig = _fp(_boat())
	_run(fp, 2.0, Vector2(-1.0, 0.0))
	assert_eq(fp.look_yaw, deg_to_rad(160.0))
	_run(fp, 2.0, Vector2(1.0, 0.0))
	assert_eq(fp.look_yaw, -deg_to_rad(160.0))


func test_look_rates_expo_and_dead_zone() -> void:
	var fp: FirstPersonRig = _fp(_boat())
	fp.look_pitch = 0.0
	_run(fp, 0.5, Vector2(-1.0, 0.0))
	assert_almost_eq(rad_to_deg(fp.look_yaw), 90.0, 0.5, "180 deg/s at full deflection")
	_run(fp, 0.25, Vector2(0.0, -1.0))
	assert_almost_eq(rad_to_deg(fp.look_pitch), 30.0, 0.5, "120 deg/s up")
	_run(fp, 3.0, Vector2(0.0, -1.0))
	assert_almost_eq(fp.look_pitch, FirstPersonRig.PITCH_MAX, 1e-6)
	_run(fp, 3.0, Vector2(0.0, 1.0))
	assert_almost_eq(fp.look_pitch, FirstPersonRig.PITCH_MIN, 1e-6)
	assert_eq(FirstPersonRig.shape_stick(Vector2(0.11, 0.0)), Vector2.ZERO, "dead zone 0.12")
	var half: Vector2 = FirstPersonRig.shape_stick(Vector2(0.56, 0.0))
	assert_almost_eq(half.x, pow(0.5, 1.6), 1e-4, "expo 1.6 after the dead zone")


func test_r3_held_shows_all_jib_telltales() -> void:
	for heel_deg: float in [-18.0, 18.0]:
		var b: DummyBoat = _boat(heel_deg)
		b.rotation = Vector3(deg_to_rad(3.0), -1.2, -deg_to_rad(heel_deg))
		var p: BoatPhysics = b.physics
		# Close-hauled: wind from the side the boat heels away from.
		p.awa = deg_to_rad(-30.0) if heel_deg > 0.0 else deg_to_rad(30.0)
		p.jib_aoa = deg_to_rad(12.0)
		var lee: float = 1.0 if p.awa < 0.0 else -1.0
		var rig := SailRig.new()
		rig.name = "SailRig"
		rig.close_override = true
		b.add_child(rig)
		rig.update(p, null, lee * deg_to_rad(10.0), lee * deg_to_rad(12.0))
		assert_eq(rig.jib_telltales.size(), 3)
		var fp: FirstPersonRig = _fp(b)
		fp.step(DT, Vector2.ZERO)
		assert_eq(fp.side, 1 if heel_deg < 0.0 else -1, "eye on the windward side")
		fp.look_at_telltales()
		_run(fp, 0.5)
		assert_almost_eq(rad_to_deg(fp.look_pitch), 34.0, 6.0, "aim about +34 deg (%s)" % heel_deg)
		var vp := SubViewport.new()
		vp.size = VIEWPORT
		add_child_autofree(vp)
		var cam := Camera3D.new()
		vp.add_child(cam)
		cam.fov = FirstPersonRig.FOV
		cam.near = FirstPersonRig.NEAR
		cam.global_transform = fp.camera_transform()
		var screen := Rect2(Vector2.ZERO, Vector2(VIEWPORT))
		for q: Vector3 in rig.jib_telltales:
			for face: float in [-0.03, 0.03]:
				var w: Vector3 = rig.global_transform * (q + Vector3(face, 0.0, 0.0))
				assert_false(cam.is_position_behind(w))
				var s: Vector2 = cam.unproject_position(w)
				assert_true(
					screen.has_point(s), "telltale at %s off screen (heel %s)" % [s, heel_deg]
				)


func test_r3_release_returns_and_tap_eases_ahead() -> void:
	var fp: FirstPersonRig = _fp(_boat(10.0))
	_run(fp, 0.5, Vector2(-1.0, 0.3))
	var before := Vector2(fp.look_yaw, fp.look_pitch)
	fp.look_at_telltales()
	_run(fp, 0.5, Vector2(1.0, 0.0))  # the stick is ignored while held
	assert_true(fp.is_looking_at_telltales())
	assert_almost_eq(Vector2(fp.look_yaw, fp.look_pitch), fp.telltale_aim(), Vector2.ONE * 1e-4)
	fp.release_telltales()
	_run(fp, FirstPersonRig.EASE_S + DT)
	assert_almost_eq(Vector2(fp.look_yaw, fp.look_pitch), before, Vector2.ONE * 1e-4)
	fp.reset_look()
	_run(fp, FirstPersonRig.EASE_S * 0.5)
	assert_gt(absf(fp.look_yaw), 0.01, "still easing half way")
	_run(fp, FirstPersonRig.EASE_S * 0.5 + DT)
	assert_almost_eq(fp.look_yaw, 0.0, 1e-4)
	assert_almost_eq(fp.look_pitch, deg_to_rad(6.0), 1e-4)


func test_tack_moves_eye_across_in_0_8_s() -> void:
	var b: DummyBoat = _boat(15.0)
	var fp: FirstPersonRig = _fp(b)
	_run(fp, 1.0)
	assert_eq(fp.side, -1, "heeled to starboard: port helm")
	var start_x: float = fp.eye_local().x
	assert_almost_eq(start_x, -BoatTypes.default_type().helm_x, 1e-6)
	b.physics.heel = deg_to_rad(-15.0)
	var t: float = 0.0
	var move_start: float = -1.0
	var move_end: float = -1.0
	while t < 4.0:
		fp.step(DT, Vector2.ZERO)
		t += DT
		var x: float = fp.eye_local().x
		if move_start < 0.0 and x != start_x:
			move_start = t - DT
		if move_end < 0.0 and is_equal_approx(x, BoatTypes.default_type().helm_x):
			move_end = t
	assert_eq(fp.side, 1)
	assert_almost_eq(move_start, 0.8, 0.05, "waits 0.8 s past 5 deg on the new side")
	assert_almost_eq(move_end - move_start, 0.8, 0.05, "crosses in 0.8 s")


func test_side_hysteresis() -> void:
	var b: DummyBoat = _boat(10.0)
	var fp: FirstPersonRig = _fp(b)
	_run(fp, 0.5)
	assert_eq(fp.side, -1)
	b.physics.heel = deg_to_rad(-8.0)
	_run(fp, 0.6)
	b.physics.heel = deg_to_rad(3.0)  # back inside 5 deg: timer resets
	_run(fp, 0.5)
	b.physics.heel = deg_to_rad(-8.0)
	_run(fp, 0.6)
	assert_eq(fp.side, -1, "never 0.8 s in a row past 5 deg on the new side")
	_run(fp, 0.3)
	assert_eq(fp.side, 1)


func test_roll_share() -> void:
	var b: DummyBoat = _boat(20.0)
	b.rotation = Vector3(0.0, -1.0, -deg_to_rad(20.0))
	var fp: FirstPersonRig = _fp(b)
	fp.look_pitch = 0.0
	fp.look_yaw = 0.0
	var right: Vector3 = fp.camera_transform().basis.x
	assert_almost_eq(rad_to_deg(absf(asin(right.y))), 10.0, 0.01, "50% of 20 deg heel")
	Settings.cfg.set_value("camera", "first_person_roll", 100)
	right = fp.camera_transform().basis.x
	assert_almost_eq(rad_to_deg(absf(asin(right.y))), 20.0, 0.01, "percent values work too")
	# Heave and pitch are followed fully.
	Settings.cfg.set_value("camera", "first_person_roll", 0.5)
	b.rotation = Vector3(deg_to_rad(5.0), 0.0, 0.0)
	b.position = Vector3(0.0, 0.7, 0.0)
	var fwd: Vector3 = -fp.camera_transform().basis.z
	assert_almost_eq(rad_to_deg(asin(fwd.y)), 5.0, 0.01)
	assert_almost_eq(
		fp.camera_transform().origin, b.global_transform * fp.eye_local(), Vector3.ONE * 1e-5
	)


func test_view_cycle_order() -> void:
	var b: DummyBoat = _boat()
	var rig := RigScene.instantiate() as CameraRig
	add_child_autofree(rig)
	rig.set_process(false)
	rig.set_process_unhandled_input(false)
	rig.target = b
	rig._process(DT)
	var seen: Array = [rig.view_mode]
	for i in 3:
		rig.cycle_view()
		rig._process(DT)
		seen.append(rig.view_mode)
		if rig.view_mode == CameraRig.ViewMode.FIRST_PERSON:
			assert_eq(InputRouter.context(), InputRouter.Context.FIRST_PERSON)
			assert_almost_eq(rig.camera.near, 0.05, 1e-6)
			assert_almost_eq(
				rig.camera.global_position,
				b.global_transform * rig.first_person.eye_local(),
				Vector3.ONE * 1e-4
			)
	assert_eq(
		seen,
		[
			CameraRig.ViewMode.BOAT_UP,
			CameraRig.ViewMode.NORTH_UP,
			CameraRig.ViewMode.FIRST_PERSON,
			CameraRig.ViewMode.BOAT_UP,
		]
	)
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING)


func test_r3_commands_route_in_first_person() -> void:
	var r: Dictionary = InputRouter.route(InputRouter.Context.FIRST_PERSON, &"cam_reset")
	assert_eq(r["tap"], &"camera_reset")
	assert_eq(r["hold"], &"look_telltales")
	assert_eq(r["end"], &"look_telltales_end")
	assert_almost_eq(float(r["hold_s"]), 0.6, 1e-6)


# --- boom, close-up detail, look indicator ---


func test_boom_nudge() -> void:
	var eye := Vector3(0.0, 2.2, 1.0)
	assert_lt(FirstPersonRig.boom_distance(eye, 0.0), 0.4)
	assert_gt(FirstPersonRig.boom_distance(eye, PI * 0.5), 1.0)
	var b: DummyBoat = _boat()
	var fp: FirstPersonRig = _fp(b)
	_run(fp, 1.0)
	var normal: float = fp.eye_local().y
	assert_almost_eq(
		normal, Wheel.sole_y(BoatTypes.default_type()) + 1.65, 1e-6, "1.65 m above the sole"
	)
	assert_gt(FirstPersonRig.boom_distance(fp.eye_local(), 0.0), 0.4, "boom clear at the helm")


func test_close_sails_have_4x_triangles_and_bigger_telltales() -> void:
	var b: DummyBoat = _boat()
	var p: BoatPhysics = b.physics
	p.awa = deg_to_rad(40.0)
	p.jib_aoa = deg_to_rad(2.0)  # luffing jib
	p.jib_luffing = true
	p.main_aoa = deg_to_rad(25.0)  # over-trimmed main: leech flutter
	var rig := SailRig.new()
	b.add_child(rig)
	rig.close_override = false
	rig.update(p, null, -0.2, -0.2)
	var close_sails := rig.get_node(^"CloseSails") as CloseSails
	assert_false(close_sails.visible)
	rig.close_override = true
	rig.update(p, null, -0.2, -0.2)
	assert_true(close_sails.visible)
	var far_tris: int = 2 * SailRig.MAIN_COLS * SailRig.MAIN_ROWS * 2
	assert_eq(close_sails.triangle_count(), far_tris * 4)
	var jm: ShaderMaterial = close_sails.material(CloseSails.JIB)
	assert_almost_eq(float(jm.get_shader_parameter(&"luff_amount")), 0.5, 1e-4)
	assert_almost_eq(float(jm.get_shader_parameter(&"flutter_amount")), 1.0, 1e-6)
	var mm: ShaderMaterial = close_sails.material(CloseSails.MAIN)
	assert_almost_eq(float(mm.get_shader_parameter(&"luff_amount")), 0.0, 1e-6)
	assert_almost_eq(float(mm.get_shader_parameter(&"flutter_amount")), 1.0, 1e-6)
	assert_almost_eq(SailRig.CLOSE_TELLTALE_LEN, 0.30, 1e-6)
	assert_almost_eq(SailRig.CLOSE_TELLTALE_W, SailRig.TELLTALE_W * 1.5, 1e-6)
	assert_almost_eq(CloseSails.luff_factor(deg_to_rad(10.0)), 0.0, 1e-6)
	assert_almost_eq(CloseSails.luff_factor(deg_to_rad(-5.0)), 1.0, 1e-6)


func test_close_lod_range() -> void:
	var b: DummyBoat = _boat()
	var cam := Camera3D.new()
	add_child_autofree(cam)
	cam.current = true
	cam.global_position = Vector3(0.0, 2.0, 14.0)
	assert_true(CloseLod.is_close(b))
	cam.global_position = Vector3(0.0, 2.0, 30.0)
	assert_false(CloseLod.is_close(b))


func test_compass_card_shows_heading() -> void:
	var b: DummyBoat = _boat()
	var c := CockpitDetail.new()
	c.close_override = true
	b.add_child(c)
	b.heading = deg_to_rad(90.0)
	b.rotation.y = -b.heading
	c._process(DT)
	assert_true(c.visible)
	var card := c.get_node(^"Compass/Card") as Node3D
	var north: Vector3 = -card.global_transform.basis.z
	assert_almost_eq(north, Vector3(0, 0, -1), Vector3.ONE * 1e-5, "the card points north")
	c.close_override = false
	c._process(DT)
	assert_false(c.visible)


func test_look_indicator_shows_for_2_s() -> void:
	var b: DummyBoat = _boat()
	var rig := RigScene.instantiate() as CameraRig
	add_child_autofree(rig)
	rig.set_process(false)
	rig.set_process_unhandled_input(false)
	rig.target = b
	var ind := LookIndicator.new()
	var hud := Hud.new()  # only rig is read
	hud.rig = rig
	ind.hud = hud
	add_child_autofree(ind)
	ind.refresh()
	assert_false(ind.visible, "not in chase views")
	rig.set_view_mode(CameraRig.ViewMode.FIRST_PERSON)
	rig._process(DT)
	ind.refresh()
	assert_false(ind.visible, "no look input yet")
	rig.first_person.mouse_look(Vector2(10.0, 0.0))
	for i in roundi(1.9 / DT):
		rig._process(DT)
	ind.refresh()
	assert_true(ind.visible)
	for i in roundi(0.2 / DT):
		rig._process(DT)
	ind.refresh()
	assert_false(ind.visible)
	assert_eq(ind.size, Vector2(120, 90))
	assert_lt(LookIndicator.pitch_y(deg_to_rad(60.0)), LookIndicator.pitch_y(0.0))
	hud.free()
