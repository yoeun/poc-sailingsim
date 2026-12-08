extends Node3D
## Look-around preview for islands (ported from the proof of concept): sky, sun, the game's
## ocean, and a 32 ft sloop at every berth the islands report through get_preview_info().
## Mouse: drag to orbit, wheel to zoom. Gamepad: right stick orbits, left stick pans, triggers zoom.
## Run with `-- --shots=<dir>` to save 1280 × 800 shots of every named view and quit; add
## `--night` for a night sky with the mark lights flashing (ticket 66: the atoll, the marina
## town and a row of every navigation mark kind).

const OCEAN_SCENE: PackedScene = preload("res://world/ocean.tscn")
const SHOT_SIZE := Vector2i(1280, 800)
const MARK_ROW := Vector3(-60.0, 0.0, 160.0)

@export var fog_density: float = 0.0004
@export var sky_top := Color(0.20, 0.45, 0.82)
@export var sky_horizon := Color(0.70, 0.84, 0.95)
@export var sun_energy: float = 1.25
@export var sun_angle := Vector3(-50, -35, 0)

var cam: Camera3D
var yaw: float = 0.9
var pitch: float = -0.55
var dist: float = 140.0
var target := Vector3(0, 2, 0)
var capturing: bool = false

var night: bool = false
var marks: MarksLayer


func _ready() -> void:
	night = OS.get_cmdline_user_args().has("--night")
	if night:
		sky_top = Color(0.01, 0.02, 0.05)
		sky_horizon = Color(0.03, 0.05, 0.09)
		sun_energy = 0.05
	_setup_env()
	_add_mark_row()
	var views: Dictionary = {}
	views["marks"] = [
		MARK_ROW + Vector3(-12.0, 4.0, 30.0), MARK_ROW + Vector3(22.0, 1.5, 0.0), 55.0
	]
	for child: Node in get_children():
		var isl: Island = child as Island
		if isl == null:
			continue
		var info: Dictionary = isl.get_preview_info()
		var xf: Transform3D = isl.transform
		for b: Transform3D in info["berths"]:
			_add_sloop(xf * b)
		var iv: Dictionary = info["views"]
		for n: String in iv:
			var vw: Array = iv[n]
			views[String(isl.name).to_snake_case() + "_" + n] = [
				xf * (vw[0] as Vector3), xf * (vw[1] as Vector3), vw[2]
			]
	cam = Camera3D.new()
	cam.far = 9000.0
	add_child(cam)
	cam.current = true
	var ocean: Node3D = OCEAN_SCENE.instantiate() as Node3D
	add_child(ocean)
	ocean.set(&"follow_target", cam)
	var shots: String = ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.substr(8)
	if shots != "":
		capturing = true
		_capture(shots, views)
	else:
		_update_cam()


func _setup_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = sky_top
	sm.sky_horizon_color = sky_horizon
	sm.ground_horizon_color = sky_horizon
	sm.ground_bottom_color = Color(0.05, 0.25, 0.45)
	var sky := Sky.new()
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = sky_horizon
	env.fog_density = fog_density
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = sun_angle
	sun.light_energy = sun_energy
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 350.0
	add_child(sun)


## One mark of every kind in a row along +x from MARK_ROW (lit at night).
func _add_mark_row() -> void:
	var r := RegionData.new()
	var lights: Array[String] = [
		"Fl R 4s", "Fl G 4s", "Mo(A) W 8s", "Fl(2) W 5s", "", "Fl W 10s", "", "", "", "Fl G 3s"
	]
	for k: int in MarkData.Kind.size():
		var m := MarkData.new()
		m.id = StringName("preview_%d" % k)
		m.kind = k as MarkData.Kind
		m.position = Vector2(MARK_ROW.x + k * 5.0, MARK_ROW.z)
		m.light = lights[k]
		r.marks.append(m)
	marks = MarksLayer.new()
	add_child(marks)
	marks.force_lit = 1 if night else 0
	marks.setup(r)


## 32 ft sloop for scale.
func _add_sloop(xf: Transform3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = BoatMeshes.sloop_mesh()
	mi.material_override = BoatMeshes.material()
	mi.transform = xf
	add_child(mi)


func _capture(dir: String, views: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	get_window().size = SHOT_SIZE
	for n: String in views:
		var vw: Array = views[n]
		cam.fov = vw[2]
		cam.look_at_from_position(vw[0], vw[1], Vector3.UP)
		for i: int in 8:
			await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		if img.get_size() != SHOT_SIZE:
			img.resize(SHOT_SIZE.x, SHOT_SIZE.y, Image.INTERPOLATE_LANCZOS)
		img.save_png(dir.path_join(n + ".png"))
		print("saved ", n)
	get_tree().quit()


func _unhandled_input(e: InputEvent) -> void:
	var mm: InputEventMouseMotion = e as InputEventMouseMotion
	if mm != null and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
		yaw -= mm.relative.x * 0.005
		pitch = clampf(pitch - mm.relative.y * 0.005, -1.5, -0.03)
		return
	var mb: InputEventMouseButton = e as InputEventMouseButton
	if mb != null and mb.pressed:
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist = maxf(dist * 0.9, 6.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist = minf(dist * 1.1, 6000.0)


func _process(delta: float) -> void:
	if capturing:
		return
	var r := Vector2(
		Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
	)
	var l := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if r.length() > 0.15:
		yaw -= r.x * delta * 1.8
		pitch = clampf(pitch - r.y * delta * 1.2, -1.5, -0.03)
	if l.length() > 0.15:
		var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
		var right := Vector3(cos(yaw), 0, -sin(yaw))
		target += (right * l.x - fwd * l.y) * delta * dist * 0.6
	var zoom: float = (
		Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
	)
	dist = clampf(dist * (1.0 - zoom * delta * 1.5), 6.0, 6000.0)
	_update_cam()


func _update_cam() -> void:
	cam.position = target + Basis.from_euler(Vector3(pitch, yaw, 0)) * Vector3(0, 0, dist)
	cam.look_at(target)
