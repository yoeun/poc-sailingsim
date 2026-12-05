## Angled chase camera that orbits the boat. Boat-up by default (it swings
## round to stay behind the bow); north-up keeps it looking north. The right
## stick (or right mouse drag) orbits; pushing it up and down moves the camera
## along an arc, low and close to high and far. Clicking the stick (or C)
## puts it back to the default view. Mouse wheel and -/= zoom on top of that.
extends Node3D

const DEFAULT_PITCH := 0.30  # rad above the horizon, about 17 deg: horizon in the top third
const DEFAULT_DISTANCE := 32.0
const MIN_PITCH := 0.08
const MAX_PITCH := 1.48  # nearly straight down
const MIN_DISTANCE := 12.0
const MAX_DISTANCE := 250.0
const ORBIT_SPEED := 2.2  # rad/s at full stick
const TILT_SPEED := 1.2

var target  # boat.gd (Node3D)
var heading_up := true  # boat-up is the default view
var yaw_offset := 0.0  # player's orbit away from the default, rad
var pitch := DEFAULT_PITCH
var distance := DEFAULT_DISTANCE
var zoom_scale := 1.0  # extra zoom from the mouse wheel or -/= keys

var _cam: Camera3D
var _yaw := 0.0
var _snapped := false


func _ready() -> void:
	_cam = Camera3D.new()
	_cam.fov = 55.0
	_cam.near = 0.2
	_cam.far = 4000.0
	add_child(_cam)
	_cam.make_current()


func reset_view() -> void:
	yaw_offset = 0.0
	pitch = DEFAULT_PITCH
	zoom_scale = 1.0


## Horizontal direction the camera looks, for placing the ocean grid ahead.
func look_dir() -> Vector2:
	var f := -_cam.global_transform.basis.z
	var d := Vector2(f.x, f.z)
	return d.normalized() if d.length() > 0.001 else Vector2(0, -1)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera_mode"):
		heading_up = not heading_up
	elif event.is_action_pressed("camera_reset"):
		reset_view()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_scale = clampf(zoom_scale * 0.9, 0.4, 3.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_scale = clampf(zoom_scale * 1.1, 0.4, 3.0)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			reset_view()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			yaw_offset -= mm.relative.x * 0.005
			pitch = clampf(pitch + mm.relative.y * 0.004, MIN_PITCH, MAX_PITCH)


func _process(delta: float) -> void:
	if target == null:
		return
	var zoom := Input.get_axis("zoom_in", "zoom_out")
	if zoom != 0.0:
		zoom_scale = clampf(zoom_scale * exp(zoom * 1.2 * delta), 0.4, 3.0)
	var look := Input.get_vector("cam_left", "cam_right", "cam_up", "cam_down")
	yaw_offset = wrapf(yaw_offset - look.x * ORBIT_SPEED * delta, -PI, PI)
	pitch = clampf(pitch - look.y * TILT_SPEED * delta, MIN_PITCH, MAX_PITCH)
	# Higher views sit further back: low and close at the waterline, high and far overhead.
	var t := (pitch - MIN_PITCH) / (MAX_PITCH - MIN_PITCH)
	distance = clampf(lerpf(14.0, 120.0, t) * zoom_scale, MIN_DISTANCE, MAX_DISTANCE)

	var tp := Vector3(target.position.x, 0.0, target.position.z)
	var want_yaw: float = -target.heading if heading_up else 0.0
	if not _snapped:
		global_position = tp
		_yaw = want_yaw
		_snapped = true
	else:
		global_position = global_position.lerp(tp, 1.0 - exp(-6.0 * delta))
		_yaw = lerp_angle(_yaw, want_yaw, 1.0 - exp(-2.0 * delta))
	rotation = Vector3(0.0, _yaw + yaw_offset, 0.0)
	# Behind the boat (+Z is astern in the rig's frame), raised by pitch.
	_cam.position = Vector3(0.0, sin(pitch) * distance, cos(pitch) * distance)
	_cam.look_at(global_position + Vector3(0.0, 3.0, 0.0), Vector3.UP)
