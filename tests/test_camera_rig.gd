extends GutTest

const DT: float = 1.0 / 60.0
const RigScene: PackedScene = preload("res://boat/camera_rig.tscn")


class DummyTarget:
	extends Node3D
	var heading: float = 0.0


var _amp_saved: float = 0.0


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	Waves.shelter_fn = Callable()


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 0.0
	Waves.sea_scale = 1.0


func _make() -> Array:
	var target := DummyTarget.new()
	add_child_autofree(target)
	var rig := RigScene.instantiate() as CameraRig
	add_child_autofree(rig)
	rig.set_process(false)  # stepped by hand
	rig.set_process_unhandled_input(false)
	rig.target = target
	rig._process(DT)
	return [rig, target]


func _horizontal_forward(rig: CameraRig) -> Vector2:
	var f: Vector3 = -rig.camera.global_transform.basis.z
	return Vector2(f.x, f.z).normalized()


func test_reset() -> void:
	var made: Array = _make()
	var rig: CameraRig = made[0]
	rig.yaw_offset = 2.0
	rig.pitch = 1.2
	rig.zoom_scale = 2.5
	rig._process(DT)
	rig.reset_view()
	for i in 30:  # 0.5 s
		rig._process(DT)
	assert_lt(absf(rig.yaw_offset), 0.01)
	assert_almost_eq(rig.pitch, CameraRig.DEFAULT_PITCH, 0.01)
	assert_almost_eq(rig.zoom_scale, 1.0, 0.01)


func test_north_up() -> void:
	var made: Array = _make()
	var rig: CameraRig = made[0]
	var target: DummyTarget = made[1]
	rig.cycle_view()
	assert_eq(rig.view_mode, CameraRig.ViewMode.NORTH_UP)
	var worst: float = 0.0
	var frames: int = 20 * 60
	for i in frames:
		target.heading = wrapf(TAU * float(i + 1) / float(frames), 0.0, TAU)
		rig._process(DT)
		var f: Vector2 = _horizontal_forward(rig)
		worst = maxf(worst, absf(f.angle_to(Vector2(0, -1))))
	assert_lt(rad_to_deg(worst), 2.0, "worst %s deg" % rad_to_deg(worst))


func test_boat_up_lag() -> void:
	var made: Array = _make()
	var rig: CameraRig = made[0]
	var target: DummyTarget = made[1]
	assert_eq(rig.view_mode, CameraRig.ViewMode.BOAT_UP)
	var turn: float = PI / 2.0
	target.heading = turn
	for i in 90:  # 1.5 s
		rig._process(DT)
	var covered: float = -rig.rig_yaw() / turn
	assert_almost_eq(covered, 0.63, 0.05, "covered %s" % covered)


func test_arc() -> void:
	var made: Array = _make()
	var rig: CameraRig = made[0]
	rig.pitch = CameraRig.MIN_PITCH
	assert_almost_eq(rig.distance(), 14.0, 0.001)
	rig.pitch = CameraRig.MAX_PITCH
	assert_almost_eq(rig.distance(), 120.0, 0.001)
	rig.pitch = CameraRig.DEFAULT_PITCH
	assert_almost_eq(rig.distance(), 23.09, 0.5)  # #135: the lower chase view


func test_water_clamp() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.sea_scale = 7.0
	var made: Array = _make()
	var rig: CameraRig = made[0]
	var target: DummyTarget = made[1]
	rig.pitch = CameraRig.MIN_PITCH
	var worst: float = INF
	for i in 60 * 60:
		Waves.time = float(i) * DT
		target.heading = wrapf(float(i) * 0.002, 0.0, TAU)
		rig._process(DT)
		var cp: Vector3 = rig.camera.global_position
		worst = minf(worst, cp.y - (Waves.height(Vector2(cp.x, cp.z)) + 1.5))
	assert_gt(worst, -0.001, "worst clearance margin %s m" % worst)


func test_shake() -> void:
	var made: Array = _make()
	var rig: CameraRig = made[0]
	rig.shake(0.3, 0.15)
	var t: float = 0.0
	while t < 0.3 - DT * 0.5:
		rig._process(DT)
		t += DT
		assert_gt(rig.shake_offset().length(), 0.0, "zero offset at %s s" % t)
	for i in 3:
		rig._process(DT)
	assert_eq(rig.shake_offset(), Vector3.ZERO)


func test_shake_signal() -> void:
	var made: Array = _make()
	var rig: CameraRig = made[0]
	Events.camera_shake.emit(0.3, 0.15)
	rig._process(DT)
	assert_gt(rig.shake_offset().length(), 0.0)
