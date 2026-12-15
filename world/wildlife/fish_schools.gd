class_name FishSchools
extends Node3D
## Static reef fish schools (#61): placed at region load along the coral reef edges
## (Habitat.fish_school_sites), 20–40 small fish each, silver-blue or yellow. The fish mill in a
## 6–12 m ball over the reef entirely in shaders/swim.gdshader (each instance orbits the school
## centre on its own tilted circle), so the CPU only rewrites a school when it scatters: a boat
## within 10 m of its fish spreads the ball out and pushes it away, and it gathers again after.
## Only schools within 400 m of the camera are drawn. One MultiMesh per colour variant. Visual
## only: not saved, rebuilt after a load.
## Issue #17: one temporary ball at a time can be added (add_ball: the bait ball's fish), moved
## (move_ball, it drifts and sinks away at the end) and removed; it never scatters.

const DRAW_M: float = 400.0
const CULL_EVERY_S: float = 0.5
const BALL_RADIUS_M := Vector2(3.0, 6.0)
const FISH_SPEED_MPS := Vector2(0.4, 0.9)
const BEAT_HZ := Vector2(5.0, 8.0)
const TILT: float = 0.35  # rad, max tilt of a fish's orbit plane
const TOP_Y_M: float = -0.35  # the shallowest a fish swims (centre)
const FLOOR_CLEARANCE_M: float = 0.4
const LAYER_F: float = 0.25  # vertical spread of the orbits as a fraction of the ball radius
const SCATTER_SPREAD: float = 1.8  # orbit radius x this when fully scattered
const SCATTER_SHIFT_M: float = 8.0
const SCATTER_IN_S: float = 0.6
const SCATTER_OUT_S: float = 6.0
const FLOATS: int = 16  # MultiMesh buffer: 3x4 transform + custom data
const VARIANTS: int = 2
const SILVER_SHARE: float = 0.35  # the rest are yellow (they show best over the reef)
const SEED_OFFSET: int = 2900
## Fish per school by graphics preset: the low end of SpeciesData.group_size on the Deck and low.
const LOW_PRESETS: Array[StringName] = [&"low", &"deck"]


class School:
	extends RefCounted
	var centre := Vector3.ZERO
	var radius: float = 4.0
	var variant: int = 0
	var count: int = 30
	var base := PackedFloat32Array()  # unscattered instance data
	var block := PackedFloat32Array()  # what is drawn
	var scatter: float = 0.0
	var away := Vector2.RIGHT
	var drawn: bool = false
	var temporary: bool = false


var species: SpeciesData
var anim_time: float = 0.0
var update_usec: int = 0  # wall-clock time of the last update (F3 overlay, quality timing)

var _schools: Array[School] = []
var _mmi: Array[MultiMeshInstance3D] = []
var _mats: Array[ShaderMaterial] = []
var _cull_t: float = 0.0
var _dirty: bool = true


## Builds the schools at these sites (x, z) from the fish species (seeded from the wildlife seed).
func setup(sp: SpeciesData, sites: PackedVector2Array) -> void:
	species = sp
	_schools.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = Game.rng_seed(Game.RNG_WILDLIFE) + SEED_OFFSET
	var preset := StringName(str(Settings.get_value("graphics", "preset", "medium")))
	var hi: int = sp.group_size.y
	if preset in LOW_PRESETS:
		hi = (sp.group_size.x + sp.group_size.y) / 2
	for site: Vector2 in sites:
		var s := School.new()
		s.variant = 0 if rng.randf() < SILVER_SHARE else 1
		s.count = rng.randi_range(sp.group_size.x, hi)
		s.radius = rng.randf_range(BALL_RADIUS_M.x, BALL_RADIUS_M.y)
		var depth: float = Seabed.depth(site) - Seabed.tide_m()  # at mean sea level (#69)
		var bottom_y: float = -depth + FLOOR_CLEARANCE_M
		var y: float = maxf(bottom_y, minf(-depth * 0.4, TOP_Y_M))
		s.centre = Vector3(site.x, y, site.y)
		var room: float = maxf(0.0, minf(TOP_Y_M - y, y - bottom_y))
		var layer: float = minf(s.radius * LAYER_F, room)
		s.base = _school_data(s, layer, rng)
		s.block = s.base.duplicate()
		_schools.append(s)
	_alloc()


func _ready() -> void:
	var shader := load(MarineLife.SHADER_PATH) as Shader
	for v: int in VARIANTS:
		var kind: MarineMesh.Kind = (
			MarineMesh.Kind.FISH_SILVER if v == 0 else MarineMesh.Kind.FISH_YELLOW
		)
		var scale: float = species.display_scale if species != null else 1.0
		var mat := ShaderMaterial.new()
		mat.shader = shader
		var u: Dictionary = MarineMesh.swim_uniforms(kind, scale)
		for k: String in u:
			mat.set_shader_parameter(k, u[k])
		mat.set_shader_parameter(&"multimesh", true)
		var mesh: ArrayMesh = MarineMesh.build(kind, scale)
		mesh.surface_set_material(0, mat)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.custom_aabb = AABB(Vector3(-1e5, -50.0, -1e5), Vector3(2e5, 100.0, 2e5))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "FishSilver" if v == 0 else "FishYellow"
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		_mmi.append(mmi)
		_mats.append(mat)
	_alloc()


## Advances the fish (dt real seconds), scatters schools near the boat (ml: the hull distance and
## the way away from it; null = no boat), culls against the camera position and updates the
## MultiMeshes.
func update(dt: float, cam: Vector3, ml: MarineLife) -> void:
	var t0: int = Time.get_ticks_usec()  # timing for the F3 overlay only
	anim_time = fmod(anim_time + dt, 3600.0)
	position.y = Waves.tide_m  # #69: the schools rise and fall with the tide
	for m: ShaderMaterial in _mats:
		m.set_shader_parameter(&"anim_time", anim_time)
	_cull_t -= dt
	if _cull_t <= 0.0:
		_cull_t = CULL_EVERY_S
		_cull(cam)
	for s: School in _schools:
		if s.drawn and not s.temporary:
			_scatter(s, dt, ml)
	if _dirty:
		_draw()
	update_usec = Time.get_ticks_usec() - t0


## Issue #17: a temporary ball of `n` silver fish milling round `centre` (world; y relative to
## the tide) on `radius` m. Returns it for move_ball and remove_ball.
func add_ball(centre: Vector3, n: int, radius: float, seed_value: int) -> School:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var s := School.new()
	s.temporary = true
	s.variant = 0
	s.count = n
	s.radius = radius
	s.centre = centre
	s.base = _school_data(s, radius * LAYER_F, rng)
	s.block = s.base.duplicate()
	s.drawn = true
	_schools.append(s)
	_alloc()
	return s


## Moves a temporary ball's centre (its fish keep milling round it).
func move_ball(s: School, centre: Vector3) -> void:
	var d: Vector3 = centre - s.centre
	if d.length_squared() < 1e-8:
		return
	s.centre = centre
	for i: int in s.count:
		var o: int = i * FLOATS
		for k: int in [3, 7, 11]:
			var dk: float = d.x if k == 3 else (d.y if k == 7 else d.z)
			s.base[o + k] += dk
			s.block[o + k] += dk
	_dirty = true


func remove_ball(s: School) -> void:
	if _schools.has(s):
		_schools.erase(s)
		_alloc()


func count() -> int:
	return _schools.size()


func drawn_count() -> int:
	var n: int = 0
	for s: School in _schools:
		if s.drawn:
			n += 1
	return n


## School centres (tests).
func centres() -> PackedVector3Array:
	var out := PackedVector3Array()
	for s: School in _schools:
		out.append(s.centre)
	return out


## Colour variant per school: 0 silver-blue, 1 yellow (tests, scenarios).
func variants() -> PackedInt32Array:
	var out := PackedInt32Array()
	for s: School in _schools:
		out.append(s.variant)
	return out


func fish_counts() -> PackedInt32Array:
	var out := PackedInt32Array()
	for s: School in _schools:
		out.append(s.count)
	return out


## Scatter 0..1 per school (tests).
func scatters() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for s: School in _schools:
		out.append(s.scatter)
	return out


func _school_data(s: School, layer: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(s.count * FLOATS)
	for i: int in s.count:
		var r: float = s.radius * sqrt(rng.randf_range(0.08, 1.0))
		# Orbits tilt and stack only as far as the water above the reef allows.
		var dy: float = rng.randf_range(-layer, layer)
		var tilt: float = minf(TILT, asin(clampf((layer - absf(dy)) / r, 0.0, 1.0)))
		var b := Basis.from_euler(
			Vector3(rng.randf_range(-tilt, tilt), rng.randf() * TAU, rng.randf_range(-tilt, tilt))
		)
		var o: Vector3 = s.centre + Vector3(0.0, dy, 0.0)
		var rate: float = rng.randf_range(FISH_SPEED_MPS.x, FISH_SPEED_MPS.y) / r
		if rng.randf() < 0.15:
			rate = -rate  # a few against the stream
		var k: int = i * FLOATS
		buf[k] = b.x.x
		buf[k + 1] = b.y.x
		buf[k + 2] = b.z.x
		buf[k + 3] = o.x
		buf[k + 4] = b.x.y
		buf[k + 5] = b.y.y
		buf[k + 6] = b.z.y
		buf[k + 7] = o.y
		buf[k + 8] = b.x.z
		buf[k + 9] = b.y.z
		buf[k + 10] = b.z.z
		buf[k + 11] = o.z
		buf[k + 12] = rng.randf() * TAU
		buf[k + 13] = r
		buf[k + 14] = rate
		buf[k + 15] = rng.randf_range(BEAT_HZ.x, BEAT_HZ.y) * TAU
	return buf


func _cull(cam: Vector3) -> void:
	for s: School in _schools:
		var d: bool = cam.distance_squared_to(s.centre) <= DRAW_M * DRAW_M
		if d != s.drawn:
			s.drawn = d
			_dirty = true


## Scatter: rises quickly while the boat is within 10 m of the school's fish, relaxes slowly.
func _scatter(s: School, dt: float, ml: MarineLife) -> void:
	var near: bool = false
	if ml != null and ml.boat != null:
		var c := Vector2(s.centre.x, s.centre.z)
		var reach: float = s.radius * (1.0 + s.scatter * (SCATTER_SPREAD - 1.0))
		near = ml.hull_distance(c) < reach + species.min_boat_distance_m
		if near and s.scatter <= 0.0:
			s.away = ml.away_from_boat(c)
	var target: float = 1.0 if near else 0.0
	var tau: float = SCATTER_IN_S if target > s.scatter else SCATTER_OUT_S
	var ns: float = move_toward(s.scatter, target, dt / tau)
	if absf(ns - s.scatter) < 1e-5:
		return
	s.scatter = ns
	var k: float = smoothstep(0.0, 1.0, ns)
	var shift := Vector3(s.away.x, 0.0, s.away.y) * SCATTER_SHIFT_M * k
	var spread: float = 1.0 + (SCATTER_SPREAD - 1.0) * k
	for i: int in s.count:
		var o: int = i * FLOATS
		s.block[o + 3] = s.base[o + 3] + shift.x
		s.block[o + 11] = s.base[o + 11] + shift.z
		s.block[o + 13] = s.base[o + 13] * spread
	_dirty = true


func _alloc() -> void:
	if _mmi.is_empty():
		return
	var counts: Array[int] = [0, 0]
	for s: School in _schools:
		counts[s.variant] += s.count
	for v: int in VARIANTS:
		_mmi[v].multimesh.instance_count = counts[v]
		_mmi[v].multimesh.visible_instance_count = 0
	_dirty = true


func _draw() -> void:
	_dirty = false
	if _mmi.is_empty():
		return
	for v: int in VARIANTS:
		var mm: MultiMesh = _mmi[v].multimesh
		var buf := PackedFloat32Array()
		var n: int = 0
		for s: School in _schools:
			if s.variant == v and s.drawn:
				buf.append_array(s.block)
				n += s.count
		if n > 0:
			buf.resize(mm.instance_count * FLOATS)
			mm.buffer = buf
		mm.visible_instance_count = n
		_mmi[v].visible = n > 0
