class_name CameraRig
extends Node3D
## Angled chase camera that orbits the boat. Boat-up by default (it swings round to stay
## behind the bow); north-up keeps it looking north. The right stick (or right mouse drag)
## orbits and moves the camera along an arc, low and close to high and far. R3 / C resets.
## It never dips below the water and shakes briefly on Events.camera_shake.

signal view_mode_changed(mode: ViewMode)

enum ViewMode { BOAT_UP, NORTH_UP }  # FIRST_PERSON is added by ticket 33

const DEFAULT_PITCH := 0.30  # rad above the horizon (17 deg, horizon in the top third)
const DEFAULT_DISTANCE := 32.0
const MIN_PITCH := 0.08
const MAX_PITCH := 1.48
const MIN_DISTANCE := 12.0
const MAX_DISTANCE := 250.0
const ORBIT_SPEED := 2.2  # rad/s at full stick
const TILT_SPEED := 1.2  # rad/s of pitch at full stick
const ARC_NEAR := 14.0  # distance at MIN_PITCH, zoom 1
const ARC_FAR := 120.0  # distance at MAX_PITCH, zoom 1
const MIN_ZOOM := 0.4
const MAX_ZOOM := 3.0
const WHEEL_IN := 0.9
const WHEEL_OUT := 1.1
const MOUSE_YAW_PER_PX := 0.005
const MOUSE_PITCH_PER_PX := 0.004
const FOLLOW_RATE := 6.0  # 1/s, position smoothing
const BOAT_UP_LAG_S := 1.5
const LOOK_HEIGHT := 3.0
const WATER_CLEARANCE := 1.5
const RESET_TIME := 0.4
const SHAKE_REROLL_S := 0.03
const REDUCED_SHAKE_SCALE := 0.3

var target: Node3D
var view_mode: ViewMode = ViewMode.BOAT_UP
var yaw_offset: float = 0.0
var pitch: float = DEFAULT_PITCH
var zoom_scale: float = 1.0  # mouse wheel / extra zoom, 0.4-3.0
var camera: Camera3D
var look_target: Node3D  # Ocean.follow_target: a child at the look point

var _yaw: float = 0.0  # smoothed base yaw (without yaw_offset)
var _snapped: bool = false
var _reset_left: float = 0.0
var _reset_from: Vector3 = Vector3.ZERO  # yaw_offset, pitch, zoom_scale at reset start
var _shake_total: float = 0.0
var _shake_left: float = 0.0
var _shake_amp: float = 0.0
var _shake_reroll: float = 0.0
var _shake_dir: Vector3 = Vector3.ZERO
var _shake_offset: Vector3 = Vector3.ZERO
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_priority = 10  # after the boat has placed its visual
	camera = get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Camera3D"
		add_child(camera)
	camera.fov = 55.0
	camera.near = 0.2
	camera.far = 4000.0
	camera.current = true
	look_target = get_node_or_null("LookPoint") as Node3D
	if look_target == null:
		look_target = Node3D.new()
		look_target.name = "LookPoint"
		add_child(look_target)
	_ensure_actions()
	if not Events.camera_shake.is_connected(shake):
		Events.camera_shake.connect(shake)


## Temporary camera actions until ticket 10 owns the input map.
func _ensure_actions() -> void:
	var defs: Dictionary = {
		&"cam_left": [_joy_axis(JOY_AXIS_RIGHT_X, -1.0)],
		&"cam_right": [_joy_axis(JOY_AXIS_RIGHT_X, 1.0)],
		&"cam_up": [_joy_axis(JOY_AXIS_RIGHT_Y, -1.0)],
		&"cam_down": [_joy_axis(JOY_AXIS_RIGHT_Y, 1.0)],
		&"cam_reset": [_joy_button(JOY_BUTTON_RIGHT_STICK), _key(KEY_C)],
		&"view": [_joy_button(JOY_BUTTON_BACK), _key(KEY_TAB)],
	}
	for action: StringName in defs:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.2)
		for ev: InputEvent in defs[action]:
			InputMap.action_add_event(action, ev)


static func _joy_axis(axis: JoyAxis, value: float) -> InputEvent:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	return ev


static func _joy_button(button: JoyButton) -> InputEvent:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	return ev


static func _key(keycode: Key) -> InputEvent:
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	return ev


## Eases yaw_offset, pitch and zoom back to the defaults over 0.4 s.
func reset_view() -> void:
	_reset_from = Vector3(yaw_offset, pitch, zoom_scale)
	_reset_left = RESET_TIME


## Tap View / Tab: BOAT_UP -> NORTH_UP -> BOAT_UP.
func cycle_view() -> void:
	view_mode = ViewMode.NORTH_UP if view_mode == ViewMode.BOAT_UP else ViewMode.BOAT_UP
	view_mode_changed.emit(view_mode)


## The point the camera looks at (boat position, y = 0).
func look_point() -> Vector3:
	return Vector3(global_position.x, 0.0, global_position.z)


func shake(seconds: float, amplitude_m: float) -> void:
	var amp: float = amplitude_m
	if bool(Settings.get_value("accessibility", "reduced_shake", false)):
		amp *= REDUCED_SHAKE_SCALE
	_shake_total = maxf(seconds, 0.0)
	_shake_left = _shake_total
	_shake_amp = amp
	_shake_reroll = 0.0


## Current shake offset added to the camera position (zero when not shaking).
func shake_offset() -> Vector3:
	return _shake_offset


## Camera distance from the look point for the current pitch and zoom.
func distance() -> float:
	var t: float = (pitch - MIN_PITCH) / (MAX_PITCH - MIN_PITCH)
	return clampf(lerpf(ARC_NEAR, ARC_FAR, t) * zoom_scale, MIN_DISTANCE, MAX_DISTANCE)


## Smoothed rig yaw including the player's orbit, rad (Godot yaw, counter-clockwise).
func rig_yaw() -> float:
	return _yaw + yaw_offset


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"cam_reset"):
		reset_view()
	elif event.is_action_pressed(&"view"):
		cycle_view()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_scale = clampf(zoom_scale * WHEEL_IN, MIN_ZOOM, MAX_ZOOM)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_scale = clampf(zoom_scale * WHEEL_OUT, MIN_ZOOM, MAX_ZOOM)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			_orbit(-mm.relative.x * MOUSE_YAW_PER_PX, mm.relative.y * MOUSE_PITCH_PER_PX)


## Applies an orbit step with the player's sensitivity and invert settings.
func _orbit(d_yaw: float, d_pitch: float) -> void:
	var sens: float = clampf(float(Settings.get_value("camera", "sensitivity", 1.0)), 0.5, 2.0)
	if bool(Settings.get_value("camera", "invert_x", false)):
		d_yaw = -d_yaw
	if bool(Settings.get_value("camera", "invert_y", false)):
		d_pitch = -d_pitch
	yaw_offset = wrapf(yaw_offset + d_yaw * sens, -PI, PI)
	pitch = clampf(pitch + d_pitch * sens, MIN_PITCH, MAX_PITCH)


func _process(delta: float) -> void:
	_read_stick(delta)
	_step_reset(delta)
	_step_shake(delta)
	_place(delta)


func _read_stick(delta: float) -> void:
	if not InputMap.has_action(&"cam_left"):
		return
	var look: Vector2 = Input.get_vector(&"cam_left", &"cam_right", &"cam_up", &"cam_down")
	if look != Vector2.ZERO:
		_orbit(-look.x * ORBIT_SPEED * delta, -look.y * TILT_SPEED * delta)


func _step_reset(delta: float) -> void:
	if _reset_left <= 0.0:
		return
	_reset_left = maxf(_reset_left - delta, 0.0)
	var k: float = ease(1.0 - _reset_left / RESET_TIME, 0.4)  # ease out
	yaw_offset = lerp_angle(_reset_from.x, 0.0, k)
	pitch = lerpf(_reset_from.y, DEFAULT_PITCH, k)
	zoom_scale = lerpf(_reset_from.z, 1.0, k)


func _step_shake(delta: float) -> void:
	if _shake_left <= 0.0:
		_shake_offset = Vector3.ZERO
		return
	_shake_reroll -= delta
	if _shake_reroll <= 0.0:
		_shake_reroll = SHAKE_REROLL_S
		_shake_dir = (
			Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
			. normalized()
		)
		if _shake_dir == Vector3.ZERO:
			_shake_dir = Vector3.UP
	_shake_offset = _shake_dir * _shake_amp * (_shake_left / _shake_total)
	_shake_left -= delta


func _place(delta: float) -> void:
	var tp := Vector3.ZERO
	var heading: float = 0.0
	if target != null:
		tp = Vector3(target.global_position.x, 0.0, target.global_position.z)
		heading = float(target.get(&"heading"))
	var want: float = -heading if view_mode == ViewMode.BOAT_UP else 0.0
	if not _snapped:
		global_position = tp
		_yaw = want
		_snapped = true
	else:
		global_position = global_position.lerp(tp, 1.0 - exp(-FOLLOW_RATE * delta))
		_yaw = wrapf(lerp_angle(_yaw, want, 1.0 - exp(-delta / BOAT_UP_LAG_S)), -PI, PI)
	rotation = Vector3(0.0, rig_yaw(), 0.0)
	var d: float = distance()
	camera.position = Vector3(0.0, sin(pitch) * d, cos(pitch) * d)
	camera.global_position += _shake_offset
	var cp: Vector3 = camera.global_position
	var floor_y: float = Waves.height(Vector2(cp.x, cp.z)) + WATER_CLEARANCE
	if cp.y < floor_y:
		camera.global_position = Vector3(cp.x, floor_y, cp.z)
	camera.look_at(global_position + Vector3(0.0, LOOK_HEIGHT, 0.0), Vector3.UP)
	look_target.position = Vector3.ZERO
