class_name Flag
extends MeshInstance3D
## Small flag on the backstay streaming with the apparent wind: the node turns so the flag
## flies downwind, the cloth waves in a vertex shader (shaders/flag.gdshader) at
## 0.5 + 0.25 x AWS Hz (ticket 05's rate) and droops toward the stay in light air. Child of
## PlayerBoat (boat local space: starboard +X, up +Y, forward -Z).

const BACKSTAY_TOP := Vector3(0.0, HullMesh.MAST_TOP_Y, HullMesh.MAST_Z)
const BACKSTAY_FOOT := Vector3(0.0, 0.95, 4.8)
const HOIST_Y: float = 3.2  # top of the hoist, m above the waterline
const WIDTH_M: float = 0.75  # ticket 73: a little larger, to read from the chase camera
const HEIGHT_M: float = 0.5
const COLS: int = 12  # enough facets for the ripples to show (ticket 73)
const ROWS: int = 6
const HZ_BASE: float = 0.5
const HZ_PER_MPS: float = 0.25
const FULL_LIFT_AWS_MPS: float = 3.0
const AMP_M: float = 0.16  # ripple at the fly end, m, at FULL_AMP_AWS_MPS and over
const MIN_AMP_SHARE: float = 0.7  # share of AMP_M in light air
const FULL_AMP_AWS_MPS: float = 10.0
const COLOR := Color(0.8, 0.1, 0.12)

var physics: BoatPhysics

var _phase: float = 0.0
var _last_time: float = NAN
var _mat: ShaderMaterial


func _ready() -> void:
	var t: float = (BACKSTAY_TOP.y - HOIST_Y) / (BACKSTAY_TOP.y - BACKSTAY_FOOT.y)
	position = BACKSTAY_TOP.lerp(BACKSTAY_FOOT, t)
	mesh = _build_mesh()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-0.9, -0.9, -0.3), Vector3(1.8, 1.8, 0.6))  # shader moves it
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/flag.gdshader") as Shader
	_mat.set_shader_parameter("flag_color", COLOR)
	_mat.set_shader_parameter("flag_w", WIDTH_M)
	_mat.set_shader_parameter("flag_h", HEIGHT_M)
	_mat.set_shader_parameter("amp", AMP_M)
	material_override = _mat


static func flap_hz(aws_mps: float) -> float:
	return HZ_BASE + HZ_PER_MPS * aws_mps


## Yaw (rad, about local +Y) that points the flag's +X downwind of the apparent wind.
static func yaw_for(awa: float) -> float:
	var down := Vector3(-sin(awa), 0.0, cos(awa))  # boat local, where the air goes
	return atan2(-down.z, down.x)


func _process(_delta: float) -> void:
	if physics == null:
		return
	var now: float = Clock.sim_time
	var dt: float = 0.0 if is_nan(_last_time) else maxf(now - _last_time, 0.0)
	_last_time = now
	_phase = fmod(_phase + dt * flap_hz(physics.aws), 1000.0)
	rotation = Vector3(0.0, yaw_for(physics.awa), 0.0)
	_mat.set_shader_parameter("phase", _phase)
	_mat.set_shader_parameter("lift", clampf(physics.aws / FULL_LIFT_AWS_MPS, 0.0, 1.0))
	_mat.set_shader_parameter("amp", amp_at(physics.aws))


## Ripple amplitude at the fly end (m): stronger as the apparent wind builds (ticket 73).
static func amp_at(aws_mps: float) -> float:
	return AMP_M * lerpf(MIN_AMP_SHARE, 1.0, clampf(aws_mps / FULL_AMP_AWS_MPS, 0.0, 1.0))


func _build_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in ROWS:
		for k in COLS:
			var x0: float = WIDTH_M * float(k) / COLS
			var x1: float = WIDTH_M * float(k + 1) / COLS
			var y0: float = -HEIGHT_M * float(i) / ROWS
			var y1: float = -HEIGHT_M * float(i + 1) / ROWS
			for v: Vector3 in [
				Vector3(x0, y0, 0),
				Vector3(x1, y0, 0),
				Vector3(x1, y1, 0),
				Vector3(x0, y0, 0),
				Vector3(x1, y1, 0),
				Vector3(x0, y1, 0),
			]:
				st.set_normal(Vector3.BACK)
				st.add_vertex(v)
	return st.commit()
