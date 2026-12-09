class_name HorizonHaze
extends MeshInstance3D
## Horizon haze (ticket 72): an open cylinder around the camera, inside its far plane, drawn with
## shaders/horizon_haze.gdshader in the World Environment's fog colour (Weather.by_day, until
## the sky of ticket 15), so it greys with overcast and darkens at night. Knobs: WaterConfig
## horizon_haze_alpha, horizon_haze_deg, horizon_haze_radius_m.

const SHADER: Shader = preload("res://shaders/horizon_haze.gdshader")

var _mat: ShaderMaterial
var _height: float


func _ready() -> void:
	var c: WaterConfig = Waves.cfg()
	var r: float = c.horizon_haze_radius_m
	_height = r * tan(deg_to_rad(c.horizon_haze_deg * 1.5))
	var cyl := CylinderMesh.new()
	cyl.top_radius = r
	cyl.bottom_radius = r
	cyl.height = _height
	cyl.radial_segments = 96
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	mesh = cyl
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("strength", c.horizon_haze_alpha)
	_mat.set_shader_parameter("band_deg", c.horizon_haze_deg)
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0  # always drawn: it surrounds the camera
	top_level = true


func _process(_delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		var p: Vector3 = cam.global_position
		global_position = Vector3(p.x, _height * 0.5, p.z)
	var w3d: World3D = get_viewport().find_world_3d()
	var env: Environment = w3d.environment if w3d != null else null
	if env != null:
		_mat.set_shader_parameter("haze_color", env.fog_light_color)
	# Ticket 62: Learn's thick fog needs no band of its own, and the band (drawn last, over
	# everything) would veil the boats' lights just above the horizon.
	var fo: float = Weather.main.fog_overlay if Weather.main != null else 0.0
	_mat.set_shader_parameter("strength", Waves.cfg().horizon_haze_alpha * (1.0 - fo))
