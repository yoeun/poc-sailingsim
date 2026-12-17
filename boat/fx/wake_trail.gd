class_name WakeTrail
extends MeshInstance3D
## The wake (spec section 23): a ribbon of up to SEGMENTS points laid at the transom every
## LAY_EVERY_S of sim time while STW >= MIN_STW_MPS, riding the waves (every point is put on
## Waves.height each frame), widening with the speed it was laid at and with age, fading out
## over LIFE_S. Top level, world space. Child of PlayerBoat; reads the boat's physics.

const SEGMENTS := 60
const LAY_EVERY_S: float = 1.0 / 3.0
const LIFE_S: float = 20.0
const MIN_STW_MPS: float = 0.3
const WIDTH_PER_MPS: float = 0.35
const SPREAD_MPS: float = 0.15
const FULL_ALPHA_STW_MPS: float = 3.0
const RIDE_M: float = 0.03
const ACROSS: int = 4  # grid cells across the ribbon, each corner on the sea
const NOISE_SIZE: int = 128
## Foam at night (#98, Yoeun): the foam is lit by the scene, but white foam under the
## moon still stood out far brighter than the dark sea, so its albedo is also tinted down to
## NIGHT_TINT as Celestial's light level falls from DAY_LEVEL to NIGHT_LEVEL (a faint moonlit
## grey a little lighter than the water). The spray and the prop wash use the same tint.
const NIGHT_TINT: float = 0.35
const NIGHT_LEVEL: float = 0.04
const DAY_LEVEL: float = 0.5

var physics: BoatPhysics
var boat: Node3D  # the interpolated boat visual; its transform gives the transom

var _pts: PackedVector2Array = PackedVector2Array()  # x, z
var _born: PackedFloat64Array = PackedFloat64Array()  # Clock.sim_time when laid
var _stw: PackedFloat32Array = PackedFloat32Array()  # STW when laid, m/s
var _last_lay: float = -INF
var _now: float = 0.0
var _imesh: ImmediateMesh


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_imesh = ImmediateMesh.new()
	mesh = _imesh
	material_override = foam_material()


## base_m: the boat type's wake_base_width_m (#110).
static func width_at_speed(stw_mps: float, base_m: float) -> float:
	return base_m + WIDTH_PER_MPS * maxf(stw_mps, 0.0)


func _base_width() -> float:
	return BoatTypes.of_physics(physics).wake_base_width_m


## Albedo factor for foam at the light level now: 1 by day, NIGHT_TINT in the dark.
static func night_tint() -> float:
	var level: float = Celestial.main.light_level if Celestial.main != null else 1.0
	return tint_at(level)


static func tint_at(light_level: float) -> float:
	return lerpf(NIGHT_TINT, 1.0, smoothstep(NIGHT_LEVEL, DAY_LEVEL, light_level))


## Shared foam material (wake and bow wave).
static func foam_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/wake.gdshader") as Shader
	var noise := FastNoiseLite.new()
	noise.frequency = 0.05
	var tex := NoiseTexture2D.new()
	tex.width = NOISE_SIZE
	tex.height = NOISE_SIZE
	tex.seamless = true
	tex.noise = noise
	m.set_shader_parameter("noise_tex", tex)
	return m


## Lays a point if one is due, drops expired points. now = Clock.sim_time.
func advance(now: float, transom: Vector2, stw: float) -> void:
	_now = now
	while not _born.is_empty() and (now - _born[0] >= LIFE_S or _pts.size() > SEGMENTS):
		_pts.remove_at(0)
		_born.remove_at(0)
		_stw.remove_at(0)
	if stw < MIN_STW_MPS or now - _last_lay < LAY_EVERY_S - 1e-6:
		return
	_last_lay = now
	_pts.append(transom)
	_born.append(now)
	_stw.append(stw)
	if _pts.size() > SEGMENTS:
		_pts.remove_at(0)
		_born.remove_at(0)
		_stw.remove_at(0)


func point_count() -> int:
	return _pts.size()


## Point i (0 = oldest): age in seconds.
func age_at(i: int) -> float:
	return _now - _born[i]


func alpha_at(i: int) -> float:
	var f: float = clampf(1.0 - age_at(i) / LIFE_S, 0.0, 1.0)
	return clampf(_stw[i] / FULL_ALPHA_STW_MPS, 0.0, 1.0) * f * f


func width_at(i: int) -> float:
	return width_at_speed(_stw[i], _base_width()) + SPREAD_MPS * age_at(i)


func clear() -> void:
	_pts.clear()
	_born.clear()
	_stw.clear()
	_last_lay = -INF


func _process(_delta: float) -> void:
	if physics == null or boat == null:
		return
	var tz: float = BoatTypes.of_physics(physics).transom_z()  # #110
	var t: Vector3 = boat.global_transform * Vector3(0.0, 0.0, tz)
	var transom := Vector2(t.x, t.z)
	if Clock.sim_time < _now:  # clock went back (snapshot restore)
		clear()
	advance(Clock.sim_time, transom, physics.shown_stw)
	update_tint()
	_rebuild(transom)


## Foam brightness for the light now (night_tint).
func update_tint() -> void:
	(material_override as ShaderMaterial).set_shader_parameter("tint", night_tint())


## Ribbon from the oldest point to the live transom (alpha of the newest point there).
func _rebuild(transom: Vector2) -> void:
	_imesh.clear_surfaces()
	var n: int = _pts.size()
	if n == 0:
		return
	var pts := _pts.duplicate()
	var alphas := PackedFloat32Array()
	var widths := PackedFloat32Array()
	for i in n:
		alphas.append(alpha_at(i))
		widths.append(width_at(i))
	var head_alpha: float = alphas[n - 1]
	if physics.shown_stw < MIN_STW_MPS:
		head_alpha = 0.0
	pts.append(transom)
	alphas.append(head_alpha)
	widths.append(width_at_speed(physics.shown_stw, _base_width()))
	if pts.size() < 2:
		return
	# A grid ACROSS cells wide: every vertex sits on the sea under it, so wave facets between
	# the centre-line points no longer rise through the foam and chop it into chunks.
	var rows: Array[PackedVector3Array] = []
	var along_v := PackedFloat32Array()
	var along: float = 0.0
	for i in pts.size():
		var a: Vector2 = pts[maxi(i - 1, 0)]
		var b: Vector2 = pts[mini(i + 1, pts.size() - 1)]
		var tan: Vector2 = b - a
		if tan.length_squared() < 1e-8:
			tan = Vector2(0.0, 1.0)
		var side: Vector2 = Vector2(-tan.y, tan.x).normalized() * (widths[i] * 0.5)
		if i > 0:
			along += pts[i].distance_to(pts[i - 1])
		along_v.append(along)
		var row := PackedVector3Array()
		for k in ACROSS + 1:
			var q: Vector2 = pts[i] + side * (1.0 - 2.0 * float(k) / float(ACROSS))
			row.append(Vector3(q.x, Waves.height(q) + RIDE_M, q.y))
		rows.append(row)
	_imesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, pts.size()):
		for k in ACROSS:
			var u0: float = float(k) / float(ACROSS)
			var u1: float = float(k + 1) / float(ACROSS)
			_vert(rows[i - 1][k], u0, along_v[i - 1], alphas[i - 1])
			_vert(rows[i - 1][k + 1], u1, along_v[i - 1], alphas[i - 1])
			_vert(rows[i][k + 1], u1, along_v[i], alphas[i])
			_vert(rows[i - 1][k], u0, along_v[i - 1], alphas[i - 1])
			_vert(rows[i][k + 1], u1, along_v[i], alphas[i])
			_vert(rows[i][k], u0, along_v[i], alphas[i])
	_imesh.surface_end()


func _vert(p: Vector3, u: float, v: float, alpha: float) -> void:
	_imesh.surface_set_color(Color(1.0, 1.0, 1.0, alpha))
	_imesh.surface_set_normal(Vector3.UP)
	_imesh.surface_set_uv(Vector2(u, v))
	_imesh.surface_add_vertex(p)
