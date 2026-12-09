extends LessonChecker
## Lesson C1 Boat checks (ticket 64): at the dock at dusk with the battery off and every breaker
## off (the `systems` param); in any order: the battery switch to 1, 2 or Both, the nav lights,
## VHF and instruments breakers on, the nav lights on and seen from the dock (NavLights lit and
## a sidelight visible from 20 m off the bow: with the lesson UI the view cuts there for 2 s),
## and a radio check answered on channel 9 or 68. Fail: the engine start refused because the
## battery is off.

const DOCK_VIEW_M: float = 20.0
const DOCK_VIEW_S: float = 2.0

var _cam: Camera3D
var _prev_cam: Camera3D
var _cam_t: float = 0.0


func _setup() -> void:
	any_order = true
	add_step("LESSON_C1_STEP_BATTERY")
	add_step("LESSON_C1_STEP_NAV_BREAKER")
	add_step("LESSON_C1_STEP_VHF_BREAKER")
	add_step("LESSON_C1_STEP_INSTRUMENTS")
	add_step("LESSON_C1_STEP_LIGHTS_SEEN")
	add_step("LESSON_C1_STEP_RADIO")


func _tick(dt: float) -> void:
	var b: PlayerBoat = boat()
	if b == null or b.systems == null:
		return
	var s: BoatSystems = b.systems
	if s.battery_on:
		complete_step(0)
	if bool(s.breakers.get(&"nav_lights", false)):
		complete_step(1)
	if bool(s.breakers.get(&"vhf", false)):
		complete_step(2)
	if bool(s.breakers.get(&"instruments", false)):
		complete_step(3)
	if not bool(steps[4]["done"]) and _cam == null and lights_seen(b):
		_show_from_dock(b)
	if _cam != null:
		_cam_t += dt
		if _cam_t >= DOCK_VIEW_S:
			_end_dock_view()


## The nav lights are lit and a sidelight shows to someone 20 m off the bow.
static func lights_seen(b: PlayerBoat) -> bool:
	var nl: NavLights = b.nav_lights
	if nl == null or not nl.lights_on():
		return false
	var p: BoatPhysics = b.physics
	var f: Vector2 = p.forward()
	var seen: Array[StringName] = nl.visible_from(Vector3(f.x, 0.0, f.y))
	return seen.has(&"port") or seen.has(&"starboard")


## With the lesson's UI: 2 s from a camera on the dock 20 m off the bow; without: at once.
func _show_from_dock(b: PlayerBoat) -> void:
	var r: LessonRunner = runner()
	if r == null or not r.show_ui or not b.is_inside_tree():
		complete_step(4)
		return
	var p: BoatPhysics = b.physics
	var f: Vector2 = p.forward()
	var eye := Vector3(p.pos.x + f.x * DOCK_VIEW_M, 2.0, p.pos.y + f.y * DOCK_VIEW_M)
	_prev_cam = b.get_viewport().get_camera_3d()
	_cam = Camera3D.new()
	_cam.name = "DockViewCamera"
	world.add_child(_cam)
	_cam.look_at_from_position(eye, Vector3(p.pos.x, 1.5, p.pos.y), Vector3.UP)
	_cam.make_current()
	_cam_t = 0.0
	complete_step(4)


func _end_dock_view() -> void:
	if _cam != null and is_instance_valid(_cam):
		_cam.queue_free()
	_cam = null
	if _prev_cam != null and is_instance_valid(_prev_cam):
		_prev_cam.make_current()


func _on_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"radio_check":
			if bool(data.get("answered", false)) and int(data.get("channel", 0)) in [9, 68]:
				complete_step(5)
		&"engine_refused":
			if data.get("reason") == &"battery_off":
				fail_now("LESSON_C1_FAIL_BATTERY_OFF")
	if result != Result.RUNNING:
		_end_dock_view()
