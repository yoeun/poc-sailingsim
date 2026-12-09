class_name GerstnerOcean
extends Node3D
## The Gerstner backend's visible sea (ticket 02): a near grid that follows the camera and a
## flat far ring. Wave numbers come only from Waves; the shader repeats Waves.displacement().

const SHADER: Shader = preload("res://shaders/ocean.gdshader")
const FAR_HOLE_RADIUS_M: float = 290.0
const FAR_SEGMENTS: int = 64
const FAR_Y: float = -0.05

@export var grid_cells: int = 200  # per side; settings presets use 100/150/200/150 (ticket 52)
@export var size_m: float = 600.0
@export var far_radius_m: float = 20000.0

var follow_target: Node3D  # camera rig look point; until ticket 09, the World's Camera3D

var _near: MeshInstance3D
var _far: MeshInstance3D
var _near_mat: ShaderMaterial
var _far_mat: ShaderMaterial


func _ready() -> void:
	process_priority = -100
	_near_mat = ShaderMaterial.new()
	_near_mat.shader = SHADER
	_near_mat.set_shader_parameter("far", false)
	_far_mat = ShaderMaterial.new()
	_far_mat.shader = SHADER
	_far_mat.set_shader_parameter("far", true)
	for m: ShaderMaterial in [_near_mat, _far_mat]:
		m.render_priority = -1  # see-through water: drawn before the wake and spray

	var plane := PlaneMesh.new()
	plane.size = Vector2(size_m, size_m)
	plane.subdivide_width = grid_cells - 1
	plane.subdivide_depth = grid_cells - 1
	_near = MeshInstance3D.new()
	_near.name = "Near"
	_near.mesh = plane
	_near.material_override = _near_mat
	_near.extra_cull_margin = 20.0
	add_child(_near)

	_far = MeshInstance3D.new()
	_far.name = "Far"
	_far.mesh = build_ring(FAR_HOLE_RADIUS_M, far_radius_m, FAR_SEGMENTS)
	_far.material_override = _far_mat
	_far.position.y = FAR_Y
	_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_far)
	_set_look()
	_update_uniforms()


## Rebuilds the near grid with n cells per side (graphics setting, ticket 52).
func set_grid_cells(n: int) -> void:
	grid_cells = maxi(n, 2)
	if _near == null:
		return
	var plane := PlaneMesh.new()
	plane.size = Vector2(size_m, size_m)
	plane.subdivide_width = grid_cells - 1
	plane.subdivide_depth = grid_cells - 1
	_near.mesh = plane
	_set_look()


## Region maps for the shader (RegionLoader.ocean_params()).
func set_region_maps(params: Dictionary) -> void:
	for m: ShaderMaterial in [_near_mat, _far_mat]:
		for k: String in params:
			m.set_shader_parameter(k, params[k])


func _process(_delta: float) -> void:
	if follow_target != null:
		var step: float = size_m / float(grid_cells)
		var t: Vector3 = follow_target.global_position
		var x: float = roundf(t.x / step) * step
		var z: float = roundf(t.z / step) * step
		_near.global_position = Vector3(x, Waves.tide_m, z)  # ticket 39: the tide lifts the sea
		_far.global_position = Vector3(x, FAR_Y + Waves.tide_m, z)
	_update_uniforms()


## Distance look knobs (WaterConfig, ticket 72).
func _set_look() -> void:
	var c: WaterConfig = Waves.cfg()
	for m: ShaderMaterial in [_near_mat, _far_mat]:
		m.set_shader_parameter("cell_m", size_m / float(grid_cells))
		m.set_shader_parameter("facet_full_px", c.facet_full_px)
		m.set_shader_parameter("facet_smooth_px", c.facet_smooth_px)
		m.set_shader_parameter("calm_facet_gain", c.calm_facet_gain)
		m.set_shader_parameter("calm_amp_lo_m", c.calm_amp_lo_m)
		m.set_shader_parameter("calm_amp_hi_m", c.calm_amp_hi_m)
		m.set_shader_parameter("aa_lo", c.normal_aa_lo)
		m.set_shader_parameter("aa_hi", c.normal_aa_hi)
		m.set_shader_parameter("rough_far", c.rough_far)
		m.set_shader_parameter("spec_far", c.spec_far)
		m.set_shader_parameter("crest_min_m", c.crest_min_m)
		m.set_shader_parameter("crest_full_m", c.crest_full_m)
		m.set_shader_parameter("shadow_strength", c.shadow_strength)
		m.set_shader_parameter("sheen_strength", c.sheen_strength)
		m.set_shader_parameter("sheen_power", c.sheen_power)
		m.set_shader_parameter("haze_start_m", c.haze_start_m)
		m.set_shader_parameter("haze_end_m", c.haze_end_m)
		m.set_shader_parameter("haze_max", c.haze_max)
		m.set_shader_parameter("fog_height_m", c.fog_height_m)
		m.set_shader_parameter("tone_noise_m", c.tone_noise_m)
		m.set_shader_parameter("tone_noise_amp", c.tone_noise_amp)


## The shader draws its own fog (the Environment's exponential density plus the horizon haze),
## so it follows Weather (density, and the background colour by day and overcast). Its colour is
## the background darkened by WaterConfig.haze_dim, not the fog colour: the far sea then melts
## into a horizon a little darker than the sky (a clean line, no pale band above darker water).
func _update_fog() -> void:
	var env: Environment = null
	if is_inside_tree():
		var w3d: World3D = get_viewport().find_world_3d()
		if w3d != null:
			env = w3d.environment
	var on: bool = env != null and env.fog_enabled
	for m: ShaderMaterial in [_near_mat, _far_mat]:
		m.set_shader_parameter("fog_enabled", on)
		if on:
			m.set_shader_parameter("fog_density", env.fog_density)
			var dim: float = Waves.cfg().haze_dim
			var haze: Color = env.background_color * Color(dim, dim, dim)
			# Ticket 62: in Learn's thick fog the far sea melts into the fog itself (no line).
			var fo: float = Weather.main.fog_overlay if Weather.main != null else 0.0
			m.set_shader_parameter("haze_color", haze.lerp(env.fog_light_color, fo))
		if env != null:
			# the sea reflects the sky it is under (the fixed day colour glowed at night)
			m.set_shader_parameter("sky_color", env.background_color)


func _update_uniforms() -> void:
	var dirs := PackedVector2Array()
	var amps := PackedFloat32Array()
	var lens := PackedFloat32Array()
	var phases := PackedFloat32Array()
	for w: Vector4 in Waves.components_now():
		phases.append(Waves.phase(dirs.size()))
		dirs.append(Vector2(w.x, w.y))
		amps.append(w.z)
		lens.append(w.w)
	while dirs.size() < 4:
		dirs.append(Vector2(0, 1))
		amps.append(0.0)
		lens.append(1.0)
		phases.append(0.0)
	for m: ShaderMaterial in [_near_mat, _far_mat]:
		m.set_shader_parameter("wave_dirs", dirs)
		m.set_shader_parameter("wave_amp", amps)
		m.set_shader_parameter("wave_len", lens)
		m.set_shader_parameter("wave_phase", phases)
		m.set_shader_parameter("steepness", Waves.cfg().steepness)
		m.set_shader_parameter("time", Clock.sim_time)
	_update_fog()


## Flat annulus in the xz plane, so the near grid shows through the hole.
static func build_ring(inner: float, outer: float, segments: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in segments:
		var a: float = TAU * float(i) / float(segments)
		var dir := Vector3(sin(a), 0.0, -cos(a))
		verts.append(dir * inner)
		verts.append(dir * outer)
		normals.append(Vector3.UP)
		normals.append(Vector3.UP)
	for i in segments:
		var i0: int = i * 2
		var i1: int = ((i + 1) % segments) * 2
		idx.append_array([i0, i0 + 1, i1, i1, i0 + 1, i1 + 1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
