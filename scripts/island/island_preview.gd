extends Node3D
## Look-around preview for island scenes: stand-in water and sky, and a 32 ft sloop at every berth or mooring
## the islands report through get_preview_info().
## Mouse: drag to orbit, wheel to zoom. Gamepad: right stick orbits, left stick pans, triggers zoom.
## Run with `-- --shots=<dir>` to save a fixed set of 1280x800 screenshots and quit.

const LP := preload("res://scripts/island/lowpoly.gd")
const BOATS := preload("res://scripts/island/boats.gd")
const WATER_SHADER := preload("res://shaders/island_preview_water.gdshader")

## Height of an extra "overview" shot over the whole scene (0 = none).
@export var overview_height := 0.0
## Only take the overview shot (for scenes with many islands).
@export var overview_only := false
@export var overview_center := Vector3.ZERO
@export var fog_density := 0.0004
@export_group("Look")
@export var sky_top := Color(0.20, 0.45, 0.82)
@export var sky_horizon := Color(0.70, 0.84, 0.95)
@export var sun_energy := 1.25
@export var sun_angle := Vector3(-50, -35, 0)
@export var water_shallow := Color(0.38, 0.90, 0.86)
@export var water_mid := Color(0.08, 0.68, 0.76)
@export var water_deep := Color(0.02, 0.27, 0.50)
@export_group("")
var cam: Camera3D
var yaw := 0.9
var pitch := -0.55
var dist := 140.0
var target := Vector3(0, 2, 0)
var capturing := false


func _ready() -> void:
	_setup_env()
	_add_water()
	var views := {}
	if overview_height > 0.0:
		views["0_overview"] = [overview_center + Vector3(0, overview_height, overview_height * 0.55), overview_center, 55.0]
		dist = overview_height
		target = overview_center
	for child in get_children():
		if not child.has_method("get_preview_info"):
			continue
		var info: Dictionary = child.get_preview_info()
		var xf: Transform3D = child.transform
		for b: Transform3D in info.berths:
			_add_sloop(xf * b)
		if overview_only:
			continue
		for n in info.views:
			var vw: Array = info.views[n]
			views[child.name.to_snake_case() + "_" + n] = [xf * (vw[0] as Vector3), xf * (vw[1] as Vector3), vw[2]]
	cam = Camera3D.new()
	cam.far = 6000.0
	add_child(cam)
	cam.current = true
	var shots := ""
	for a in OS.get_cmdline_user_args():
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


func _add_water() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30000, 30000)
	mi.mesh = pm
	var mat := ShaderMaterial.new()
	mat.shader = WATER_SHADER
	mat.set_shader_parameter("shallow_color", water_shallow)
	mat.set_shader_parameter("mid_color", water_mid)
	mat.set_shader_parameter("deep_color", water_deep)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## 32 ft sloop for scale.
func _add_sloop(xf: Transform3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = BOATS.sloop_mesh()
	mi.material_override = BOATS.material()
	mi.transform = xf
	add_child(mi)


func _capture(dir: String, views: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for n in views:
		var vw: Array = views[n]
		cam.fov = vw[2]
		cam.look_at_from_position(vw[0], vw[1], Vector3.UP)
		for i in 6:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(n + ".png"))
		print("saved ", n)
	get_tree().quit()


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT):
		yaw -= e.relative.x * 0.005
		pitch = clampf(pitch - e.relative.y * 0.005, -1.5, -0.03)
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist = maxf(dist * 0.9, 6.0)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist = minf(dist * 1.1, 3000.0)


func _process(delta: float) -> void:
	if capturing:
		return
	var r := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	var l := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if r.length() > 0.15:
		yaw -= r.x * delta * 1.8
		pitch = clampf(pitch - r.y * delta * 1.2, -1.5, -0.03)
	if l.length() > 0.15:
		var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
		var right := Vector3(cos(yaw), 0, -sin(yaw))
		target += (right * l.x - fwd * l.y) * delta * dist * 0.6
	var zoom := Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
	dist = clampf(dist * (1.0 - zoom * delta * 1.5), 6.0, 3000.0)
	_update_cam()


func _update_cam() -> void:
	cam.position = target + Basis.from_euler(Vector3(pitch, yaw, 0)) * Vector3(0, 0, dist)
	cam.look_at(target)
