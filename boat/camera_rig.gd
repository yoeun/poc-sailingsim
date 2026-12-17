class_name CameraRig
extends Node3D
## Angled chase camera that orbits the boat. Boat-up by default (it swings round to stay
## behind the bow); north-up keeps it looking north. The right stick (or right mouse drag)
## orbits and moves the camera along an arc, low and close to high and far. R3 / C resets
## (routed by InputRouter).
## Issue #118: with big seas on the rig goes up and down with the long waves under the boat, and the
## camera rises over a crest that stands between it and the boat.
## It never dips below the water and shakes briefly on Events.camera_shake.
## FIRST_PERSON (#63) hands the camera to a FirstPersonRig child: the helm view, with the
## right stick turning the head, R3 / C tap to look ahead. The telltale view (#6) is toggled by
## T (any view: from a chase view it goes to first person and back) or an R3 / C hold in first
## person; an R3 / C tap, Tab, the chart, a menu or the command wheel leave it. It fades the
## target's mainsail, mast, boom and stays (set_rig_transparency).

signal view_mode_changed(mode: ViewMode)

enum ViewMode { BOAT_UP, NORTH_UP, FIRST_PERSON }

const DEFAULT_PITCH := 0.20  # rad above the horizon (11 deg; #135: about 5 m up, 23 m back)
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
const SIGHT_SAMPLES := 6  # points along the sight line (#118)
const SIGHT_FROM := 0.3  # ... from this share of the way: the hull hides the water nearer
const RESET_TIME := 0.4
const SHAKE_REROLL_S := 0.03
const REDUCED_SHAKE_SCALE := 0.3
const CHASE_NEAR := 0.2
const CHASE_FOV := 55.0
## View tap order (spec I1), in Cruise and Learn.
const CYCLE: Array[ViewMode] = [ViewMode.BOAT_UP, ViewMode.NORTH_UP, ViewMode.FIRST_PERSON]

var target: Node3D
var view_mode: ViewMode = ViewMode.BOAT_UP
var yaw_offset: float = 0.0
var pitch: float = DEFAULT_PITCH
var zoom_scale: float = 1.0  # mouse wheel / extra zoom, 0.4-3.0
## Field of view of the chase views (degrees). Quality stills narrow it (a telephoto view).
var chase_fov: float = CHASE_FOV
var camera: Camera3D
var look_target: Node3D  # Ocean.follow_target: a child at the look point
var first_person: FirstPersonRig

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
var _lift: float = 0.0  # #118: m the camera stands higher to see over the crests
var _rig_fade: float = 0.0  # transparency last handed to the target's rig (#6)
var _rig_fade_target: Node3D
var _telltale_from: ViewMode = ViewMode.FIRST_PERSON  # the view the telltale view came from (#6)


func _ready() -> void:
	process_priority = 10  # after the boat has placed its visual
	camera = get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Camera3D"
		add_child(camera)
	camera.fov = CHASE_FOV
	camera.near = CHASE_NEAR
	camera.far = 4000.0
	camera.current = true
	look_target = get_node_or_null("LookPoint") as Node3D
	if look_target == null:
		look_target = Node3D.new()
		look_target.name = "LookPoint"
		add_child(look_target)
	first_person = get_node_or_null("FirstPersonRig") as FirstPersonRig
	if first_person == null:
		first_person = FirstPersonRig.new()
		first_person.name = "FirstPersonRig"
		add_child(first_person)
	if not Events.camera_shake.is_connected(shake):
		Events.camera_shake.connect(shake)
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)
	if not InputRouter.context_changed.is_connected(_on_context_changed):
		InputRouter.context_changed.connect(_on_context_changed)


## Routed commands from InputRouter: View tap, R3 / C tap, and T or (first person) R3 / C hold.
func _on_command(name: StringName) -> void:
	match name:
		&"view_cycle":
			cycle_view()
		&"camera_reset":
			if telltale_view_on():
				leave_telltale_view()
			else:
				reset_view()
		&"telltale_toggle":
			toggle_telltale_view()


## #6: the chart, a menu, the Systems overlay or the command wheel leave the telltale view.
func _on_context_changed(ctx: InputRouter.Context) -> void:
	if (
		ctx
		in [
			InputRouter.Context.CHART,
			InputRouter.Context.MENUS,
			InputRouter.Context.SYSTEMS,
			InputRouter.Context.COMMAND_WHEEL,
		]
	):
		leave_telltale_view()


func telltale_view_on() -> bool:
	return view_mode == ViewMode.FIRST_PERSON and first_person.telltale_view_on()


## #6 (T, or an R3 / C hold in first person): shows the telltale view, from a chase view by way of
## first person, or leaves it.
func toggle_telltale_view() -> void:
	if telltale_view_on():
		leave_telltale_view()
		return
	_telltale_from = view_mode
	set_view_mode(ViewMode.FIRST_PERSON)
	first_person.look_at_telltales()


## Leaves the telltale view for the view it was shown from (eased back to the helm, or a cut to
## the chase view).
func leave_telltale_view() -> void:
	if not telltale_view_on():
		return
	first_person.release_telltales()
	set_view_mode(_telltale_from)


## Eases yaw_offset, pitch and zoom back to the defaults over 0.4 s (first person: the head
## back to ahead over 0.25 s).
func reset_view() -> void:
	if view_mode == ViewMode.FIRST_PERSON:
		first_person.reset_look()
		return
	_reset_from = Vector3(yaw_offset, pitch, zoom_scale)
	_reset_left = RESET_TIME


## Tap View / Tab: BOAT_UP -> NORTH_UP -> FIRST_PERSON -> BOAT_UP. From the telltale view (#6):
## the view after the one it was shown from.
func cycle_view() -> void:
	var from: ViewMode = _telltale_from if telltale_view_on() else view_mode
	set_view_mode(CYCLE[(CYCLE.find(from) + 1) % CYCLE.size()])


## Switches the view (Learn lessons start in FIRST_PERSON, #82); this also ends the telltale view
## (#6). First person turns on InputRouter's FIRST_PERSON context (right stick look, R3 tap / hold).
func set_view_mode(mode: ViewMode) -> void:
	if first_person != null:
		first_person.release_telltales(mode != ViewMode.FIRST_PERSON)
	if mode == view_mode:
		return
	view_mode = mode
	var fp: bool = mode == ViewMode.FIRST_PERSON
	InputRouter.request_context(InputRouter.Context.FIRST_PERSON, fp)
	view_mode_changed.emit(view_mode)


func _exit_tree() -> void:
	if view_mode == ViewMode.FIRST_PERSON:
		InputRouter.request_context(InputRouter.Context.FIRST_PERSON, false)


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
	if view_mode == ViewMode.FIRST_PERSON:
		var fm := event as InputEventMouseMotion
		if fm != null and fm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			first_person.mouse_look(fm.relative)
		return
	if event is InputEventMouseButton and event.pressed:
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
	if view_mode == ViewMode.FIRST_PERSON:
		_place_first_person(delta)
	else:
		camera.fov = chase_fov
		camera.near = CHASE_NEAR
		_fade_rig(0.0)


func _place_first_person(delta: float) -> void:
	first_person.boat = target
	first_person.step(delta, InputRouter.look_stick_raw())
	_fade_rig(first_person.telltale_blend() * (1.0 - FirstPersonRig.RIG_OPACITY))
	camera.fov = first_person.fov()
	camera.near = FirstPersonRig.NEAR
	var t: Transform3D = first_person.camera_transform()
	t.origin += _shake_offset
	camera.global_transform = t


## #6: the telltale view fades the target's mainsail, mast, boom and stays (0 = solid).
func _fade_rig(transparency: float) -> void:
	if target == null or (transparency == _rig_fade and target == _rig_fade_target):
		return
	_rig_fade = transparency
	_rig_fade_target = target
	if target.has_method(&"set_rig_transparency"):
		target.call(&"set_rig_transparency", transparency)


func _read_stick(delta: float) -> void:
	if view_mode == ViewMode.FIRST_PERSON:
		return
	var look: Vector2 = InputRouter.look_stick()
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
	if Waves.swell != null:
		global_position.y = Waves.swell_height(Vector2(tp.x, tp.z)) - Waves.tide_m
	else:
		global_position.y = 0.0
	rotation = Vector3(0.0, rig_yaw(), 0.0)
	var d: float = distance()
	camera.position = Vector3(0.0, sin(pitch) * d, cos(pitch) * d)
	camera.global_position += _shake_offset
	if Waves.swell != null:
		_see_over_crests(delta, Vector2(tp.x, tp.z))
	var cp: Vector3 = camera.global_position
	var floor_y: float = Waves.height(Vector2(cp.x, cp.z)) + WATER_CLEARANCE
	if cp.y < floor_y:
		camera.global_position = Vector3(cp.x, floor_y, cp.z)
	# Never look up at the boat: low and close (MIN_PITCH) the look point comes down to the
	# camera's height, so the horizon stays near mid-screen instead of dropping to the bottom
	# fifth (#93's horizon check on the chase_low preset).
	var look_h: float = minf(LOOK_HEIGHT, camera.global_position.y - global_position.y)
	camera.look_at(global_position + Vector3(0.0, maxf(look_h, 0.0), 0.0), Vector3.UP)
	look_target.position = Vector3.ZERO


## Issue #118: lifts the camera until its sight line to the boat clears the water between them, at
## once as a crest comes and easing down after it.
func _see_over_crests(delta: float, boat: Vector2) -> void:
	var c: SwellConfig = Swell.cfg()
	var cp: Vector3 = camera.global_position
	var aim: float = Waves.height(boat) + c.camera_aim_m
	var need: float = 0.0
	for i: int in SIGHT_SAMPLES:
		var s: float = lerpf(SIGHT_FROM, 1.0, float(i) / float(SIGHT_SAMPLES - 1))
		var water: float = Waves.height(boat.lerp(Vector2(cp.x, cp.z), s))
		need = maxf(need, aim + (water + c.camera_clear_m - aim) / s - cp.y)
	_lift = maxf(need, _lift * exp(-delta / c.camera_ease_s))
	camera.global_position.y += _lift
