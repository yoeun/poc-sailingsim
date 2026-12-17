class_name CloseSails
extends MeshInstance3D
## Close-up sails (#63): SailRig hands each sail's grid here in close-up. One surface per
## sail with UVs (u along the chord from the luff, v up the sail) and shaders/sail_close.gdshader:
## luff curl along the front 15% when the luff factor is above 0 (amplitude by the factor) and
## leech flutter on the back 10% when AoA > 20 deg or luffing, from the same AoA and luff values
## the HUD dials use (BoatPhysics.*_aoa, *_luffing). The main is drawn in a child "Main", so the
## first-person telltale view can fade it on its own (#6).

enum { MAIN, JIB }

const SHADER := preload("res://shaders/sail_close.gdshader")
## The shader's luff curl (uniform curl_m's default, LUFF_BAND), for luff_offset.
const CURL_M: float = 0.14
const LUFF_BAND: float = 0.15
## #6: the jib's luff tape (chord share, darkness 0-0.5) so its luff reads from the helm.
const JIB_LUFF_TAPE: float = 0.1
const JIB_TAPE_DARK: float = 0.5
## #6: the main a shade greyer than the jib, so the two sails read apart from the helm.
const MAIN_TONE: float = 0.66
const JIB_TONE: float = 0.8
const JIB_TAPE_COLOR := Color(0.1, 0.16, 0.3)  # navy, like a furling jib's UV strip

var _im := ImmediateMesh.new()
var _main_im := ImmediateMesh.new()
var _main: MeshInstance3D
var _mats: Array[ShaderMaterial] = []
var _on: bool = false
var _t: float = 0.0
var _tris: int = 0


func _ready() -> void:
	mesh = _im
	_main = MeshInstance3D.new()
	_main.name = "Main"
	_main.mesh = _main_im
	add_child(_main)
	for i in 2:
		var m := ShaderMaterial.new()
		m.shader = SHADER
		if i == JIB:  # #6: a wide, dark luff tape marks the jib's luff beside the mast
			m.set_shader_parameter(&"luff_tape", JIB_LUFF_TAPE)
			m.set_shader_parameter(&"tape_dark", JIB_TAPE_DARK)
			m.set_shader_parameter(&"tape_color", JIB_TAPE_COLOR)
			m.set_shader_parameter(&"cloth_tone", JIB_TONE)
		else:
			m.set_shader_parameter(&"cloth_tone", MAIN_TONE)
		_mats.append(m)
	visible = false


## Luff factor 0-1 from a sail's angle of attack: 0 at SailCoeffs.LUFF_DEG and above, 1 at
## 0 deg and when backed (the HUD shows "Luffing" below LUFF_DEG).
static func luff_factor(aoa_rad: float) -> float:
	if aoa_rad < 0.0:
		return 1.0
	return clampf(1.0 - rad_to_deg(aoa_rad) / SailCoeffs.LUFF_DEG, 0.0, 1.0)


## #6: how far the shader's luff curl moves the cloth at chord share u, height share v (m, along
## the sail's lee direction; negative = to windward), so the jib telltales can ride on it.
static func luff_offset(luff: float, u: float, v: float, t: float) -> float:
	if u >= LUFF_BAND:
		return 0.0
	var wave: float = 0.65 + 0.35 * sin(TAU * (2.2 * t - v * 3.0))
	return -luff * CURL_M * sin(PI * u / LUFF_BAND) * wave


func material(sail: int) -> ShaderMaterial:
	return _mats[sail]


## Starts a frame; `close` false draws nothing.
func begin(close: bool, t: float) -> void:
	_on = close
	_t = t
	_tris = 0
	_im.clear_surfaces()
	_main_im.clear_surfaces()


## Adds one sail grid ((cols + 1) x (rows + 1) points, row-major, row 0 at the foot, column 0
## at the luff). `lee` points to the sail's leeward side.
func sail(
	which: int,
	pts: PackedVector3Array,
	cols: int,
	rows: int,
	color: Color,
	lee: Vector3,
	luff: float,
	flutter: float
) -> void:
	if not _on:
		return
	var m: ShaderMaterial = _mats[which]
	m.set_shader_parameter(&"luff_amount", luff)
	m.set_shader_parameter(&"flutter_amount", flutter)
	m.set_shader_parameter(&"lee_dir", lee.normalized() if lee != Vector3.ZERO else Vector3.RIGHT)
	m.set_shader_parameter(&"sim_time", _t)
	var im: ImmediateMesh = _main_im if which == MAIN else _im
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, m)
	var w: int = cols + 1
	for r in rows:
		for k in cols:
			var i: int = r * w + k
			for c: int in [i, i + 1, i + w + 1, i, i + w + 1, i + w]:
				im.surface_set_color(color)
				im.surface_set_uv(Vector2(float(c % w) / cols, float(c / w) / rows))
				im.surface_add_vertex(pts[c])
	im.surface_end()
	_tris += rows * cols * 2


func end() -> void:
	visible = _on and _im.get_surface_count() + _main_im.get_surface_count() > 0


## #6: the main's transparency (0 = solid).
func set_main_transparency(transparency: float) -> void:
	_main.transparency = transparency


## Triangles drawn this frame (tests).
func triangle_count() -> int:
	return _tris
