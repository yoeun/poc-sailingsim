class_name Birds
extends Node3D
## Seabirds (#60, look ported from the proof of concept): 5 birds circle each island on a
## seeded ellipse (gulls over harbours and the marina, boobies over cays and atolls, a mix over
## high islands) and 3 gulls follow the boat's stern while it is within 2 km of land. They roost
## at night and from Stormy up (fly low to their island's centre and fade over 20 s) and come
## back the same way. One MultiMeshInstance3D per species; wings flap in
## shaders/bird_flap.gdshader. Visual only: never touches the simulation and is not saved.
##
## Wiring: `setup(islands)` with the region's Island nodes (#79 builds them), `boat` = the
## player boat. Until #45 and #46 exist, `sun_elevation_source` defaults to a simple day
## curve from Clock and `stormy_source` to never stormy; they replace those callables.
##
## Issue #17: the leg planner's flocks (add_flock: `feed` with plunge dives, `pass` across the
## bow; end_flock) and birds perched on route buoys (add_perch), moved by BirdFlocks and drawn
## here with the rest (wings folded: custom data w = 1 in bird_flap.gdshader).

enum Mode { CIRCLE, FOLLOW, JOIN, PEEL, FLOCK, PERCH, PERCH_FLY }

const PER_ISLAND: int = 5
const PER_MARINA: int = 10
const FOLLOWERS: int = 3
const GRAVITY: float = 9.81
const MIN_ALT_M: float = 8.0  # above the sea and above island terrain
const ALT_M := Vector2(15.0, 40.0)
const ELLIPSE_F := Vector2(0.8, 1.6)  # semi-axes as a multiple of the island radius
const BOB_M: float = 3.0
const BOB_PERIOD_S := Vector2(6.0, 10.0)
const MAX_BANK_DEG: float = 35.0
const FOLLOW_LAND_M: float = 2000.0
const FOLLOW_UP_M := Vector2(8.0, 15.0)
const FOLLOW_BACK_M := Vector2(5.0, 20.0)
const FOLLOW_SIDE_M: float = 4.0
## Issue #99: each follower keeps its own lane (port, centre, starboard of the wake) so the three
## do not stack on the mast in the chase view, and the far-back ones fly lower (m of height lost
## per m further back than FOLLOW_BACK_M.x) so they stay under the top of the chase view.
const FOLLOW_LANE_M: float = 6.0
const FOLLOW_UP_PER_BACK: float = 0.2
const FOLLOW_NOISE_PERIOD_S: float = 3.0
const TRANSIT_MPS: float = 12.0
const ARRIVE_M: float = 3.0
const SNAP_DECAY_S: float = 1.0  # a mode switch hands over smoothly over about this long
const EXIT_S: float = 20.0  # night and storm exit, and the return
const NIGHT_ELEVATION_DEG: float = -4.0
const CULL_M: float = 1500.0
const PERCH_PITCH: float = 0.8  # rad, a perched bird sits this upright (#17)
const PERCH_LIFT_F: float = 0.28  # ... its body centre this share of its length above the perch
const SITTING: float = 2.0  # custom data w: the sitting pose (bird_flap.gdshader)
const GLIDE_FRACTION: float = 0.4
const GLIDE_CYCLE_S := Vector2(8.0, 14.0)
const FLAP_HZ := Vector2(2.2, 2.8)
const FLOOR_SAMPLES: int = 48  # terrain floor table along each circling ellipse
const FLOOR_SUBSAMPLES: int = 6  # terrain samples per table gap
const FLOOR_MARGIN_M: float = 0.5
const FOLLOWER_SEED_OFFSET: int = 100000
const JUMP_MPS: float = 30.0  # faster boat motion is a teleport or a load, not sailing
const SPECIES_PATHS: Array[String] = [
	"res://world/wildlife/species/gull.tres", "res://world/wildlife/species/booby.tres"
]
const FLOATS_PER_BIRD: int = 16  # MultiMesh buffer: 3x4 transform + custom data
const SHADER_PATH := "res://shaders/bird_flap.gdshader"


class Bird:
	extends RefCounted
	var kind: int = BirdMesh.Kind.GULL
	var home: int = -1  # island index; -1 = none
	var follower: bool = false
	var mode: int = Mode.CIRCLE
	# Circling (analytic in time, so a culled bird costs nothing and is never out of place).
	var centre := Vector2.ZERO
	var axes := Vector2.ONE  # ellipse semi-axes (m)
	var rot: float = 0.0  # ellipse rotation (rad)
	var dir: float = 1.0  # +1 clockwise seen from above (right turns), -1 counter-clockwise
	var omega: float = 0.1  # rad/s of the ellipse parameter
	var ang0: float = 0.0
	var alt: float = 20.0
	var bob_w: float = 1.0
	var bob_ph: float = 0.0
	var floor_table := PackedFloat32Array()
	# State
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var snap := Vector3.ZERO  # decaying offset after a mode switch
	var bank: float = 0.0
	var flap_ph: float = 0.0
	var flap_hz: float = 2.5
	var flapping: float = 1.0
	var glide_cycle: float = 10.0
	var glide_off: float = 0.0
	var seed: int = 0
	var lane: float = 0.0  # followers: -1 port, 0 centre, +1 starboard
	var drawn: bool = false
	# #17 (BirdFlocks): a flock's or a perch's bird.
	var flock: int = -1
	var perch_id: int = -1
	var perch := Vector3.ZERO  # the perch point (world, y above the still sea)
	var plunge_t: float = -1.0  # s into a plunge (perched: s since take-off); -1 none
	var plunge_from := Vector3.ZERO
	var fade: float = 1.0  # its own fade (fading in, under water, leaving)
	var folded: float = 0.0  # 1 = wings folded (perched, plunging)


## () -> float, sun elevation in radians. #46 sets it to the real sun.
var sun_elevation_source: Callable = default_sun_elevation
## () -> bool, true from Stormy up. #45 sets it from Weather.kind.
var stormy_source: Callable = func() -> bool: return false
var boat: Node3D
## Issue #17: (p: Vector3, count: int) -> void, a plunging bird's splash (MarineFx).
var splash_fn: Callable = Callable()
var flocks: BirdFlocks
## Issue #17: the leg planner steps the flocks and perches on the simulation's frames
## (step_flocks), so they are the same in a headless run and a rendered one; step() then only
## draws them.
var flocks_external: bool = false

var _islands: Array[Island] = []
var _birds: Array[Bird] = []
var _species: Array[SpeciesData] = []
var _mmi: Array[MultiMeshInstance3D] = []
var _buffers: Array[PackedFloat32Array] = []
var _t: float = 0.0
var _presence: float = 1.0  # 1 = all out, 0 = all roosting (hidden)
var _forced_hidden: bool = false
var _boat_prev := Vector3.INF
var _boat_vel := Vector3.ZERO
var _noise := FastNoiseLite.new()
var _camera_override: Variant = null  # tests: Vector3 camera position, or null = viewport
var _realloc: bool = false  # #17: flock birds came or went since the last _alloc


func _init() -> void:
	for path: String in SPECIES_PATHS:
		_species.append(load(path) as SpeciesData)
	flocks = BirdFlocks.new(self)


func _ready() -> void:
	var shader := load(SHADER_PATH) as Shader
	for kind: int in [BirdMesh.Kind.GULL, BirdMesh.Kind.BOOBY]:
		var mat := ShaderMaterial.new()
		mat.shader = shader
		var scale: float = display_scale(kind)
		var u: Dictionary = BirdMesh.wing_uniforms(kind, scale)
		for k: String in u:
			mat.set_shader_parameter(k, u[k])
		var mesh: ArrayMesh = BirdMesh.build(kind, scale)
		mesh.surface_set_material(0, mat)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.custom_aabb = AABB(Vector3(-1e5, -100.0, -1e5), Vector3(2e5, 1e3, 2e5))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Gulls" if kind == BirdMesh.Kind.GULL else "Boobies"
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		_mmi.append(mmi)
	if not _birds.is_empty():
		_alloc()


func _process(delta: float) -> void:
	if Clock.paused:
		return
	step(delta)


# ---------------------------------------------------------------- public API


## Places the birds for these islands (seeded from the wildlife seed + island index).
func setup(islands: Array[Island]) -> void:
	_islands = islands
	_birds.clear()
	flocks.flocks.clear()
	flocks.perches.clear()
	_t = 0.0
	_noise.seed = Game.rng_seed(Game.RNG_WILDLIFE)
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0 / FOLLOW_NOISE_PERIOD_S
	for i: int in islands.size():
		_place_island(i)
	if not islands.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = Game.rng_seed(Game.RNG_WILDLIFE) + FOLLOWER_SEED_OFFSET
		for k: int in FOLLOWERS:
			var b := Bird.new()
			b.kind = BirdMesh.Kind.GULL
			b.follower = true
			b.lane = float(k) - float(FOLLOWERS - 1) * 0.5
			_init_common(b, rng)
			_birds.append(b)
		_start_followers()
	_presence = 1.0 if _out_allowed() else 0.0
	if is_inside_tree() and not _mmi.is_empty():
		_alloc()


## Advances the birds by dt real seconds and updates the MultiMeshes.
func step(dt: float) -> void:
	_t += dt
	_track_boat(dt)
	if not flocks_external:
		flocks.tick(dt)
	var want: float = 1.0 if _out_allowed() else 0.0
	if _forced_hidden:
		_presence = 0.0
	else:
		_presence = move_toward(_presence, want, dt / EXIT_S)
	if _presence <= 0.0:
		for b: Bird in _birds:
			b.drawn = false
		_draw()
		return
	var near_land: bool = _boat_near_land()
	var cam: Vector3 = _camera_pos()
	var gone: Array[Bird] = []
	for b: Bird in _birds:
		if b.flock >= 0 or b.perch_id >= 0:
			if flocks_external:
				b.drawn = b.fade > 0.0 and cam.distance_squared_to(b.pos) <= CULL_M * CULL_M
			elif not _update_extra(b, dt, cam):
				gone.append(b)
			continue
		if b.follower:
			_update_follower_mode(b, near_land)
		_update_bird(b, dt, cam)
	for b: Bird in gone:
		remove_bird(b)
	_draw()


func active_count() -> int:
	if _presence <= 0.0:
		return 0
	return _birds.size()


## Birds that live at island `index` (followers not included) while they are out.
func island_count(index: int) -> int:
	if _presence <= 0.0:
		return 0
	var n: int = 0
	for b: Bird in _birds:
		if not b.follower and b.home == index:
			n += 1
	return n


func followers() -> int:
	if _presence <= 0.0:
		return 0
	var n: int = 0
	for b: Bird in _birds:
		if b.follower and b.mode == Mode.FOLLOW:
			n += 1
	return n


## Distance (m) to the nearest visible bird; INF when none is out.
func nearest_to(p: Vector3) -> float:
	if _presence <= 0.0:
		return INF
	var best: float = INF
	for b: Bird in _birds:
		if b.drawn:
			best = minf(best, p.distance_to(b.pos))
	return best


func set_forced_hidden(h: bool) -> void:
	_forced_hidden = h
	if not h:
		_presence = 1.0 if _out_allowed() else 0.0
	else:
		_presence = 0.0


# ---------------------------------------------------------------- #17: flocks, perches


## A flock of `count` birds of `kind` at `at` (x, z): mode &"feed" (circling and plunging over
## the point) or &"pass" (crossing the boat's bow, then off to the nearest island), for life_s
## seconds; `cfg` tunes it (EncounterKinds passes the EncounterConfig values). Returns its id.
func add_flock(
	at: Vector2, kind: int, count: int, mode: StringName, life_s: float, cfg: Dictionary = {}
) -> int:
	return flocks.add(at, kind, count, mode, life_s, cfg)


func move_flock(id: int, at: Vector2) -> void:
	flocks.move(id, at)


## Advances the flocks and perches by dt (flocks_external: the leg planner's frame).
func step_flocks(dt: float) -> void:
	flocks.tick(dt)
	if _presence <= 0.0:
		return
	var cam: Vector3 = _camera_pos()
	var gone: Array[Bird] = []
	for b: Bird in _birds:
		if (b.flock >= 0 or b.perch_id >= 0) and not _update_extra(b, dt, cam):
			gone.append(b)
	for b: Bird in gone:
		remove_bird(b)


## The flock's birds leave toward the nearest island and are removed.
func end_flock(id: int) -> void:
	flocks.end(id)


## True until the flock's last bird is removed.
func flock_alive(id: int) -> bool:
	return flocks.alive(id)


## Birds sitting on a mark, one per point (world, y above the still sea). Returns its id.
func add_perch(points: PackedVector3Array, kind: int) -> int:
	return flocks.add_perch(points, kind)


## The birds of a flock or a perch (tests, the planner).
func group_birds(id: int) -> Array:
	if flocks.flocks.has(id):
		return flocks.flocks[id]["birds"]
	return flocks.perches.get(id, [])


## BirdFlocks: the common seeded fields of a new bird.
func init_bird(b: Bird, rng: RandomNumberGenerator) -> void:
	_init_common(b, rng)


## Adds a flock's or perch's bird (realloc_buffers() once after a batch).
func add_bird(b: Bird) -> void:
	_birds.append(b)
	_realloc = true


func remove_bird(b: Bird) -> void:
	_birds.erase(b)
	_realloc = true


## Resizes the MultiMesh buffers after birds were added or removed.
func realloc_buffers() -> void:
	if _realloc and not _mmi.is_empty():
		_alloc()
	_realloc = false


func nearest_island_index(p: Vector2) -> int:
	return _nearest_island(p)


func island_centre(i: int) -> Vector2:
	return _islands[i].data.position


func boat_xz() -> Vector2:
	return Vector2(boat.global_position.x, boat.global_position.z) if boat != null else Vector2.ZERO


func boat_forward() -> Vector2:
	if boat == null:
		return Vector2(0.0, -1.0)
	var f: Vector3 = -boat.global_basis.z
	var v := Vector2(f.x, f.z)
	return v.normalized() if v.length_squared() > 1e-6 else Vector2(0.0, -1.0)


func splash(p: Vector3, count: int) -> void:
	if splash_fn.is_valid():
		splash_fn.call(p, count)


## Display scale of a species' mesh (SpeciesData.display_scale; #99).
func display_scale(kind: int) -> float:
	if kind < _species.size() and _species[kind] != null:
		return _species[kind].display_scale
	return 1.0


## Bank angle (rad) for a level turn of radius r (m) at speed v (m/s), clamped to 35°.
static func bank_angle(v: float, r: float) -> float:
	var max_bank: float = deg_to_rad(MAX_BANK_DEG)
	if r <= 0.0:
		return max_bank
	return minf(atan(v * v / (r * GRAVITY)), max_bank)


## Simple stand-in for the sun until #46: noon 70° high, sunrise 06:00, sunset 18:00.
static func default_sun_elevation() -> float:
	var h: float = Clock.time_of_day()
	return deg_to_rad(70.0) * sin((h - 6.0) / 12.0 * PI)


## Positions of the birds this frame (tests and the debug overlay).
func positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	for b: Bird in _birds:
		out.append(b.pos)
	return out


## [gulls, boobies] living at island `index` (followers not included).
func kinds_at(index: int) -> Array:
	var out: Array = [0, 0]
	for b: Bird in _birds:
		if not b.follower and b.home == index:
			out[b.kind] += 1
	return out


## Positions of the followers that are at the stern (FOLLOW).
func follower_positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	for b: Bird in _birds:
		if b.follower and b.mode == Mode.FOLLOW:
			out.append(b.pos)
	return out


## Birds drawn this frame (inside the 1.5 km camera range and out).
func drawn_count() -> int:
	return drawn_positions().size()


func drawn_positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	for b: Bird in _birds:
		if b.drawn:
			out.append(b.pos)
	return out


## Bank angles (rad, positive = right wing down) of the birds this frame.
func banks() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for b: Bird in _birds:
		out.append(b.bank)
	return out


## Lowest altitude allowed at world (x, z): MIN_ALT_M above the sea and above any island.
func floor_at(p: Vector2) -> float:
	var f: float = MIN_ALT_M
	for isl: Island in _islands:
		var r: float = isl.data.radius_m * 2.0
		if p.distance_squared_to(isl.data.position) < r * r:
			f = maxf(f, isl.height_at(p) + MIN_ALT_M)
	return f


## Tests: cull against this camera position instead of the viewport's camera.
func set_camera_position(p: Variant) -> void:
	_camera_override = p


func presence() -> float:
	return _presence


# ---------------------------------------------------------------- placement


func _place_island(i: int) -> void:
	var d: IslandData = _islands[i].data
	var rng := RandomNumberGenerator.new()
	rng.seed = Game.rng_seed(Game.RNG_WILDLIFE) + i
	var count: int = PER_MARINA if d.type == IslandData.Type.MARINA else PER_ISLAND
	for k: int in count:
		var b := Bird.new()
		b.kind = _kind_for(d.type, rng)
		b.home = i
		_init_common(b, rng)
		_init_circle(b, d.position, d.radius_m, rng)
		_circle_state(b, 0.0)
		_birds.append(b)


func _kind_for(type: IslandData.Type, rng: RandomNumberGenerator) -> int:
	var k: int = BirdMesh.Kind.GULL
	match type:
		IslandData.Type.CAY, IslandData.Type.ATOLL:
			k = BirdMesh.Kind.BOOBY
		IslandData.Type.HIGH:
			k = BirdMesh.Kind.GULL if rng.randf() < 0.5 else BirdMesh.Kind.BOOBY
	# #73: a region without boobies (RegionData.species_ids) has gulls there instead.
	if k == BirdMesh.Kind.BOOBY and not MarineLife.region_allows(_species[k].id):
		k = BirdMesh.Kind.GULL
	return k


func _init_common(b: Bird, rng: RandomNumberGenerator) -> void:
	b.seed = rng.randi()
	b.flap_hz = rng.randf_range(FLAP_HZ.x, FLAP_HZ.y)
	b.flap_ph = rng.randf() * TAU
	b.glide_cycle = rng.randf_range(GLIDE_CYCLE_S.x, GLIDE_CYCLE_S.y)
	b.glide_off = rng.randf()


func _init_circle(b: Bird, centre: Vector2, radius: float, rng: RandomNumberGenerator) -> void:
	b.centre = centre
	b.axes = Vector2(
		radius * rng.randf_range(ELLIPSE_F.x, ELLIPSE_F.y),
		radius * rng.randf_range(ELLIPSE_F.x, ELLIPSE_F.y)
	)
	b.rot = rng.randf() * TAU
	b.dir = 1.0 if rng.randf() < 0.5 else -1.0
	var speed: float = rng.randf_range(8.0, 12.0)
	if b.kind < _species.size() and _species[b.kind] != null:
		speed *= _species[b.kind].swim_speed_mps / 10.0
	b.omega = speed / ((b.axes.x + b.axes.y) * 0.5)
	b.ang0 = rng.randf() * TAU
	b.alt = rng.randf_range(ALT_M.x, ALT_M.y)
	b.bob_w = TAU / rng.randf_range(BOB_PERIOD_S.x, BOB_PERIOD_S.y)
	b.bob_ph = rng.randf() * TAU
	_build_floor_table(b)


## Terrain floor along the ellipse, conservative: each entry is the highest floor sampled over
## both neighbouring gaps (+ a margin), so the linear interpolation between two entries never
## dips under the terrain in between.
func _build_floor_table(b: Bird) -> void:
	var fine: PackedFloat32Array = PackedFloat32Array()
	var n: int = FLOOR_SAMPLES * FLOOR_SUBSAMPLES
	fine.resize(n)
	var any_land: bool = false
	for j: int in n:
		fine[j] = floor_at(_ellipse_xz(b, TAU * float(j) / float(n)))
		any_land = any_land or fine[j] > MIN_ALT_M
	b.floor_table.resize(FLOOR_SAMPLES)
	for s: int in FLOOR_SAMPLES:
		var f: float = MIN_ALT_M
		if any_land:
			for j: int in range(-FLOOR_SUBSAMPLES, FLOOR_SUBSAMPLES + 1):
				f = maxf(f, fine[posmod(s * FLOOR_SUBSAMPLES + j, n)] + FLOOR_MARGIN_M)
		b.floor_table[s] = f


## Re-homes a follower on the island nearest to `p`, its circle passing close to `p`.
func _rehome(b: Bird, p: Vector3) -> void:
	var i: int = _nearest_island(Vector2(p.x, p.z))
	if i < 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = b.seed + i
	var d: IslandData = _islands[i].data
	_init_circle(b, d.position, d.radius_m, rng)
	b.home = i
	# Enter the circle at the point nearest to where the bird is now.
	var rel: Vector2 = Vector2(p.x, p.z) - d.position
	var l: Vector2 = rel.rotated(-b.rot)
	var th: float = atan2(l.y / b.axes.y, l.x / b.axes.x)
	b.ang0 = th - b.dir * b.omega * _t


func _start_followers() -> void:
	var near: bool = _boat_near_land()
	for b: Bird in _birds:
		if not b.follower:
			continue
		b.snap = Vector3.ZERO
		if near:
			b.mode = Mode.FOLLOW
			b.pos = _follow_target(b)
			b.vel = _boat_vel
		else:
			var bp: Vector3 = boat.global_position if boat != null else Vector3.ZERO
			_rehome(b, bp)
			b.mode = Mode.CIRCLE
			_circle_state(b, _t)


# ---------------------------------------------------------------- motion


func _ellipse_xz(b: Bird, th: float) -> Vector2:
	var l := Vector2(b.axes.x * cos(th), b.axes.y * sin(th))
	return b.centre + l.rotated(b.rot)


func _theta(b: Bird, t: float) -> float:
	return b.ang0 + b.dir * b.omega * t


func _circle_pos(b: Bird, t: float) -> Vector3:
	var th: float = _theta(b, t)
	var xz: Vector2 = _ellipse_xz(b, th)
	var y: float = b.alt + BOB_M * sin(b.bob_w * t + b.bob_ph)
	return Vector3(xz.x, maxf(y, _table_floor(b, th)), xz.y)


## Sets b.pos and b.vel on the circle at time t and returns the bank there (one sin/cos).
func _circle_state(b: Bird, t: float) -> float:
	var th: float = _theta(b, t)
	var sn: float = sin(th)
	var cs: float = cos(th)
	var a: float = b.axes.x
	var c: float = b.axes.y
	var cr: float = cos(b.rot)
	var sr: float = sin(b.rot)
	var lx: float = a * cs
	var lz: float = c * sn
	var bob: float = b.bob_w * t + b.bob_ph
	var y: float = maxf(b.alt + BOB_M * sin(bob), _table_floor(b, th))
	b.pos = Vector3(b.centre.x + lx * cr - lz * sr, y, b.centre.y + lx * sr + lz * cr)
	var w: float = b.dir * b.omega
	var vx: float = -a * sn * w
	var vz: float = c * cs * w
	b.vel = Vector3(vx * cr - vz * sr, BOB_M * b.bob_w * cos(bob), vx * sr + vz * cr)
	var q: float = a * a * sn * sn + c * c * cs * cs
	var r: float = q * sqrt(q) / (a * c)
	return b.dir * bank_angle(b.omega * sqrt(q), r)


func _table_floor(b: Bird, th: float) -> float:
	var n: int = b.floor_table.size()
	if n == 0:
		return MIN_ALT_M
	var f: float = fposmod(th / TAU, 1.0) * float(n)
	var i0: int = int(f) % n
	var i1: int = (i0 + 1) % n
	return lerpf(b.floor_table[i0], b.floor_table[i1], f - floorf(f))


func _update_bird(b: Bird, dt: float, cam: Vector3) -> void:
	var old_vel: Vector3 = b.vel
	var raw: Vector3
	var bank_target: float = 0.0
	var circling: bool = b.mode == Mode.CIRCLE
	if circling:
		# Analytic in time, so a bird whose whole circle is out of camera range is skipped.
		var reach: float = CULL_M + maxf(b.axes.x, b.axes.y)
		if Vector2(cam.x, cam.z).distance_squared_to(b.centre) > reach * reach:
			b.drawn = false
			return
		bank_target = _circle_state(b, _t)
		raw = b.pos
	else:
		raw = _steer(b, dt)
	b.snap = b.snap * exp(-dt / SNAP_DECAY_S)
	var p: Vector3 = raw + b.snap
	if _presence < 1.0:
		p = _roost_blend(b, p)
	elif not circling or b.snap.length_squared() > 1e-4:
		p.y = maxf(p.y, floor_at(Vector2(p.x, p.z)))
	b.pos = p
	if not circling:
		bank_target = _bank_from_motion(old_vel, b.vel, dt)
	b.bank = lerpf(b.bank, bank_target, 1.0 - exp(-dt * 3.0))
	_update_flap(b, dt, circling)
	b.drawn = cam.distance_squared_to(b.pos) <= CULL_M * CULL_M


## Followers, joiners and peelers: steer toward a moving target, matching the boat's speed.
func _steer(b: Bird, dt: float) -> Vector3:
	var target: Vector3
	var want: Vector3
	match b.mode:
		Mode.FOLLOW:
			target = _follow_target(b)
			want = _boat_vel + (target - b.pos) * 0.8
			want = want.limit_length(TRANSIT_MPS * 1.4)
		Mode.JOIN:
			target = _follow_target(b)
			want = (target - b.pos).normalized() * TRANSIT_MPS + _boat_vel
		_:
			target = _circle_pos(b, _t)
			want = (target - b.pos).normalized() * TRANSIT_MPS
	b.vel = b.vel.lerp(want, 1.0 - exp(-dt * 1.5))
	var p: Vector3 = b.pos - b.snap + b.vel * dt
	if b.mode == Mode.JOIN and p.distance_to(target) < ARRIVE_M:
		b.mode = Mode.FOLLOW
	elif b.mode == Mode.PEEL and p.distance_to(target) < ARRIVE_M:
		# Hand over to the analytic circle; the small gap closes over SNAP_DECAY_S.
		b.mode = Mode.CIRCLE
		b.snap = p - target
	return p


func _follow_target(b: Bird) -> Vector3:
	if boat == null:
		return b.pos
	var fwd: Vector3 = -boat.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 1e-6 else Vector3.FORWARD
	var side: Vector3 = Vector3(-fwd.z, 0.0, fwd.x)
	var s: float = float(b.seed % 997)
	var n1: float = _noise.get_noise_2d(_t, s) * 0.5 + 0.5
	var n2: float = _noise.get_noise_2d(_t, s + 50.0) * 0.5 + 0.5
	var n3: float = _noise.get_noise_2d(_t, s + 100.0)
	var back: float = lerpf(FOLLOW_BACK_M.x, FOLLOW_BACK_M.y, n1)
	var top: float = FOLLOW_UP_M.y - (back - FOLLOW_BACK_M.x) * FOLLOW_UP_PER_BACK
	var up: float = lerpf(FOLLOW_UP_M.x, maxf(top, FOLLOW_UP_M.x), n2)
	var bp: Vector3 = boat.global_position
	var off: float = b.lane * FOLLOW_LANE_M + n3 * FOLLOW_SIDE_M
	return Vector3(bp.x, 0.0, bp.z) - fwd * back + side * off + Vector3.UP * up


## Night and storm exit: blend toward a low point over the home island's centre.
func _roost_blend(b: Bird, p: Vector3) -> Vector3:
	var i: int = b.home if b.home >= 0 else _nearest_island(Vector2(p.x, p.z))
	if i < 0:
		return p
	var c: Vector2 = _islands[i].data.position
	var roost := Vector3(c.x, 0.0, c.y)
	var k: float = smoothstep(0.0, 1.0, 1.0 - _presence)
	var q: Vector3 = p.lerp(roost, k)
	q.y = maxf(lerpf(p.y, 0.0, k), floor_at(Vector2(q.x, q.z)))
	return q


func _bank_from_motion(old_vel: Vector3, new_vel: Vector3, dt: float) -> float:
	var v_old := Vector2(old_vel.x, old_vel.z)
	var v_new := Vector2(new_vel.x, new_vel.z)
	var speed: float = v_new.length()
	if dt <= 0.0 or speed < 1.0 or v_old.length() < 1.0:
		return 0.0
	var rate: float = v_old.angle_to(v_new)
	if absf(rate) < 1e-5:
		return 0.0
	var omega: float = rate / dt
	# Godot's angle_to in (x, z) is clockwise from above, so omega > 0 is a right turn.
	return signf(omega) * bank_angle(speed, speed / absf(omega))


## A flock's or a perch's bird; false when it is to be removed.
func _update_extra(b: Bird, dt: float, cam: Vector3) -> bool:
	var old_vel: Vector3 = b.vel
	if not flocks.update(b, dt, boat_xz()):
		return false
	if _presence < 1.0:
		b.pos = _roost_blend(b, b.pos)
	b.bank = lerpf(b.bank, _bank_from_motion(old_vel, b.vel, dt), 1.0 - exp(-dt * 3.0))
	if b.folded > 0.5:
		b.flapping = 0.0
		b.bank = 0.0
	else:
		_update_flap(b, dt, false)
	b.drawn = b.fade > 0.0 and cam.distance_squared_to(b.pos) <= CULL_M * CULL_M
	return true


func _update_flap(b: Bird, dt: float, circling: bool) -> void:
	var flap: bool = true
	var cyc: float = fposmod(_t / b.glide_cycle + b.glide_off, 1.0)
	if cyc < GLIDE_FRACTION:
		flap = false
	if not circling and b.mode != Mode.FOLLOW and b.vel.y > 1.0:
		flap = true  # climbing out
	b.flapping = move_toward(b.flapping, 1.0 if flap else 0.0, dt * 2.0)
	b.flap_ph = fmod(b.flap_ph + dt * b.flap_hz * TAU * maxf(b.flapping, 0.15), TAU * 1000.0)


func _update_follower_mode(b: Bird, near_land: bool) -> void:
	if near_land and (b.mode == Mode.CIRCLE or b.mode == Mode.PEEL):
		b.mode = Mode.JOIN
	elif not near_land and (b.mode == Mode.FOLLOW or b.mode == Mode.JOIN):
		_rehome(b, b.pos)
		b.mode = Mode.PEEL


# ---------------------------------------------------------------- environment


func _out_allowed() -> bool:
	var elev: float = float(sun_elevation_source.call())
	var stormy: bool = bool(stormy_source.call())
	return elev > deg_to_rad(NIGHT_ELEVATION_DEG) and not stormy


func _track_boat(dt: float) -> void:
	if boat == null or dt <= 0.0:
		return
	var p: Vector3 = boat.global_position
	if _boat_prev == Vector3.INF:
		_start_followers()  # the boat may have been placed after setup()
	else:
		var v: Vector3 = (p - _boat_prev) / dt
		v.y = 0.0
		# A jump (teleport, load) is not a speed; the followers come along with the boat.
		if v.length() < JUMP_MPS:
			_boat_vel = _boat_vel.lerp(v, 1.0 - exp(-dt * 2.0))
		else:
			_boat_vel = Vector3.ZERO
			_start_followers()
	_boat_prev = p


func _boat_near_land() -> bool:
	if boat == null:
		return false
	var p: Vector2 = Vector2(boat.global_position.x, boat.global_position.z)
	return _land_distance(p) <= FOLLOW_LAND_M


func _land_distance(p: Vector2) -> float:
	var best: float = INF
	for isl: Island in _islands:
		var rel: Vector2 = p - isl.data.position
		var theta: float = atan2(rel.x, -rel.y)
		best = minf(best, rel.length() - isl.shore_radius_at(theta))
	return best


func _nearest_island(p: Vector2) -> int:
	var best: int = -1
	var best_d: float = INF
	for i: int in _islands.size():
		var d: float = p.distance_to(_islands[i].data.position) - _islands[i].data.radius_m
		if d < best_d:
			best_d = d
			best = i
	return best


func _camera_pos() -> Vector3:
	if _camera_override != null:
		return _camera_override
	if is_inside_tree():
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam != null:
			return cam.global_position
	if boat != null:
		return boat.global_position
	return Vector3.ZERO


# ---------------------------------------------------------------- rendering


func _alloc() -> void:
	var counts: Array[int] = [0, 0]
	for b: Bird in _birds:
		counts[b.kind] += 1
	_buffers.clear()
	for k: int in _mmi.size():
		_mmi[k].multimesh.instance_count = counts[k]
		_mmi[k].multimesh.visible_instance_count = 0
		var buf := PackedFloat32Array()
		buf.resize(counts[k] * FLOATS_PER_BIRD)
		_buffers.append(buf)


func _draw() -> void:
	realloc_buffers()
	if _mmi.is_empty():
		return
	var fade: float = smoothstep(0.0, 1.0, _presence)
	for k: int in _mmi.size():
		var mm: MultiMesh = _mmi[k].multimesh
		var buf: PackedFloat32Array = _buffers[k]
		var n: int = 0
		if _presence > 0.0:
			for b: Bird in _birds:
				if b.kind != k or not b.drawn:
					continue
				var o: int = n * FLOATS_PER_BIRD
				if o >= buf.size():
					break
				var x: Transform3D = _bird_transform(b)
				buf[o] = x.basis.x.x
				buf[o + 1] = x.basis.y.x
				buf[o + 2] = x.basis.z.x
				buf[o + 3] = x.origin.x
				buf[o + 4] = x.basis.x.y
				buf[o + 5] = x.basis.y.y
				buf[o + 6] = x.basis.z.y
				buf[o + 7] = x.origin.y
				buf[o + 8] = x.basis.x.z
				buf[o + 9] = x.basis.y.z
				buf[o + 10] = x.basis.z.z
				buf[o + 11] = x.origin.z
				buf[o + 12] = b.flap_ph
				buf[o + 13] = b.flapping
				buf[o + 14] = fade * b.fade
				buf[o + 15] = SITTING if b.mode == Mode.PERCH else b.folded
				n += 1
		if n > 0:
			mm.buffer = buf
		_buffers[k] = buf
		mm.visible_instance_count = n
		_mmi[k].visible = n > 0


## Instance buffer of a species as last sent to its MultiMesh (tests).
func instance_buffer(kind: int) -> PackedFloat32Array:
	return _buffers[kind]


func _bird_transform(b: Bird) -> Transform3D:
	var v: Vector3 = b.vel
	if Vector2(v.x, v.z).length_squared() < 0.01:
		v = Vector3(0.0, 0.0, -1.0)
	v.y = clampf(v.y, -0.4 * v.length(), 0.4 * v.length())
	var look := Basis.looking_at(v.normalized(), Vector3.UP)
	var fwd: Vector3 = -look.z
	if b.mode == Mode.PERCH:  # #17: sitting up on its mark, not lying along the deck
		look = look * Basis(Vector3.RIGHT, PERCH_PITCH)
		var length: float = BirdMesh.params(b.kind, display_scale(b.kind))["length"]
		return Transform3D(look, b.pos + Vector3.UP * PERCH_LIFT_F * length)
	return Transform3D(Basis(fwd, b.bank) * look, b.pos)
