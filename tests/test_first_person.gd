extends GutTest
## Issue #63: first-person helm view, close-up level of detail and the look indicator.

const DT: float = 1.0 / 60.0
const RigScene: PackedScene = preload("res://boat/camera_rig.tscn")
const VIEWPORT := Vector2i(1280, 800)


class DummyBoat:
	extends Node3D
	var physics: BoatPhysics
	var heading: float = 0.0
	var boat_type: BoatType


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


func _boat(heel_deg: float = 0.0, t: BoatType = null) -> DummyBoat:
	var b := DummyBoat.new()
	b.boat_type = t if t != null else BoatTypes.default_type()
	b.physics = BoatPhysics.new(b.boat_type.physics)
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


func _rig_run(rig: CameraRig, seconds: float, stick: Vector2 = Vector2.ZERO) -> void:
	for i in maxi(roundi(seconds / DT), 1):
		if stick.x > 0.0:
			Input.action_press(&"cam_right", stick.x)
		else:
			Input.action_release(&"cam_right")
		rig._process(DT)
	Input.action_release(&"cam_right")


func _camera(xf: Transform3D, fov: float) -> Camera3D:
	var vp := SubViewport.new()
	vp.size = VIEWPORT
	add_child_autofree(vp)
	var cam := Camera3D.new()
	vp.add_child(cam)
	cam.fov = fov
	cam.near = FirstPersonRig.NEAR
	cam.global_transform = xf
	return cam


## The close-up mainsail's triangles (rig local space).
func _main_triangles(rig: SailRig) -> PackedVector3Array:
	var mi := rig.get_node(^"CloseSails/Main") as MeshInstance3D
	var out := PackedVector3Array()
	for i in mi.mesh.get_surface_count():
		out.append_array(mi.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX])
	return out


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
	var across: float = 2.0 * BoatTypes.default_type().helm_x
	assert_almost_eq(
		fp.eye_local().distance_to(eye), across, 1e-4, "the eye crossed after the tack"
	)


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


func test_helm_and_telltale_views_on_every_boat() -> void:
	# #6: for each boat on both tacks, the seated helm eye sits in the cockpit well under the boom,
	# and looking ahead has the top of the wheel rim in the bottom quarter of the frame (a tiller
	# boat: the cockpit compass in the bottom half), the jib's luff in frame beside the mast and
	# clear of the mainsail, and the horizon ahead in the upper half. The telltale view's eye sits
	# 4 m to windward and 1.5 m aft of the 25% pair, the 25% and 50% pairs are on screen, the
	# sight lines to them miss the mast and the mainsail and cross the jib at least 45 deg off its
	# plane; the eye stays 1 m above the water.
	for t: BoatType in BoatTypes.all():
		for heel_deg: float in [-18.0, 18.0]:
			var b: DummyBoat = _boat(heel_deg, t)
			b.rotation = Vector3(deg_to_rad(3.0), -1.2, -deg_to_rad(heel_deg))
			var p: BoatPhysics = b.physics
			# Close-hauled: wind from the side the boat heels away from.
			p.awa = deg_to_rad(-30.0) if heel_deg > 0.0 else deg_to_rad(30.0)
			p.jib_aoa = deg_to_rad(12.0)
			p.main_aoa = deg_to_rad(12.0)
			var lee: float = 1.0 if p.awa < 0.0 else -1.0
			var ja: float = lee * deg_to_rad(12.0)
			var rig := SailRig.new()
			rig.name = "SailRig"
			rig.close_override = true
			b.add_child(rig)
			rig.update(p, null, lee * deg_to_rad(10.0), ja)
			var fp: FirstPersonRig = _fp(b)
			fp.step(DT, Vector2.ZERO)
			var side: int = fp.side
			assert_eq(side, 1 if heel_deg < 0.0 else -1, "windward side")
			_check_helm_view(fp, b, t, heel_deg, rig)
			fp.look_at_telltales()
			_run(fp, FirstPersonRig.TELLTALE_MOVE_S + DT)
			assert_eq(fp.telltale_blend(), 1.0)
			assert_almost_eq(fp.fov(), 50.0, 1e-6)
			var xf: Transform3D = fp.camera_transform()
			var eye: Vector3 = b.global_transform.affine_inverse() * xf.origin
			var want: Vector3 = (
				SailRig.jib_telltale_default(0, t)
				+ Vector3(side * t.telltale_eye_out_m, 0.0, t.telltale_eye_aft_m)
			)
			assert_almost_eq(eye, want, Vector3.ONE * 1e-4, "%s eye (heel %s)" % [t.id, heel_deg])
			var cam := _camera(xf, fp.fov())
			var main_tris: PackedVector3Array = _main_triangles(rig)
			assert_gt(main_tris.size(), 0)
			var jib_n := Vector3(cos(ja), 0.0, -sin(ja))  # SailRig.bf(sin ja, 0, cos ja)
			var mast_a := Vector3(0.0, t.deck_y, t.mast_z)
			var mast_b := Vector3(0.0, t.mast_top_y, t.mast_z)
			for i in 2:
				var q: Vector3 = rig.jib_telltales[i]
				var w: Vector3 = rig.global_transform * q
				var what: String = "%s pair %d (heel %s)" % [t.id, i, heel_deg]
				assert_false(cam.is_position_behind(w), what)
				assert_true(
					Rect2(Vector2.ZERO, Vector2(VIEWPORT)).has_point(cam.unproject_position(w)),
					what + " on screen"
				)
				var c: PackedVector3Array = Geometry3D.get_closest_points_between_segments(
					eye, q, mast_a, mast_b
				)
				assert_gt(c[0].distance_to(c[1]), 0.2, what + " clears the mast")
				for k in range(0, main_tris.size(), 3):
					var hit: Variant = Geometry3D.segment_intersects_triangle(
						eye, q, main_tris[k], main_tris[k + 1], main_tris[k + 2]
					)
					if hit != null:
						fail_test(what + " is hidden by the mainsail")
						break
				var off: float = rad_to_deg(asin(absf((q - eye).normalized().dot(jib_n))))
				assert_gt(off, 45.0, what + " off the jib plane")
	# 25 deg of heel; then the boat pushed down (a trough): the eye stays 1 m above the water.
	var d: DummyBoat = _boat(25.0, BoatTypes.get_type(&"daysailer26"))
	d.rotation = Vector3(0.0, 0.4, -deg_to_rad(25.0))
	var f: FirstPersonRig = _fp(d)
	f.look_at_telltales()
	_run(f, 0.5)
	assert_gt(f.camera_transform().origin.y, 1.0, "1 m above the water at 25 deg heel")
	d.position.y = -4.0
	assert_almost_eq(f.camera_transform().origin.y, 1.0, 1e-4, "held up out of the water")


## #6: the eye in the well under the boom; looking ahead the wheel's rim shows along the bottom
## edge only (a tiller boat: its cockpit compass in the bottom half), the jib's luff is in frame
## beside the mast, not hidden by the mainsail, and the horizon dead ahead is in the upper half.
func _check_helm_view(
	fp: FirstPersonRig, b: Node3D, t: BoatType, heel_deg: float, rig: SailRig
) -> void:
	var what: String = "%s helm (heel %s)" % [t.id, heel_deg]
	var cam := _camera(fp.camera_transform(), fp.fov())
	# The well: the sole cockpit_depth_m below the deck; the seated eye on it, 0.2 m or more under
	# the boom (any boom angle: the boom is level) and 1.4-1.8 m above the water.
	assert_almost_eq(Wheel.sole_y(t), t.deck_y - t.cockpit_depth_m, 1e-6, what + ": sole")
	var eye: Vector3 = fp.eye_local()
	assert_almost_eq(eye.y, Wheel.sole_y(t) + t.helm_eye_height_m, 1e-6, what + ": seated eye")
	assert_lt(eye.y, t.gooseneck_y() - 0.07 - 0.2, what + ": under the boom")
	assert_between(eye.y, 1.4, 1.8, what + ": eye above the water")
	var wx: float = t.wheel_x * signf(eye.x)  # the windward one of twin wheels
	var cockpit := Vector3(wx, Wheel.hub_y(t) + t.wheel_r_m, t.pedestal_z + 0.06)  # rim top
	if t.steering == &"tiller":
		cockpit = CockpitDetail.compass_pos(t)
	var w: Vector3 = b.global_transform * cockpit
	assert_false(cam.is_position_behind(w), what)
	var sp: Vector2 = cam.unproject_position(w)
	assert_between(sp.x, 0.0, float(VIEWPORT.x), what + ": wheel on screen")
	var low: float = 0.5 if t.steering == &"tiller" else 0.75  # the rim: bottom quarter only
	assert_between(sp.y, VIEWPORT.y * low, float(VIEWPORT.y), what + ": wheel at the bottom")
	# The jib's luff at its 25% telltale pair: on screen, clear of the mast and the mainsail.
	var q: Vector3 = rig.jib_telltales[0]
	var lw: Vector3 = b.global_transform * q
	assert_false(cam.is_position_behind(lw), what + ": jib luff ahead")
	assert_true(
		Rect2(Vector2.ZERO, Vector2(VIEWPORT)).has_point(cam.unproject_position(lw)),
		what + ": jib luff in frame"
	)
	var c: PackedVector3Array = Geometry3D.get_closest_points_between_segments(
		eye, q, Vector3(0.0, t.deck_y, t.mast_z), Vector3(0.0, t.mast_top_y, t.mast_z)
	)
	assert_gt(c[0].distance_to(c[1]), 0.2, what + ": jib luff beside the mast")
	var tris: PackedVector3Array = _main_triangles(rig)
	for k in range(0, tris.size(), 3):
		var hit: Variant = Geometry3D.segment_intersects_triangle(
			eye, q, tris[k], tris[k + 1], tris[k + 2]
		)
		if hit != null:
			fail_test(what + ": jib luff hidden by the mainsail")
			break
	var fwd: Vector3 = -b.global_transform.basis.z
	var ahead: Vector3 = b.global_position + Vector3(fwd.x, 0.0, fwd.z).normalized() * 3000.0
	assert_lt(cam.unproject_position(ahead).y, VIEWPORT.y * 0.5, what + ": horizon in the top half")


func test_telltale_view_toggle_on_a_real_boat() -> void:
	# #6: T (or an R3 / C hold) eases (0.4 s) to the telltale view and fades the main, mast, boom
	# and stays to 15% (the jib and forestay stay solid); toggling again puts the eye, look, field
	# of view and opacity back exactly; the stick is ignored meanwhile; reduced shake cuts; an R3
	# tap leaves it, and otherwise eases ahead. From a chase view T goes to first person and back;
	# Tab goes on to the view after that chase view; opening the chart leaves it.
	var boat := (load("res://boat/player_boat.tscn") as PackedScene).instantiate() as PlayerBoat
	boat.setup(BoatTypes.default_type())
	add_child_autofree(boat)
	var rig := RigScene.instantiate() as CameraRig
	add_child_autofree(rig)
	rig.set_process(false)
	rig.set_process_unhandled_input(false)
	rig.target = boat
	rig.set_view_mode(CameraRig.ViewMode.FIRST_PERSON)
	var fp: FirstPersonRig = rig.first_person
	fp.mouse_look(Vector2(-60.0, 20.0))
	_rig_run(rig, 0.1)
	var before: Transform3D = rig.camera.global_transform
	var look := Vector2(fp.look_yaw, fp.look_pitch)
	assert_almost_eq(rig.camera.fov, FirstPersonRig.FOV, 1e-6)
	var faded: Array[GeometryInstance3D] = [
		boat.get_node(^"Mast"),
		boat.get_node(^"Rigging"),
		boat.get_node(^"Boom").get_child(0),
		boat.get_node(^"SailRig/MainCloth"),
		boat.get_node(^"SailRig/CloseSails/Main"),
	]
	var solid: Array[GeometryInstance3D] = [
		boat.get_node(^"Rigging/Forestay"),
		boat.get_node(^"SailRig/Cloth"),
		boat.get_node(^"SailRig/CloseSails"),
		boat.get_node(^"Hull"),
	]
	rig._on_command(&"telltale_toggle")
	assert_true(rig.telltale_view_on())
	_rig_run(rig, 0.2, Vector2(1.0, 0.0))
	assert_between(fp.telltale_blend(), 0.2, 0.8, "easing half way")
	_rig_run(rig, 0.25, Vector2(1.0, 0.0))
	assert_almost_eq(rig.camera.fov, FirstPersonRig.TELLTALE_FOV, 1e-6)
	assert_almost_eq(
		rig.camera.global_transform.origin, fp.telltale_eye_global(), Vector3.ONE * 1e-4
	)
	for g: GeometryInstance3D in faded:
		assert_almost_eq(g.transparency, 0.85, 1e-6, "%s faded" % g.name)
	for g: GeometryInstance3D in solid:
		assert_eq(g.transparency, 0.0, "%s solid" % g.name)
	rig._on_command(&"telltale_toggle")
	assert_false(rig.telltale_view_on())
	_rig_run(rig, 0.45)
	assert_eq(Vector2(fp.look_yaw, fp.look_pitch), look, "the look is kept")
	assert_almost_eq(rig.camera.global_transform.origin, before.origin, Vector3.ONE * 1e-6)
	assert_true(rig.camera.global_transform.basis.is_equal_approx(before.basis))
	assert_eq(rig.camera.fov, FirstPersonRig.FOV)
	for g: GeometryInstance3D in faded + solid:
		assert_eq(g.transparency, 0.0, "%s back to solid" % g.name)
	Settings.cfg.set_value("accessibility", "reduced_shake", true)
	rig._on_command(&"telltale_toggle")
	_rig_run(rig, DT)
	assert_eq(fp.telltale_blend(), 1.0, "reduced shake: a cut")
	rig._on_command(&"camera_reset")  # R3 / C tap leaves it
	_rig_run(rig, DT)
	assert_eq(fp.telltale_blend(), 0.0)
	assert_eq(rig.view_mode, CameraRig.ViewMode.FIRST_PERSON)
	assert_eq(Vector2(fp.look_yaw, fp.look_pitch), look, "leaving is not a look ahead")
	# T from the chase view: first person and back.
	rig.set_view_mode(CameraRig.ViewMode.BOAT_UP)
	rig._on_command(&"telltale_toggle")
	assert_eq(rig.view_mode, CameraRig.ViewMode.FIRST_PERSON)
	_rig_run(rig, DT)
	assert_eq(fp.telltale_blend(), 1.0)
	rig._on_command(&"telltale_toggle")
	assert_eq(rig.view_mode, CameraRig.ViewMode.BOAT_UP, "back to the chase view")
	assert_eq(fp.telltale_blend(), 0.0)
	rig._on_command(&"telltale_toggle")
	rig._on_command(&"view_cycle")
	assert_eq(rig.view_mode, CameraRig.ViewMode.NORTH_UP, "Tab: the view after boat-up")
	rig._on_command(&"telltale_toggle")
	InputRouter.request_context(InputRouter.Context.CHART, true)
	assert_false(rig.telltale_view_on(), "the chart leaves it")
	assert_eq(rig.view_mode, CameraRig.ViewMode.NORTH_UP)
	InputRouter.request_context(InputRouter.Context.CHART, false)
	Settings.cfg.erase_section_key("accessibility", "reduced_shake")
	rig.set_view_mode(CameraRig.ViewMode.FIRST_PERSON)
	fp.reset_look()
	_rig_run(rig, FirstPersonRig.EASE_S * 0.5)
	assert_gt(absf(fp.look_yaw), 0.01, "still easing half way")
	_rig_run(rig, FirstPersonRig.EASE_S * 0.5 + DT)
	assert_almost_eq(fp.look_yaw, 0.0, 1e-4)
	assert_almost_eq(fp.look_pitch, FirstPersonRig.AHEAD_PITCH, 1e-4)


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
	fp.ahead_yaw = 0.0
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


func test_r3_and_t_route_the_telltale_view() -> void:
	# #6: R3 / C hold toggles it in first person (no end command); T toggles it while sailing,
	# in first person and under auto-sail, and does nothing with the chart or a menu open.
	var r: Dictionary = InputRouter.route(InputRouter.Context.FIRST_PERSON, &"cam_reset")
	assert_eq(r["tap"], &"camera_reset")
	assert_eq(r["hold"], &"telltale_toggle")
	assert_eq(r["end"], &"")
	assert_almost_eq(float(r["hold_s"]), 0.6, 1e-6)
	var on: Array[InputRouter.Context] = [
		InputRouter.Context.SAILING, InputRouter.Context.FIRST_PERSON, InputRouter.Context.AUTOMATED
	]
	for ctx: InputRouter.Context in on:
		assert_eq(InputRouter.route(ctx, &"telltale_view").get("tap"), &"telltale_toggle")
	var off: Array[InputRouter.Context] = [
		InputRouter.Context.CHART,
		InputRouter.Context.MENUS,
		InputRouter.Context.COMMAND_WHEEL,
		InputRouter.Context.SYSTEMS,
	]
	for ctx: InputRouter.Context in off:
		assert_true(InputRouter.route(ctx, &"telltale_view").is_empty())


# --- boom, close-up detail, look indicator ---


func test_boom_nudge() -> void:
	var eye := Vector3(0.0, 2.2, 1.0)
	assert_lt(FirstPersonRig.boom_distance(eye, 0.0), 0.4)
	assert_gt(FirstPersonRig.boom_distance(eye, PI * 0.5), 1.0)
	var b: DummyBoat = _boat()
	var fp: FirstPersonRig = _fp(b)
	_run(fp, 1.0)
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
