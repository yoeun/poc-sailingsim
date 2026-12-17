class_name BowWave
extends MeshInstance3D
## Bow wave above 3 kn: two thin foam strips forming a V from the stem, each 3-8 m long and
## with a white crest 0.1-0.4 m high as STW goes from 3 to 7 kn, riding the waves. Top level,
## world space, rebuilt each frame. Child of PlayerBoat; reads the boat's physics.

const KN: float = 0.514444
const START_KN: float = 3.0
const FULL_KN: float = 7.0
const FADE_IN_KN: float = 0.5  # fades in over 3.0-3.5 kn instead of popping
## #135: above FULL_KN (the boosted speeds of a Cruise game) it keeps growing, to OVER_GROW
## more length and height at OVER_FULL_KN; up to FULL_KN it is as before.
const OVER_FULL_KN: float = 13.0
const OVER_GROW: float = 0.6
const LENGTH_M := Vector2(3.0, 8.0)
const HEIGHT_M := Vector2(0.1, 0.4)
const HALF_ANGLE_DEG: float = 35.0  # clears the hull's flare (half beam 1.5 m at 3 m aft)
const WIDTH_M := Vector2(0.9, 2.4)  # foam band width at the stem and at the end (#98:
## wide enough to read from the 15 m chase camera)
const SAMPLES: int = 12
const EDGE_WOBBLE: float = 0.3
const WOBBLE_HZ: float = 0.7

var physics: BoatPhysics
var boat: Node3D

var _imesh: ImmediateMesh


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_imesh = ImmediateMesh.new()
	mesh = _imesh
	material_override = WakeTrail.foam_material()


## 0 below 3 kn, 1 at 7 kn and above.
static func speed_factor(stw_mps: float) -> float:
	return clampf((stw_mps / KN - START_KN) / (FULL_KN - START_KN), 0.0, 1.0)


## 0 up to FULL_KN, 1 at OVER_FULL_KN and above (#135).
static func over_factor(stw_mps: float) -> float:
	return clampf((stw_mps / KN - FULL_KN) / (OVER_FULL_KN - FULL_KN), 0.0, 1.0)


static func length_at(stw_mps: float) -> float:
	var grow: float = 1.0 + OVER_GROW * over_factor(stw_mps)
	return lerpf(LENGTH_M.x, LENGTH_M.y, speed_factor(stw_mps)) * grow


static func height_at(stw_mps: float) -> float:
	var grow: float = 1.0 + OVER_GROW * over_factor(stw_mps)
	return lerpf(HEIGHT_M.x, HEIGHT_M.y, speed_factor(stw_mps)) * grow


static func strength(stw_mps: float) -> float:
	return clampf((stw_mps / KN - START_KN) / FADE_IN_KN, 0.0, 1.0)


func _process(_delta: float) -> void:
	_imesh.clear_surfaces()
	if physics == null or boat == null:
		return
	update_tint()
	var stw: float = physics.shown_stw  # #135: the speed the player sees
	var a0: float = strength(stw)
	visible = a0 > 0.0
	if not visible:
		return
	var xf: Transform3D = boat.global_transform
	var stem3: Vector3 = xf * Vector3(0.0, 0.0, BoatTypes.of_physics(physics).stem_z())
	var stem := Vector2(stem3.x, stem3.z)
	var fwd := Vector2(sin(physics.heading), -cos(physics.heading))
	var stbd := Vector2(-fwd.y, fwd.x)
	var length: float = length_at(stw)
	var crest: float = height_at(stw)
	var ang: float = deg_to_rad(HALF_ANGLE_DEG)
	_imesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0, 1.0]:
		var dir: Vector2 = -fwd * cos(ang) + stbd * (side * sin(ang))
		var out: Vector2 = (stbd * side * cos(ang) + fwd * sin(ang)).normalized()
		var prev: Array[Vector3] = []
		var prev_a: float = 0.0
		var prev_v: float = 0.0
		for j in SAMPLES + 1:
			var t: float = float(j) / float(SAMPLES)
			var c: Vector2 = stem + dir * (t * length)
			var w: float = lerpf(WIDTH_M.x, WIDTH_M.y, t) * _wobble(t * length, side)
			var y: float = Waves.height(c)
			var h: float = crest * pow(1.0 - t, 1.5) * minf(1.0, t * 6.0 + 0.3)
			var row: Array[Vector3] = [
				Vector3(c.x - out.x * w * 0.3, y + 0.02, c.y - out.y * w * 0.3),
				Vector3(c.x, y + 0.02 + h, c.y),
				Vector3(c.x + out.x * w * 0.7, y + 0.02, c.y + out.y * w * 0.7),
			]
			var a: float = a0 * pow(1.0 - t, 1.2)
			var v: float = t * length
			if j > 0:
				for k in 2:
					_quad(prev[k], prev[k + 1], row[k + 1], row[k], k, prev_a, a, prev_v, v)
			prev = row
			prev_a = a
			prev_v = v
	_imesh.surface_end()


## Ragged outer edge (#98: straight edges read as cards): the band's width breathes
## along its length and over time, 1 +- EDGE_WOBBLE.
func _wobble(along_m: float, side: float) -> float:
	var ph: float = Clock.sim_time * WOBBLE_HZ * TAU + side * 1.7
	return 1.0 + EDGE_WOBBLE * sin(along_m * 2.1 + ph) * (0.6 + 0.4 * sin(along_m * 4.7 - ph * 1.3))


## Foam brightness for the light now (WakeTrail.night_tint).
func update_tint() -> void:
	(material_override as ShaderMaterial).set_shader_parameter("tint", WakeTrail.night_tint())


## One quad between cross-section columns k and k + 1 of two rows (UV.x 0, 0.5, 1 across).
func _quad(
	p0: Vector3,
	p1: Vector3,
	q1: Vector3,
	q0: Vector3,
	k: int,
	a_p: float,
	a_q: float,
	v_p: float,
	v_q: float
) -> void:
	var u0: float = 0.5 * float(k)
	var u1: float = u0 + 0.5
	var verts: Array[Vector3] = [p0, p1, q1, p0, q1, q0]
	var uvs: Array[Vector2] = [
		Vector2(u0, v_p),
		Vector2(u1, v_p),
		Vector2(u1, v_q),
		Vector2(u0, v_p),
		Vector2(u1, v_q),
		Vector2(u0, v_q),
	]
	var al: Array[float] = [a_p, a_p, a_q, a_p, a_q, a_q]
	for i in 6:
		_imesh.surface_set_color(Color(1.0, 1.0, 1.0, al[i]))
		_imesh.surface_set_uv(uvs[i])
		_imesh.surface_add_vertex(verts[i])
