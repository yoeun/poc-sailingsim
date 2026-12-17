class_name MarineLife
extends Node3D
## Marine life (#61): static reef fish schools placed at region load, and mobile groups
## (dolphins, sea turtles, mantas, reef sharks, humpbacks) spawned by rule as the boat sails.
## Every game minute, for each mobile species, while the boat is in water that suits it (depth,
## a bottom within reach, distance from land, time of day, weather at most max_weather, season),
## a group spawns with probability 1 − (1 − chance_per_game_h)^(1/60), out of view (≥ 120 m from
## the camera, taken as 155 m from the boat; whales 200–800 m beside or ahead of the boat). At
## most one group per species and four in all; a group despawns 1.5 km from the boat or when its
## behaviour ends.
##
## Stepped from World.sim_step (step(dt)): behaviours move the animals at the simulation rate, so
## headless and rendered runs see the same animals. Fish schools and their scatter update per
## frame (_process). Visual only: nothing here applies a force or is in the hull contact layer;
## animals keep min_boat_distance_m from the hull by steering and, at the last, by being moved
## out. Not saved: after a load no animals are active and the schools are rebuilt.
##
## Wiring (world.gd): `boat` = the player boat's BoatPhysics, `sun_elevation_source` and
## `weather_index_source`, then setup() after the region loaded.
##
## Issue #17: planned spawns (spawn_planned, the leg planner's) add a tagged group and never
## replace or remove one; they may take the group count one over MAX_GROUPS, and natural rolls
## count them as taking room. `spawned` fires for natural groups only, `planned_spawned` for
## planned ones.

signal spawned(species: StringName, count: int)
signal planned_spawned(species: StringName, count: int, tag: StringName)

const SPECIES_DIR: String = "res://data/species/"
const SHADER_PATH: String = "res://shaders/swim.gdshader"
const FISH: StringName = &"fish_school"
const MOBILE: Array[StringName] = [
	&"dolphin", &"sea_turtle", &"manta", &"reef_shark", &"humpback", &"harbor_seal", &"orca"
]
const MAX_GROUPS: int = 4
const DESPAWN_M: float = 1500.0
## Spawn at least this far from the camera. The simulation never reads the camera (a headless
## run and a rendered one must spawn the same animals), so the camera stands in at the boat plus
## SPAWN_CAMERA_M, about where the chase camera sits.
const SPAWN_VIEW_M: float = 120.0
const SPAWN_CAMERA_M: float = 35.0
const SPAWN_RING_M := Vector2(150.0, 320.0)  # from the boat
const SPAWN_SPOT_M: float = 100.0  # a spawn point has one of its bottoms within this
const WHALE_RING_M := Vector2(200.0, 800.0)
const WHALE_SIDE_DEG: float = 100.0  # beside or ahead: within this of the boat's heading
const SPAWN_TRIES: int = 24
const GROUP_SPREAD_M: float = 4.0  # animals start this far apart (x length)
const GAME_MINUTE_S: float = 60.0
const NIGHT_ELEVATION_DEG: float = -4.0  # "day" above this sun elevation
## #115: animals show through the distance haze better than the sea does: this share of the
## weather's fog (all of it in Learn's thick fog, FogOverlay).
const HAZE_SHARE: float = 0.25
const DRY_SEASON: Array[Vector2i] = [Vector2i(1, 150), Vector2i(320, 365)]  # days of the year
const NORTH_SUMMER := Vector2i(121, 273)  # "summer" north of the equator (May to September)
const HULL_HALF_M: float = 4.9  # the hull as a segment, stem to stern, for clearances
const WHALE_WARN_M: float = 300.0
const SEED_OFFSET: int = 2901
const WEATHER_DIR: String = "res://data/weather/"
const KINDS: Dictionary = {
	&"dolphin": MarineMesh.Kind.DOLPHIN,
	&"sea_turtle": MarineMesh.Kind.TURTLE,
	&"manta": MarineMesh.Kind.MANTA,
	&"reef_shark": MarineMesh.Kind.SHARK,
	&"humpback": MarineMesh.Kind.HUMPBACK,
	&"harbor_seal": MarineMesh.Kind.SEAL,
	&"orca": MarineMesh.Kind.ORCA,
}

## The player boat's physics (position, heading, velocity); null = no boat.
var boat: BoatPhysics
## () -> float, sun elevation in radians. world.gd sets it to the real sun (SunCalc).
var sun_elevation_source: Callable = Birds.default_sun_elevation
## () -> int, the weather kind's index (0 sunny ... 5 hurricane). world.gd sets it.
var weather_index_source: Callable = func() -> int: return 0
## Tests: >= 0 replaces the per-minute spawn probability.
var spawn_roll_override: float = -1.0
var habitat := Habitat.new()
var fish: FishSchools
var fx: MarineFx
var rng := RandomNumberGenerator.new()
var time: float = 0.0  # simulation seconds since setup
var step_usec: int = 0  # wall-clock time of the last step (F3 overlay, quality timing)
var step_usec_max: int = 0
var whale_warnings: int = 0

var _species: Dictionary = {}  # StringName -> SpeciesData
var _max_weather: Dictionary = {}  # StringName -> int (kind index)
var _meshes: Dictionary = {}  # StringName -> ArrayMesh
var _mats: Array[ShaderMaterial] = []  # every mobile species' swim material (the haze)
var _groups: Array[MarineGroup] = []
var _minute_acc: float = 0.0
var _camera_override: Variant = null
var _seq: int = 0


func _init() -> void:
	name = "MarineLife"
	for id: StringName in MOBILE + [FISH]:
		var sp := load(SPECIES_DIR + String(id) + ".tres") as SpeciesData
		_species[id] = sp
		var kind := load(WEATHER_DIR + String(sp.max_weather) + ".tres") as WeatherKind
		_max_weather[id] = kind.index if kind != null else 3
	fish = FishSchools.new()
	fish.name = "FishSchools"
	fish.species = _species[FISH]
	add_child(fish)
	fx = MarineFx.new()
	fx.name = "Fx"
	add_child(fx)


func _ready() -> void:
	_build_meshes()


func _process(delta: float) -> void:
	_update_haze()
	if Clock.paused:
		return
	fish.update(delta, _camera_pos(), self)


## Builds the habitat grids and the fish schools from the loaded region (Seabed). Call after the
## region loaded (none: open sea, no schools).
func setup() -> void:
	clear()
	rng.seed = Game.rng_seed(Game.RNG_WILDLIFE) + SEED_OFFSET
	time = 0.0
	_minute_acc = 0.0
	habitat.build()
	var sites: PackedVector2Array = (
		habitat.fish_school_sites() if region_allows(FISH) else PackedVector2Array()
	)
	fish.setup(_species[FISH], sites)
	_build_meshes()


## Issue #73: the loaded region lists the species (RegionData.species_ids; empty, or no region:
## every species).
static func region_allows(id: StringName) -> bool:
	var r: RegionData = Seabed.region
	return r == null or r.species_ids.is_empty() or r.species_ids.has(String(id))


## Removes every mobile animal.
func clear() -> void:
	for g: MarineGroup in _groups:
		_free_group(g)
	_groups.clear()


## One simulation step (World.sim_step): spawn rolls every game minute, behaviours, clearances,
## despawns.
func step(dt: float) -> void:
	var t0: int = Time.get_ticks_usec()  # timing for the F3 overlay and the quality loop only
	time += dt
	_minute_acc += dt * Clock.day_rate
	if _minute_acc >= GAME_MINUTE_S:
		_minute_acc = fmod(_minute_acc, GAME_MINUTE_S)  # at most one roll per step (skip time)
		_roll_spawns()
	for g: MarineGroup in _groups:
		for a: Animal in g.animals:
			if a.done:
				continue
			a.behaviour.step(a, self, dt)
			_keep_clear(a)
			a.update_visual(dt)
			if a.done:
				a.visible = false
	_despawn()
	step_usec = Time.get_ticks_usec() - t0
	step_usec_max = maxi(step_usec_max, step_usec)


## Spawns a group of `species` now, ignoring the rules (tests, the F2 debug menu, scenarios):
## around `near` (x, z), or where a natural spawn would go (any open spot if none suits), of
## `count` animals (-1: a size from the species' group_size). Replaces the species' current group.
func force_spawn(
	species: StringName, near: Vector2 = Vector2.INF, count: int = -1
) -> Array[Animal]:
	var sp: SpeciesData = _species.get(species)
	if sp == null or species == FISH:
		return []
	for g: MarineGroup in _groups.duplicate():
		if g.species.id == species:
			_free_group(g)
			_groups.erase(g)
	var at: Vector2 = near
	if not at.is_finite():
		at = _spawn_point(sp)
	if not at.is_finite():
		at = boat_pos() + Vector2.from_angle(rng.randf() * TAU) * SPAWN_RING_M.x
	return _spawn_group(sp, at, count)


## Issue #17: adds a group of `species` around `near` (x, z) tagged `tag`, never replacing or
## removing one (natural or planned), of `count` animals (-1: from the species' group_size).
## `behaviour` replaces the species' own (&"circle_patrol" circles centre.call() -> Vector2, a
## centre that can move). Returns [] when MAX_GROUPS + 1 groups exist (or an unknown species).
func spawn_planned(
	species: StringName,
	near: Vector2,
	tag: StringName,
	count: int = -1,
	behaviour: StringName = &"",
	centre: Callable = Callable()
) -> Array[Animal]:
	var sp: SpeciesData = _species.get(species)
	if sp == null or species == FISH or _groups.size() >= MAX_GROUPS + 1:
		return []
	return _spawn_group(sp, near, count, tag, behaviour, centre)


## &"" for an animal of a natural group, else its planned spawn's tag.
func group_tag(a: Animal) -> StringName:
	return a.group.tag if a != null and a.group != null else &""


## Planned groups in play.
func planned_count() -> int:
	var n: int = 0
	for g: MarineGroup in _groups:
		if g.tag != &"":
			n += 1
	return n


## Every mobile animal still in play.
func active() -> Array[Animal]:
	var out: Array[Animal] = []
	for g: MarineGroup in _groups:
		for a: Animal in g.animals:
			if not a.done:
				out.append(a)
	return out


func group_count(species: StringName = &"") -> int:
	var n: int = 0
	for g: MarineGroup in _groups:
		if species == &"" or g.species.id == species:
			n += 1
	return n


func species(id: StringName) -> SpeciesData:
	return _species.get(id)


## The species' time, weather and season rules hold now.
func allowed_now(sp: SpeciesData) -> bool:
	var day: bool = float(sun_elevation_source.call()) > deg_to_rad(NIGHT_ELEVATION_DEG)
	if not sp.times.has("day" if day else "night"):
		return false
	if int(weather_index_source.call()) > int(_max_weather.get(sp.id, 3)):
		return false
	var seasons: PackedStringArray = species_seasons(sp)
	if seasons.is_empty():
		return true
	var now: PackedStringArray = seasons_now()
	for s: String in seasons:
		if now.has(s):
			return true
	return false


## The seasons sp appears in: the loaded region's override (RegionData.species_seasons, ticket
## #74: humpbacks in a northern summer) or the species row's; empty = all year.
static func species_seasons(sp: SpeciesData) -> PackedStringArray:
	var r: RegionData = Seabed.region
	if r != null and r.species_seasons.has(String(sp.id)):
		return PackedStringArray(r.species_seasons[String(sp.id)])
	return sp.seasons


## Every season name true now: season() ("dry" or "wet") and "summer" or "winter" (by the
## loaded region's hemisphere; north without a region).
static func seasons_now() -> PackedStringArray:
	var doy: int = SunCalc.day_of_year(Clock.day())
	var north_summer: bool = doy >= NORTH_SUMMER.x and doy <= NORTH_SUMMER.y
	var south: bool = Seabed.region != null and Seabed.region.origin_lat_deg < 0.0
	var summer: bool = north_summer != south
	return PackedStringArray([season(), "summer" if summer else "winter"])


## "dry" (day of the year 1–150 and 320–365) or "wet".
static func season() -> String:
	var doy: int = SunCalc.day_of_year(Clock.day())
	for r: Vector2i in DRY_SEASON:
		if doy >= r.x and doy <= r.y:
			return "dry"
	return "wet"


## Water at p suits the species: depth, a bottom within reach (bottom_within_m, or `reach_m`
## when given), distance from land.
func suitable(sp: SpeciesData, p: Vector2, reach_m: float = -1.0) -> bool:
	var d: float = Seabed.depth(p)
	if d < sp.depth_range_m.x or d > sp.depth_range_m.y:
		return false
	var ld: float = habitat.land_distance(p)
	if ld < sp.land_distance_m.x or ld > sp.land_distance_m.y:
		return false
	var reach: float = sp.bottom_within_m if reach_m < 0.0 else reach_m
	return habitat.bottom_distance(p, sp.bottoms) <= reach


## Would a spawn roll be made for this species now (the boat in suitable water, rules, caps)?
func can_spawn(sp: SpeciesData) -> bool:
	if boat == null or group_count(sp.id) > 0 or _groups.size() >= MAX_GROUPS:
		return false
	if not region_allows(sp.id):
		return false
	return allowed_now(sp) and suitable(sp, boat_pos())


# ---------------------------------------------------------------- the boat, for behaviours


func boat_pos() -> Vector2:
	return boat.pos if boat != null else Vector2.ZERO


func boat_fwd() -> Vector2:
	return boat.forward() if boat != null else Vector2(0.0, -1.0)


func boat_vel() -> Vector2:
	return boat.shown_world_velocity() if boat != null else Vector2.ZERO


## The stem (x, z).
func bow() -> Vector2:
	return boat_pos() + boat_fwd() * HULL_HALF_M


## Distance (m) from p to the hull (the stem-to-stern segment); INF without a boat.
func hull_distance(p: Vector2) -> float:
	if boat == null:
		return INF
	return p.distance_to(_hull_point(p))


## Unit direction from the hull to p.
func away_from_boat(p: Vector2) -> Vector2:
	if boat == null:
		return Vector2.RIGHT
	var d: Vector2 = p - _hull_point(p)
	if d.length_squared() < 1e-8:
		var f: Vector2 = boat_fwd()
		return Vector2(-f.y, f.x)
	return d.normalized()


func _hull_point(p: Vector2) -> Vector2:
	return Geometry2D.get_closest_point_to_segment(
		p, boat_pos() - boat_fwd() * HULL_HALF_M, boat_pos() + boat_fwd() * HULL_HALF_M
	)


func splash(p: Vector3, count: int) -> void:
	fx.splash(Vector3(p.x, Waves.height(Vector2(p.x, p.z)), p.z), count)


## A whale's blow at p, shaped for the species (#27: MarineFx.BLOW_SHAPES).
func blow(p: Vector3, species: StringName = &"humpback") -> void:
	var wind: Vector2 = (
		Wind.main.velocity_at(Vector2(p.x, p.z)) if Wind.main != null else Vector2.ZERO
	)
	fx.blow(p, wind, species)


## "Whale ahead: keep clear", once per whale.
func warn_whale(a: Animal) -> void:
	if a.warned:
		return
	a.warned = true
	whale_warnings += 1
	Events.message.emit(tr("MSG_WHALE_AHEAD"), &"info")


## Tests: cull the fish schools against this camera position instead of the viewport's camera.
func set_camera_position(p: Variant) -> void:
	_camera_override = p


# ---------------------------------------------------------------- spawning


func _roll_spawns() -> void:
	for id: StringName in MOBILE:
		var sp: SpeciesData = _species[id]
		if not can_spawn(sp):
			continue
		var p: float = spawn_roll_override
		if p < 0.0:
			p = 1.0 - pow(1.0 - clampf(sp.chance_per_game_h, 0.0, 1.0), 1.0 / 60.0)
		if rng.randf() >= p:
			continue
		var at: Vector2 = _spawn_point(sp)
		if at.is_finite():
			_spawn_group(sp, at)


## A spawn point out of view in water that suits the species, or Vector2.INF.
func _spawn_point(sp: SpeciesData) -> Vector2:
	var bp: Vector2 = boat_pos()
	var whale: bool = sp.behaviours.has("whale_cycle")
	for k: int in SPAWN_TRIES:
		var p: Vector2
		if whale:
			var off: float = deg_to_rad(rng.randf_range(-WHALE_SIDE_DEG, WHALE_SIDE_DEG))
			var r: float = rng.randf_range(WHALE_RING_M.x, WHALE_RING_M.y)
			p = bp + boat_fwd().rotated(off) * r
		else:
			p = (
				bp
				+ (
					Vector2.from_angle(rng.randf() * TAU)
					* rng.randf_range(SPAWN_RING_M.x, SPAWN_RING_M.y)
				)
			)
		if p.distance_to(bp) < SPAWN_VIEW_M + SPAWN_CAMERA_M:
			continue
		if suitable(sp, p, minf(sp.bottom_within_m, SPAWN_SPOT_M)):
			return p
	return Vector2.INF


func _spawn_group(
	sp: SpeciesData,
	at: Vector2,
	count: int = -1,
	tag: StringName = &"",
	behaviour: StringName = &"",
	centre: Callable = Callable()
) -> Array[Animal]:
	var out: Array[Animal] = []
	var kind: String = sp.behaviours[0] if not sp.behaviours.is_empty() else ""
	if behaviour != &"":
		kind = String(behaviour)
	if make_behaviour(kind) == null:
		return out
	var g := MarineGroup.new()
	g.species = sp
	g.home = at
	g.t0 = time
	g.tag = tag
	var n: int = rng.randi_range(sp.group_size.x, sp.group_size.y)
	if count > 0:
		n = count
	var face: Vector2 = (bow() - at).normalized() if boat != null else Vector2(0.0, -1.0)
	if kind == "whale_cycle":
		# Whales pass across the boat's line of sight.
		var side: float = 1.0 if rng.randf() < 0.5 else -1.0
		face = face.rotated(side * PI * 0.5 + rng.randf_range(-0.4, 0.4))
	_build_meshes()
	for i: int in n:
		var a := Animal.new()
		_seq += 1
		var b: AnimalBehaviour = make_behaviour(kind)
		if b is CirclePatrol and centre.is_valid():
			(b as CirclePatrol).centre_fn = centre
		a.setup(sp, i, g, b, _meshes[sp.id], rng.randi() + _seq)
		var off: Vector2 = (
			Vector2.from_angle(rng.randf() * TAU) * sp.length_m * GROUP_SPREAD_M * rng.randf()
		)
		if i == 0:
			off = Vector2.ZERO
		var p: Vector2 = at + off
		a.pos = Vector3(p.x, 0.0, p.y)
		a.pos.y = a.swim_y(maxf(sp.depth_pref_m.y * 0.5, 1.0))
		a.face(face)
		add_child(a)
		g.animals.append(a)
		out.append(a)
	_groups.append(g)
	for a: Animal in out:
		a.behaviour.start(a, self)
		a.update_visual(0.0)
	if tag == &"":
		spawned.emit(sp.id, n)
	else:
		planned_spawned.emit(sp.id, n, tag)
	return out


## The behaviour named in SpeciesData.behaviours, or null.
static func make_behaviour(kind: String) -> AnimalBehaviour:
	match kind:
		"bow_ride":
			return BowRide.new()
		"surface_breathe":
			return SurfaceBreathe.new()
		"glide_leap":
			return GlideLeap.new()
		"circle_patrol":
			return CirclePatrol.new()
		"whale_cycle":
			return WhaleCycle.new()
	return null


func _despawn() -> void:
	var bp: Vector2 = boat_pos()
	for g: MarineGroup in _groups.duplicate():
		var far: bool = boat != null
		for a: Animal in g.animals:
			if not a.done and a.xz().distance_to(bp) <= DESPAWN_M:
				far = false
		if g.finished() or far:
			_free_group(g)
			_groups.erase(g)


func _free_group(g: MarineGroup) -> void:
	for a: Animal in g.animals:
		a.done = true
		a.visible = false
		a.queue_free()


## Animals never come closer than min_boat_distance_m to the hull: moved straight out.
func _keep_clear(a: Animal) -> void:
	if boat == null:
		return
	var p: Vector2 = a.xz()
	var min_d: float = a.species.min_boat_distance_m
	var hp: Vector2 = _hull_point(p)
	var d: float = p.distance_to(hp)
	if d >= min_d:
		return
	var out: Vector2 = away_from_boat(p)
	var q: Vector2 = hp + out * min_d
	a.pos.x = q.x
	a.pos.z = q.y


func _build_meshes() -> void:
	for id: StringName in KINDS:
		if _meshes.has(id):
			continue
		var sp: SpeciesData = _species[id]
		var kind: MarineMesh.Kind = KINDS[id]
		# #27: the far LOD as metadata on the near mesh (meta "far", "lod_m"), the orca's
		# female variant as meta "variants" (Animal.setup reads both).
		var built: Array[ArrayMesh] = []
		for v: int in (MarineMesh.FILES[kind] as Array).size():
			var mat: ShaderMaterial = _swim_material(kind, sp.display_scale, v)
			_mats.append(mat)
			var mesh: ArrayMesh = MarineMesh.build(kind, sp.display_scale, v)
			mesh.surface_set_material(0, mat)
			var far: ArrayMesh = MarineMesh.build_far(kind, sp.display_scale, v)
			far.surface_set_material(0, mat)
			mesh.set_meta(&"far", far)
			mesh.set_meta(&"lod_m", MarineMesh.LOD_SWITCH_M[kind])
			built.append(mesh)
		if built.size() > 1:
			built[0].set_meta(&"variants", built.slice(1))
		_meshes[id] = built[0]


## The fog the animals are drawn in (HAZE_SHARE of the weather's; the fish under water all of it).
func _update_haze() -> void:
	var w: Weather = Weather.main
	if w == null or w.environment == null or not w.environment.fog_enabled:
		return
	var env: Environment = w.environment
	var c: Color = env.fog_light_color.srgb_to_linear() * env.fog_light_energy
	var density: float = env.fog_density * lerpf(HAZE_SHARE, 1.0, w.fog_overlay)
	for m: ShaderMaterial in _mats:
		m.set_shader_parameter(&"haze_color", Vector3(c.r, c.g, c.b))
		m.set_shader_parameter(&"haze_density", density)
	fish.set_haze(Vector3(c.r, c.g, c.b), env.fog_density)


## The swim material of one animal (#115: with its variant's pattern), shared by near and far.
static func _swim_material(kind: MarineMesh.Kind, scale: float, variant: int) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER_PATH) as Shader
	var u: Dictionary = MarineMesh.swim_uniforms(kind, scale)
	for k: String in u:
		mat.set_shader_parameter(k, u[k])
	var tex: Texture2D = MarineMesh.pattern(kind, variant)
	if tex != null:
		mat.set_shader_parameter(&"pattern", tex)
	return mat


func _camera_pos() -> Vector3:
	if _camera_override != null:
		return _camera_override
	if is_inside_tree():
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam != null:
			return cam.global_position
	var bp: Vector2 = boat_pos()
	return Vector3(bp.x, 0.0, bp.y)
