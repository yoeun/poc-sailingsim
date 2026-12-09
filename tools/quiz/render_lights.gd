extends Node
## Bakes the night-lights quiz pictures (ticket 63): assets/quiz/lights/<config>.png, 480 x 270.
## Run windowed (needs a renderer; xvfb on Linux):
##   godot --path . tools/quiz/render_lights.tscn
## Night, a black sea, the vessel's hull barely visible; every lamp drawn by the ships' lamp
## shader (shaders/nav_light.gdshader) with its COLREGs Annex I arc: masthead 225 deg, sidelights
## 112.5 deg each, stern 135 deg, all-round 360 deg. The camera stands on the given relative
## bearing from the vessel (0 dead ahead, + starboard).

const OUT_DIR: String = "res://assets/quiz/lights/"
const SIZE := Vector2i(480, 270)
const SHADER: Shader = preload("res://shaders/nav_light.gdshader")
const WHITE := Color(1.0, 0.97, 0.9)
const RED := Color(1.0, 0.12, 0.08)
const GREEN := Color(0.15, 1.0, 0.4)
const YELLOW := Color(1.0, 0.78, 0.15)
const HULL := Color(0.2, 0.22, 0.25)
## Arcs: [centre deg, half width deg].
const MASTHEAD: Array[float] = [0.0, 112.5]
const PORT: Array[float] = [-56.25, 56.25]
const STBD: Array[float] = [56.25, 56.25]
const STERN: Array[float] = [180.0, 67.5]
const ROUND: Array[float] = [0.0, 180.0]

var _vp: SubViewport


## config -> { vessel: &"power" | &"ship" | &"sail", view_deg, lamps: [[pos, colour, arc]] }
func configs() -> Dictionary:
	var p_side := Vector3(2.6, 4.2, -3.0)
	var power: Array = [
		[Vector3(0, 8.0, -4.0), WHITE, MASTHEAD],
		[_mx(p_side), RED, PORT],
		[p_side, GREEN, STBD],
		[Vector3(0, 3.2, 9.6), WHITE, STERN],
	]
	var s_side := Vector3(0.55, 1.5, -3.6)
	var sail: Array = [
		[_mx(s_side), RED, PORT],
		[s_side, GREEN, STBD],
		[Vector3(0, 1.4, 4.6), WHITE, STERN],
	]
	var ship: Array = [
		[Vector3(0, 16.0, -26.0), WHITE, MASTHEAD],
		[Vector3(0, 22.0, 12.0), WHITE, MASTHEAD],
		[Vector3(-7.0, 9.0, -4.0), RED, PORT],
		[Vector3(7.0, 9.0, -4.0), GREEN, STBD],
		[Vector3(0, 7.0, 40.0), WHITE, STERN],
	]
	var top := Vector3(0, 13.2, -0.9)
	return {
		&"power_ahead": {"vessel": &"power", "view_deg": 0.0, "lamps": power},
		&"power_starboard": {"vessel": &"power", "view_deg": 80.0, "lamps": power},
		&"power_port": {"vessel": &"power", "view_deg": -80.0, "lamps": power},
		&"power_astern": {"vessel": &"power", "view_deg": 180.0, "lamps": power},
		&"power_long_ahead": {"vessel": &"ship", "view_deg": 0.0, "lamps": ship},
		&"sail_ahead": {"vessel": &"sail", "view_deg": 0.0, "lamps": sail},
		&"sail_starboard": {"vessel": &"sail", "view_deg": 80.0, "lamps": sail},
		&"sail_astern": {"vessel": &"sail", "view_deg": 180.0, "lamps": sail},
		&"sail_tricolour":
		{
			"vessel": &"sail",
			"view_deg": 0.0,
			"lamps":
			[
				[top + Vector3(-0.3, 0, 0), RED, PORT],
				[top + Vector3(0.3, 0, 0), GREEN, STBD],
				[top, WHITE, STERN]
			],
		},
		&"anchored": {"vessel": &"sail", "view_deg": 35.0, "lamps": [[top, WHITE, ROUND]]},
		&"towing_astern":
		{
			"vessel": &"power",
			"view_deg": 180.0,
			"lamps":
			[
				[Vector3(0, 8.0, -4.0), WHITE, MASTHEAD],
				[Vector3(0, 6.4, -4.0), WHITE, MASTHEAD],
				[_mx(p_side), RED, PORT],
				[p_side, GREEN, STBD],
				[Vector3(0, 3.2, 9.6), WHITE, STERN],
				[Vector3(0, 5.0, 9.6), YELLOW, STERN]
			],
		},
		&"trawling_ahead":
		{
			"vessel": &"power",
			"view_deg": 0.0,
			"lamps":
			[
				[Vector3(0, 8.6, -1.0), GREEN, ROUND],
				[Vector3(0, 6.8, -1.0), WHITE, ROUND],
				[_mx(p_side), RED, PORT],
				[p_side, GREEN, STBD],
				[Vector3(0, 3.2, 9.6), WHITE, STERN]
			],
		},
		&"nuc":
		{
			"vessel": &"power",
			"view_deg": 30.0,
			"lamps": [[Vector3(0, 8.6, -1.0), RED, ROUND], [Vector3(0, 6.8, -1.0), RED, ROUND]],
		},
		&"ram":
		{
			"vessel": &"power",
			"view_deg": 30.0,
			"lamps":
			[
				[Vector3(0, 9.4, -1.0), RED, ROUND],
				[Vector3(0, 7.8, -1.0), WHITE, ROUND],
				[Vector3(0, 6.2, -1.0), RED, ROUND]
			],
		},
	}


static func _mx(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, v.z)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_bake.call_deferred()


func _bake() -> void:
	var all: Dictionary = configs()
	for id: StringName in all:
		var root: Node = _build(all[id])
		for i in 8:
			await RenderingServer.frame_post_draw
		var img: Image = _vp.get_texture().get_image()
		var path: String = ProjectSettings.globalize_path(OUT_DIR + String(id) + ".png")
		img.save_png(path)
		print("render_lights: ", path)
		root.queue_free()
		await get_tree().process_frame
	get_tree().quit(0)


func _build(c: Dictionary) -> Node:
	var holder := SubViewportContainer.new()
	holder.size = Vector2(SIZE)
	add_child(holder)
	_vp = SubViewport.new()
	_vp.size = SIZE
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	holder.add_child(_vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.012, 0.018, 0.035)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.5, 0.55, 0.7)
	e.ambient_light_energy = 0.18
	e.glow_enabled = true
	e.glow_intensity = 1.1
	e.glow_bloom = 0.15
	e.glow_hdr_threshold = 0.9
	env.environment = e
	_vp.add_child(env)
	var sea := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(4000.0, 4000.0)
	sea.mesh = plane
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.004, 0.006, 0.01)
	sm.roughness = 0.15
	sea.material_override = sm
	_vp.add_child(sea)
	var vessel := Node3D.new()
	_vp.add_child(vessel)
	var kind: StringName = c["vessel"]
	_silhouette(vessel, kind)
	for l: Array in c["lamps"]:
		_lamp(vessel, l[0], l[1], l[2])
	var length: float = {&"power": 22.0, &"ship": 90.0, &"sail": 10.0}[kind]
	var height: float = {&"power": 9.0, &"ship": 22.0, &"sail": 13.5}[kind]
	var b: float = deg_to_rad(float(c["view_deg"]))
	var dist: float = maxf(length, height * 1.8) * 2.4
	var dir := Vector3(sin(b), 0.0, -cos(b))
	var look := Vector3(0.0, height * 0.45, 0.0)
	var cam := Camera3D.new()
	cam.fov = 26.0
	cam.far = 5000.0
	_vp.add_child(cam)
	cam.look_at_from_position(look + dir * dist + Vector3.UP * 2.0, look, Vector3.UP)
	cam.current = true
	return holder


func _box(parent: Node3D, size: Vector3, pos: Vector3) -> void:
	var m := BoxMesh.new()
	m.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_color = HULL
	mi.material_override = mat
	parent.add_child(mi)


## A dark low-poly shape of the vessel, barely visible against the night.
func _silhouette(v: Node3D, kind: StringName) -> void:
	match kind:
		&"power":
			_box(v, Vector3(5.0, 2.6, 20.0), Vector3(0, 1.0, 0.5))
			_box(v, Vector3(4.0, 2.2, 7.0), Vector3(0, 3.4, -0.5))
			_box(v, Vector3(0.25, 6.0, 0.25), Vector3(0, 5.0, -4.0))
		&"ship":
			_box(v, Vector3(13.0, 6.0, 88.0), Vector3(0, 3.0, 5.0))
			_box(v, Vector3(11.0, 10.0, 12.0), Vector3(0, 10.0, 30.0))
			_box(v, Vector3(0.5, 14.0, 0.5), Vector3(0, 9.0, -26.0))
		&"sail":
			_box(v, Vector3(3.0, 1.2, 9.5), Vector3(0, 0.6, 0.0))
			_box(v, Vector3(0.15, 12.5, 0.15), Vector3(0, 7.0, -0.9))
			_box(v, Vector3(0.1, 0.1, 4.2), Vector3(0, 2.0, 1.2))


func _lamp(v: Node3D, pos: Vector3, col: Color, arc: Array[float]) -> void:
	for sprite: bool in [false, true]:
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.set_shader_parameter(&"lamp_color", col)
		mat.set_shader_parameter(&"energy", 2.2)
		mat.set_shader_parameter(&"arc_center_deg", arc[0])
		mat.set_shader_parameter(&"arc_half_deg", arc[1])
		mat.set_shader_parameter(&"sprite", sprite)
		mat.set_shader_parameter(&"glow_m", 1.2)
		mat.set_shader_parameter(&"min_px", 7.0)
		mat.set_shader_parameter(&"toward_cam_m", 1.0)
		mat.set_shader_parameter(&"fade_start_m", 5000.0)
		mat.set_shader_parameter(&"fade_end_m", 6000.0)
		var mi := MeshInstance3D.new()
		if sprite:
			var q := QuadMesh.new()
			q.size = Vector2.ONE
			mi.mesh = q
		else:
			var s := SphereMesh.new()
			s.radius = 0.15
			s.height = 0.3
			mi.mesh = s
		mi.material_override = mat
		mi.position = pos
		mi.extra_cull_margin = 100.0
		v.add_child(mi)
