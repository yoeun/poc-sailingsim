class_name NavLight
extends Node3D
## One navigation lamp (ticket 30): a small emissive lens and a camera-facing glow sprite, both
## drawn by shaders/nav_light.gdshader only while the camera is inside the lamp's horizontal
## arc, plus (High graphics preset only) a short-range OmniLight3D of the same colour. Child
## of NavLights, unrotated, so its frame is the boat's (forward -Z, starboard +X).

const SHADER: Shader = preload("res://shaders/nav_light.gdshader")
const LENS_RADIUS_M: float = 0.05
const HOUSING_COLOR := Color(0.12, 0.12, 0.13)
const OMNI_RANGE_M: float = 6.0
const OMNI_ENERGY: float = 0.6
const SOFT_DEG: float = 2.0
const GLOW_M: float = 0.4
const MIN_PX: float = 3.0
const NM: float = 1852.0
const FADE_START_M: float = 2.0 * NM
const FADE_END_M: float = 3.0 * NM
const TOWARD_CAM_M: float = 0.6  # the glow is drawn this far toward the camera (no clipping)

var id: StringName
var color: Color
var arc_center_deg: float  # relative bearing of the arc's centre: 0 ahead, + starboard
var arc_half_deg: float  # 180 = all round

var lit: bool = false:
	set = set_lit

var toward_cam_m: float = TOWARD_CAM_M

var _omni: OmniLight3D
var _lit_nodes: Array[Node3D] = []


## A lamp `lamp_id` at `pos` (boat local) showing `col` over arc_half each side of arc_center
## (degrees, relative bearing). with_omni adds the real light (High preset).
func setup(
	lamp_id: StringName, pos: Vector3, col: Color, center: float, half: float, with_omni: bool
) -> NavLight:
	id = lamp_id
	name = String(lamp_id).capitalize().replace(" ", "") + "Light"
	position = pos
	color = col
	arc_center_deg = center
	arc_half_deg = half
	var housing := BoxMesh.new()
	housing.size = Vector3(0.1, 0.08, 0.1)
	add_child(HullMesh.flat(housing, HOUSING_COLOR, Vector3(0.0, -0.07, 0.0)))
	var lens := SphereMesh.new()
	lens.radius = LENS_RADIUS_M
	lens.height = LENS_RADIUS_M * 2.0
	lens.radial_segments = 8
	lens.rings = 4
	var lens_mi: MeshInstance3D = _instance(lens, false)
	lens_mi.name = "Lens"
	add_child(lens_mi)
	_lit_nodes.append(lens_mi)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var glow: MeshInstance3D = _instance(quad, true)
	glow.name = "Glow"
	# The sprite is resized in the shader; keep it from being culled by its unit bounds.
	glow.extra_cull_margin = FADE_END_M
	add_child(glow)
	_lit_nodes.append(glow)
	if with_omni:
		_omni = OmniLight3D.new()
		_omni.omni_range = OMNI_RANGE_M
		_omni.light_energy = OMNI_ENERGY
		_omni.light_color = col
		_omni.shadow_enabled = false
		add_child(_omni)
		_lit_nodes.append(_omni)
	set_lit(false)
	return self


## Lamp on or off (the housing stays).
func set_lit(on: bool) -> void:
	lit = on
	for n: Node3D in _lit_nodes:
		n.visible = on


func has_omni() -> bool:
	return _omni != null


## True when an observer at this relative bearing (degrees, 0 ahead, + starboard) is inside
## the arc (edges included).
func covers(rel_deg: float) -> bool:
	if arc_half_deg >= 180.0:
		return true
	return (
		absf(angle_difference(deg_to_rad(arc_center_deg), deg_to_rad(rel_deg)))
		<= (deg_to_rad(arc_half_deg) + 1e-6)
	)


func _instance(mesh: Mesh, sprite: bool) -> MeshInstance3D:
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter(&"lamp_color", color)
	mat.set_shader_parameter(&"arc_center_deg", arc_center_deg)
	mat.set_shader_parameter(&"arc_half_deg", arc_half_deg)
	mat.set_shader_parameter(&"soft_deg", SOFT_DEG)
	mat.set_shader_parameter(&"sprite", sprite)
	mat.set_shader_parameter(&"glow_m", GLOW_M)
	mat.set_shader_parameter(&"min_px", MIN_PX)
	mat.set_shader_parameter(&"fade_start_m", FADE_START_M)
	mat.set_shader_parameter(&"fade_end_m", FADE_END_M)
	mat.set_shader_parameter(&"toward_cam_m", toward_cam_m)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
