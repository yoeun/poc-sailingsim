class_name SurfBand
extends MeshInstance3D
## The animated reef surf strip of an atoll (ticket 66): shaders/surf_band.gdshader scrolls and
## pulses it and fades it out in the lee in light wind; this node feeds it the wind and the
## sim clock each frame.

const SHADER: Shader = preload("res://shaders/surf_band.gdshader")
const KN: float = 0.514444

var _mat: ShaderMaterial


func _init() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	update_wind()


## Copies the wind at the island and the sim clock into the shader, and rides the tide.
func update_wind() -> void:
	position.y = Waves.tide_m
	_mat.set_shader_parameter(&"time_s", Clock.sim_time)
	if Wind.main == null:
		return
	var p := Vector2(global_position.x, global_position.z)
	var sf: Vector2 = Wind.main.speed_from_at(p)  # (speed m/s, from rad)
	_mat.set_shader_parameter(&"tws_kn", sf.x / KN)
	_mat.set_shader_parameter(&"wind_from", Vector2(sin(sf.y), -cos(sf.y)))


func material() -> ShaderMaterial:
	return _mat
