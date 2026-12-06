extends Node
## Ticket 73: the wake by day and night. Needs a renderer, so it runs windowed, not in
## tools/check.sh:
##   godot --path . --resolution 1280x800 res://tests/wake_luminance.tscn
## Motors the boat at full ahead in a sunny calm for RUN_S, freezes the simulation, and renders
## the same view with and without the foam (wake, bow wave, prop wash) at 12:00, at 22:00 under a new moon and
## at 22:00 under a full moon. The wake's pixels are those the foam changes at noon. At 22:00
## the wake's mean luminance there must be at most NIGHT_TO_WATER x the water's (the same pixels
## without the foam) and at most NIGHT_TO_NOON x its noon value. Prints WAKELUM PASSED or
## WAKELUM FAILED and exits 0 or 1.

const DT: float = 1.0 / 60.0
const RUN_S: float = 30.0
const FULL_AHEAD: int = 5
const SHOT_SIZE := Vector2i(1280, 800)
const MASK_DELTA: float = 0.04  # luminance change that marks a pixel as foam at noon
const MIN_MASK_PX: int = 3000
const NIGHT_TO_WATER: float = 2.0
const NIGHT_TO_NOON: float = 0.25
const CAM_BACK_M: float = 14.0
const CAM_SIDE_M: float = 9.0
const CAM_UP_M: float = 9.0
const LOOK_AFT_M: float = 10.0
## [name, hour, moon phase on day 1 (0 new, 0.5 full)]
const CASES: Array = [["noon", 12.0, 0.25], ["night_new", 22.0, 0.0], ["night_full", 22.0, 0.5]]
const OUT_DIR: String = "res://tests/quality/out/wake_luminance/"

var _q: QualityScript
var _world: Node
var _cam: Camera3D


func _ready() -> void:
	_run.call_deferred()


## QualityScript's runner hooks.
func mark(_name: String) -> void:
	pass


func set_done() -> void:
	pass


func _run() -> void:
	get_window().size = SHOT_SIZE
	var sc := Scenario.new()
	sc.id = &"wake_luminance"
	sc.weather = &"sunny"
	sc.wind_kn = 0.0
	sc.time_of_day_h = 12.0
	_q = QualityScript.new()
	_q.runner = self
	_q.sc = sc
	_q.open_water(self, 0.0)
	_world = _q.world
	_world.set_physics_process(false)
	var dbg: Variant = _world.get("debug_root")
	if dbg != null:
		dbg.call("hide_all")
	var pm: Node = _world.call("pause_menu")
	if pm != null:
		pm.set("pause_on_focus_out", false)
	(_world.call("hud") as CanvasLayer).visible = false
	Waves.sea_scale = Waves.cfg().sea_scale_min
	var boat: PlayerBoat = _q.boat
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	_q.main_aoa_deg = NAN
	_q.jib_aoa_deg = NAN
	boat.motor.cmd_toggle()
	_q.helm_on = true
	var steps: int = roundi(RUN_S / DT)
	for i in steps:
		if boat.motor.state == Motor.State.RUNNING and boat.motor.step_index != FULL_AHEAD:
			boat.motor.cmd_set_step(FULL_AHEAD)
		Clock.paused = false
		_q.drive()
		_world.call("sim_step", DT)
		await get_tree().process_frame
	_place_camera(boat)
	var phase_saved: float = Clock.config.moon_phase_day1
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var shots: Dictionary = {}
	for c: Array in CASES:
		_light(float(c[1]), float(c[2]))
		shots[c[0]] = await _pair(String(c[0]))
	Clock.config.moon_phase_day1 = phase_saved
	get_tree().quit(_verdict(shots))


func _place_camera(boat: PlayerBoat) -> void:
	var xf: Transform3D = boat.global_transform
	var fwd: Vector3 = -xf.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var stbd: Vector3 = fwd.cross(Vector3.UP)
	var p: Vector3 = xf.origin
	_cam = Camera3D.new()
	_cam.fov = CameraRig.CHASE_FOV
	_cam.near = 0.1
	_cam.far = 4000.0
	add_child(_cam)
	_cam.global_position = p - fwd * CAM_BACK_M + stbd * CAM_SIDE_M + Vector3.UP * CAM_UP_M
	_cam.look_at(p - fwd * LOOK_AFT_M, Vector3.UP)
	_cam.current = true


## Lights the frozen scene for this hour and moon (the simulation does not step).
func _light(hour: float, moon_day1: float) -> void:
	Clock.config.moon_phase_day1 = moon_day1
	Clock.game_time = hour * 3600.0
	(_world.get("celestial") as Celestial).update(Clock.game_time)
	Weather.main.tick(0.0)


## Mean-able luminance images with and without the foam.
func _pair(name: String) -> Array[Image]:
	var with_foam: Image = await _grab(true)
	var without: Image = await _grab(false)
	with_foam.save_png(OUT_DIR + name + "_wake.png")
	without.save_png(OUT_DIR + name + "_nowake.png")
	return [with_foam, without]


func _grab(foam: bool) -> Image:
	for n: String in ["WakeTrail", "BowWave", "MotorFx"]:
		var node: Node3D = _q.boat.get_node_or_null(n) as Node3D
		if node != null:
			node.set_process(false)  # keep the frozen mesh
			node.visible = foam
			if node.has_method("update_tint"):
				node.call("update_tint")
	for i in 4:
		await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


static func lum(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


func _verdict(shots: Dictionary) -> int:
	var noon: Array = shots["noon"]
	var a: Image = noon[0]
	var b: Image = noon[1]
	var mask: Array[Vector2i] = []
	for y in a.get_height():
		for x in a.get_width():
			if lum(a.get_pixel(x, y)) - lum(b.get_pixel(x, y)) > MASK_DELTA:
				mask.append(Vector2i(x, y))
	print("WAKELUM mask %d px" % mask.size())
	if mask.size() < MIN_MASK_PX:
		print("WAKELUM FAILED: the wake covers too few pixels at noon")
		return 1
	var means: Dictionary = {}
	for k: String in shots:
		var pair: Array = shots[k]
		means[k] = [_mean(pair[0], mask), _mean(pair[1], mask)]
		print("WAKELUM %s: wake %.4f, water %.4f" % [k, means[k][0], means[k][1]])
	var ok: bool = true
	for k: String in ["night_new", "night_full"]:
		var to_water: float = means[k][0] / maxf(means[k][1], 1e-4)
		var to_noon: float = means[k][0] / maxf(means["noon"][0], 1e-4)
		var pass_k: bool = to_water <= NIGHT_TO_WATER and to_noon <= NIGHT_TO_NOON
		print(
			(
				"WAKELUM %s: wake / water %.2f (max %.1f), wake / noon wake %.2f (max %.2f) %s"
				% [k, to_water, NIGHT_TO_WATER, to_noon, NIGHT_TO_NOON, "ok" if pass_k else "FAIL"]
			)
		)
		ok = ok and pass_k
	print("WAKELUM PASSED" if ok else "WAKELUM FAILED")
	return 0 if ok else 1


static func _mean(img: Image, mask: Array[Vector2i]) -> float:
	var s: float = 0.0
	for p: Vector2i in mask:
		s += lum(img.get_pixel(p.x, p.y))
	return s / float(mask.size())
