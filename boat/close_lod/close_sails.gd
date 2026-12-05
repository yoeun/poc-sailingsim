class_name CloseSails
extends MeshInstance3D
## Close-up sails (ticket 33): SailRig hands each sail's grid here in close-up. One surface per
## sail with UVs (u along the chord from the luff, v up the sail) and shaders/sail_close.gdshader:
## luff curl along the front 15% when the luff factor is above 0 (amplitude by the factor) and
## leech flutter on the back 10% when AoA > 20 deg or luffing, from the same AoA and luff values
## the HUD dials use (BoatPhysics.*_aoa, *_luffing).

enum { MAIN, JIB }

const SHADER := preload("res://shaders/sail_close.gdshader")

var _im := ImmediateMesh.new()
var _mats: Array[ShaderMaterial] = []
var _on: bool = false
var _t: float = 0.0
var _tris: int = 0


func _ready() -> void:
	mesh = _im
	for i in 2:
		var m := ShaderMaterial.new()
		m.shader = SHADER
		_mats.append(m)
	visible = false


## Luff factor 0-1 from a sail's angle of attack: 0 at SailCoeffs.LUFF_DEG and above, 1 at
## 0 deg and when backed (the HUD shows "Luffing" below LUFF_DEG).
static func luff_factor(aoa_rad: float) -> float:
	if aoa_rad < 0.0:
		return 1.0
	return clampf(1.0 - rad_to_deg(aoa_rad) / SailCoeffs.LUFF_DEG, 0.0, 1.0)


func material(sail: int) -> ShaderMaterial:
	return _mats[sail]


## Starts a frame; `close` false draws nothing.
func begin(close: bool, t: float) -> void:
	_on = close
	_t = t
	_tris = 0
	_im.clear_surfaces()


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
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, m)
	var w: int = cols + 1
	for r in rows:
		for k in cols:
			var i: int = r * w + k
			for c: int in [i, i + 1, i + w + 1, i, i + w + 1, i + w]:
				_im.surface_set_color(color)
				_im.surface_set_uv(Vector2(float(c % w) / cols, float(c / w) / rows))
				_im.surface_add_vertex(pts[c])
	_im.surface_end()
	_tris += rows * cols * 2


func end() -> void:
	visible = _on and _im.get_surface_count() > 0


## Triangles drawn this frame (tests).
func triangle_count() -> int:
	return _tris
