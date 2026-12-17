class_name HullFoam
extends MeshInstance3D
## Issue #135: foam flecks and short streaks along both waterlines, sliding aft past the hull at
## the speed the boat covers (BoatPhysics.shown_stw), so the water right next to the hull
## visibly rushes by. None below START_KN, full at FULL_KN; streaks stretch with speed. Hidden
## in first person below FP_MIN_KN; night-tinted like the wake. Top level, world space, rebuilt
## each frame. Child of PlayerBoat; reads the boat's physics.

const KN: float = 0.514444
const START_KN: float = 2.0
const FULL_KN: float = 10.0
const FP_MIN_KN: float = 3.0
const PER_SIDE: int = 18
const OUT_M := Vector2(0.25, 1.3)  # off the hull's side, nearest and farthest fleck
const STREAK_M := Vector2(0.6, 3.0)  # fleck length at START_KN and FULL_KN
const WIDTH_M: float = 0.6
const RIDE_M: float = 0.03
const OPACITY: float = 0.95
const LACE_PER_M: float = 4.0  # noise repeats along a streak (breaks it into flecks)
const AFT_RUN_M: float = 3.0  # flecks run on past the transom this far, fading

var physics: BoatPhysics
var boat: Node3D

var _imesh: ImmediateMesh
var _offsets: PackedFloat32Array = PackedFloat32Array()  # per fleck: share of the run, 0..1
var _outs: PackedFloat32Array = PackedFloat32Array()  # per fleck: off the hull, 0..1
var _run: float = 0.0  # metres the water has slid aft (wraps)
var _last_t: float = NAN  # Clock.sim_time at the last frame: the flecks move with the sim
var _open: bool = false  # a surface is begun (only once a streak draws: none may this frame)


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_imesh = ImmediateMesh.new()
	mesh = _imesh
	var m: ShaderMaterial = WakeTrail.foam_material()
	m.set_shader_parameter("opacity", OPACITY)  # small streaks: denser than the wake's lace
	material_override = m
	var rng := RandomNumberGenerator.new()
	rng.seed = 135
	for i: int in PER_SIDE * 2:
		_offsets.append((float(i % PER_SIDE) + rng.randf_range(-0.35, 0.35)) / float(PER_SIDE))
		_outs.append(rng.randf())


## How much foam (0..1) at a shown speed through the water: 0 below 2 kn, 1 at 10 kn, eased in
## (a quarter at 6 kn: little at real speeds, plenty at a Cruise game's boosted ones).
static func amount(stw_mps: float) -> float:
	var t: float = clampf((stw_mps / KN - START_KN) / (FULL_KN - START_KN), 0.0, 1.0)
	return t * t


func _process(_delta: float) -> void:
	_imesh.clear_surfaces()
	if physics == null or boat == null:
		return
	var stw: float = physics.shown_stw
	var a0: float = amount(stw)
	var fp: bool = InputRouter.is_context_active(InputRouter.Context.FIRST_PERSON)
	visible = a0 > 0.0 and not (fp and stw < FP_MIN_KN * KN)
	if not visible:
		return
	(material_override as ShaderMaterial).set_shader_parameter("tint", WakeTrail.night_tint())
	var bt: BoatType = BoatTypes.of_physics(physics)
	var z0: float = bt.stem_z() + 1.0  # past the bow wave's V
	var length: float = bt.transom_z() + AFT_RUN_M - z0
	var dt: float = 0.0 if is_nan(_last_t) else clampf(Clock.sim_time - _last_t, 0.0, 1.0)
	_last_t = Clock.sim_time
	_run = fmod(_run + stw * dt, length)
	var streak: float = lerpf(STREAK_M.x, STREAK_M.y, a0)
	var xf: Transform3D = boat.global_transform
	_open = false
	for i: int in _offsets.size():
		var side: float = -1.0 if i < PER_SIDE else 1.0
		var z: float = z0 + fmod(_offsets[i] * length + _run, length)
		var fade: float = minf(1.0, (z - z0) / 1.5)
		if z > bt.transom_z():
			fade *= 1.0 - (z - bt.transom_z()) / AFT_RUN_M
		var x: float = (
			side * (bt.half_beam(minf(z, bt.transom_z())) + lerpf(OUT_M.x, OUT_M.y, _outs[i]))
		)
		_streak(xf, Vector3(x, 0.0, z), streak, a0 * fade * lerpf(1.0, 0.5, _outs[i]))
	if _open:
		_imesh.surface_end()


## One streak centred at local p, `length_m` long fore and aft, riding the water: thin at the
## bow end, densest a third of the way along, fading out aft (soft ends, no hard-edged cards).
func _streak(xf: Transform3D, p: Vector3, length_m: float, alpha: float) -> void:
	if alpha <= 0.01:
		return
	if not _open:
		_imesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		_open = true
	var rows: Array[float] = [-0.5, -0.17, 0.5]  # along the streak, share of its length
	var row_a: Array[float] = [0.0, alpha, 0.0]
	var grid: Array[Vector3] = []
	for r: float in rows:
		for side: float in [-0.5, 0.5]:
			var g: Vector3 = xf * Vector3(p.x + WIDTH_M * side, 0.0, p.z + length_m * r)
			grid.append(Vector3(g.x, Waves.height(Vector2(g.x, g.z)) + RIDE_M, g.z))
	for j: int in rows.size() - 1:
		var v0: float = (rows[j] + 0.5) * length_m * LACE_PER_M
		var v1: float = (rows[j + 1] + 0.5) * length_m * LACE_PER_M
		var quad: Array = [
			[grid[j * 2], Vector2(0.0, v0), row_a[j]],
			[grid[j * 2 + 1], Vector2(1.0, v0), row_a[j]],
			[grid[j * 2 + 3], Vector2(1.0, v1), row_a[j + 1]],
			[grid[j * 2 + 2], Vector2(0.0, v1), row_a[j + 1]],
		]
		for k: int in [0, 1, 2, 0, 2, 3]:
			_imesh.surface_set_color(Color(1.0, 1.0, 1.0, float(quad[k][2])))
			_imesh.surface_set_uv(quad[k][1])
			_imesh.surface_add_vertex(quad[k][0])
