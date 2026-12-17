extends GutTest
## Issues #27 and #115: the sea animals' art. Triangle budgets near and far, the crowd budget, the
## far LOD wiring (animals and the hauled-out seals of Shaw Rocks), the pattern textures, the blow
## shapes, and the behaviours unchanged by the visual poses.

const BOAT_CONFIG: String = "res://data/boats/sloop32_physics.tres"
const DT: float = 1.0 / 30.0
## The digest of a 10-minute forced run of an orca, a humpback, a seal and a turtle (horizontal
## positions at 1 mm, states and blow times every second), recorded on main before #27.
const BEHAVIOUR_DIGEST: String = "399e5973a3b2bb8195cc73a9ca785789"

var _boat: BoatPhysics
var _saved_game_time: float = 0.0


func before_each() -> void:
	_saved_game_time = Clock.game_time
	Clock.game_time = 10.0 * 3600.0
	_boat = BoatPhysics.new(load(BOAT_CONFIG) as BoatConfig)


func after_each() -> void:
	Clock.game_time = _saved_game_time
	Seabed.depth_override = Callable()
	Seabed.unload()


func _ml() -> MarineLife:
	Seabed.unload()
	var ml := MarineLife.new()
	add_child_autofree(ml)
	ml.set_process(false)
	ml.boat = _boat
	ml.fx.sounds = false
	ml.setup()
	return ml


func _run(ml: MarineLife, seconds: float, on_second: Callable = Callable()) -> void:
	var n: int = roundi(seconds / DT)
	for i: int in n:
		Clock.game_time += DT * Clock.day_rate
		ml.step(DT)
		if (i + 1) % 30 == 0 and on_second.is_valid():
			on_second.call()


## WhaleCycle and SurfaceBreathe move the animals exactly as before #27 (the y and the
## pitch may differ: the poses are visual).
func test_behaviour_unchanged() -> void:
	# A known world, whatever earlier tests left: the seed, the clock, a fresh Gerstner sea.
	var keep: Array = [Game.seed_text, Clock.day_rate, Waves.sea_scale, Waves.sea_dir, Waves.tide_m]
	Game.set_seed("1234")
	Clock.day_rate = 12.0
	Clock.passage_factor = 1
	Waves.set_backend(&"gerstner")
	Waves.reset_phase()
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0.0, 1.0)
	Waves.tide_m = 0.0
	Waves.shelter_fn = Callable()
	_behaviour_run()
	Game.set_seed(keep[0])
	Clock.day_rate = keep[1]
	Waves.sea_scale = keep[2]
	Waves.sea_dir = keep[3]
	Waves.tide_m = keep[4]
	Waves.reset_backend()


func _behaviour_run() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 35.0
	var ml: MarineLife = _ml()
	_boat.pos = Vector2.ZERO
	var spawns: Array = [
		[&"orca", Vector2(0.0, -400.0)],
		[&"humpback", Vector2(500.0, 0.0)],
		[&"harbor_seal", Vector2(-200.0, 100.0)],
		[&"sea_turtle", Vector2(100.0, 250.0)],
	]
	var animals: Array[Animal] = []
	for s: Array in spawns:
		animals.append_array(ml.force_spawn(s[0], s[1], 1))
	assert_eq(animals.size(), 4)
	var lines: PackedStringArray = []
	var blows: Array[int] = [0]
	var rec := func() -> void:
		var line: String = "%.0f" % ml.time
		for a: Animal in animals:
			line += "|%.3f,%.3f,%s,%s" % [a.pos.x, a.pos.z, a.behaviour.state_name(), a.done]
		if ml.fx.blow_count != blows[0]:
			blows[0] = ml.fx.blow_count
			line += "|blow%d" % blows[0]
		lines.append(line)
	_run(ml, 600.0, rec)
	var digest: String = "|".join(lines).md5_text()
	gut.p("behaviour digest %s (%d blows)" % [digest, blows[0]])
	assert_eq(digest, BEHAVIOUR_DIGEST, "the horizontal paths, states and blows are unchanged")


## Each animal's near and far mesh (both orca variants) within MarineMesh.TRIANGLES, the near at
## least 60% of its maximum, the far fewer with the same bounding box (within 10%).
func test_triangle_budgets() -> void:
	for kind: MarineMesh.Kind in MarineMesh.FILES:
		var budget: Array = MarineMesh.TRIANGLES[kind]
		for v: int in (MarineMesh.FILES[kind] as Array).size():
			var near: ArrayMesh = MarineMesh.build(kind, 1.0, v)
			var far: ArrayMesh = MarineMesh.build_far(kind, 1.0, v)
			var n: int = MarineMesh.triangle_count(near)
			var f: int = MarineMesh.triangle_count(far)
			var what: String = "kind %d variant %d: %d / %d triangles" % [kind, v, n, f]
			gut.p(what)
			assert_between(n, roundi(budget[0] * 0.6), budget[0], what + " (near)")
			assert_lte(f, budget[1], what + " (far)")
			assert_lt(f, n, what + " (far fewer)")
			var a: AABB = near.get_aabb()
			var b: AABB = far.get_aabb()
			var tol: float = maxf(a.size.x, maxf(a.size.y, a.size.z)) * 0.1
			# The near fish's side fins stick out past the body; the far fish have none (#115).
			var fish: bool = kind in FishSchools.KINDS
			for i: int in [1, 2] if fish else [0, 1, 2]:
				assert_almost_eq(b.size[i], a.size[i], a.size[i] * 0.1, what + " size %d" % i)
				assert_almost_eq(b.get_center()[i], a.get_center()[i], tol, what + " centre %d" % i)


## The heaviest crowd the spawn rules allow, all at near LOD: 4 groups at their largest (one
## group per species: the four mammals with the most triangles per group) and the 14 hauled-out
## seals of one rock, under 15,000 triangles.
func test_crowd_budget() -> void:
	var ml: MarineLife = _ml()
	var per_group: Array[int] = []
	for id: StringName in [&"dolphin", &"harbor_seal", &"orca", &"humpback"]:
		var sp: SpeciesData = ml.species(id)
		var mesh: ArrayMesh = MarineMesh.build(MarineLife.KINDS[id], sp.display_scale)
		per_group.append(MarineMesh.triangle_count(mesh) * sp.group_size.y)
	var total: int = 0
	for t: int in per_group:
		total += t
	var hauled: ArrayMesh = MarineMesh.build(MarineMesh.Kind.SEAL_HAULED)
	total += MarineMesh.triangle_count(hauled) * RockyFirBuilder.SEALS.y
	gut.p("crowd: %d triangles" % total)
	assert_lt(total, 15000)


func _check_lod(a: Animal, kind: MarineMesh.Kind) -> void:
	var lod: float = MarineMesh.LOD_SWITCH_M[kind]
	assert_not_null(a.far_instance, "%s has a far LOD" % a.name)
	if a.far_instance == null:
		return
	assert_eq(a.mesh_instance.visibility_range_end, lod, "%s near ends at the switch" % a.name)
	assert_eq(a.far_instance.visibility_range_begin, lod, "%s far begins at the switch" % a.name)
	var mat: Material = a.mesh_instance.mesh.surface_get_material(0)
	assert_true(mat is ShaderMaterial, "swim material")
	assert_eq(a.far_instance.mesh.surface_get_material(0), mat, "the same swim material")
	for u: StringName in [&"anim_phase", &"anim_amp"]:
		assert_eq(
			a.far_instance.get_instance_shader_parameter(u),
			a.mesh_instance.get_instance_shader_parameter(u),
			"%s: same %s" % [a.name, u]
		)


## Forced animals draw a near and a far mesh switching at LOD_SWITCH_M; an orca pod has one
## male (index 0, the tall fin) and females and young.
func test_lod_switch() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 60.0
	var ml: MarineLife = _ml()
	var kinds: Dictionary = MarineLife.KINDS
	for id: StringName in kinds:
		var got: Array[Animal] = ml.force_spawn(id, Vector2(0.0, -400.0), 4)
		assert_eq(got.size(), 4)
		_run(ml, 1.0)
		for a: Animal in got:
			_check_lod(a, kinds[id])
		if id == &"orca":
			var male: Mesh = got[0].mesh_instance.mesh
			for a: Animal in got.slice(1):
				assert_ne(a.mesh_instance.mesh, male, "a female or young")
				assert_lt(a.size, 1.0, "drawn smaller than the male")
			var fin_m: float = male.get_aabb().end.y
			var fin_f: float = got[1].mesh_instance.mesh.get_aabb().end.y
			assert_gt(fin_m, fin_f * 1.3, "the male's dorsal fin is taller")


## Shaw Rocks' seals are hauled-out seals with both LOD instances, gone at SEAL_FAR_M.
func test_shaw_rocks_seals() -> void:
	RegionLoader.load_region(RegionIndex.path_for(&"northwest"))
	var r: RegionData = load(RegionIndex.path_for(&"northwest")) as RegionData
	var isl := Island.new()
	isl.data = r.island(&"shaw")
	add_child_autofree(isl)
	var lod: float = MarineMesh.LOD_SWITCH_M[MarineMesh.Kind.SEAL_HAULED]
	var want: int = MarineMesh.triangle_count(MarineMesh.build(MarineMesh.Kind.SEAL_HAULED))
	var near: int = 0
	var far: int = 0
	for c: Node in isl.get_children():
		var mi := c as MeshInstance3D
		if mi == null:
			continue
		if c.name.begins_with("Seal"):
			near += 1
			assert_eq(MarineMesh.triangle_count(mi.mesh), want, "the hauled-out seal")
			assert_eq(mi.visibility_range_end, lod)
		elif c.name.begins_with("FarSeal"):
			far += 1
			assert_eq(mi.visibility_range_begin, lod)
			assert_eq(mi.visibility_range_end, RockyFirBuilder.SEAL_FAR_M)
	assert_gt(near, 0, "seals on Shaw Rocks")
	assert_eq(far, near, "each with its far LOD")
	RegionLoader.clear()


## #115: every kind with a pattern has UVs near and far, and the spawned animals' swim material
## has that pattern; the orca male's and female's differ.
func test_patterns_are_wired() -> void:
	for kind: MarineMesh.Kind in MarineMesh.PATTERNS:
		for v: int in (MarineMesh.PATTERNS[kind] as Array).size():
			assert_not_null(MarineMesh.pattern(kind, v), "kind %d has its pattern" % kind)
			for mesh: ArrayMesh in [
				MarineMesh.build(kind, 1.0, v), MarineMesh.build_far(kind, 1.0, v)
			]:
				var uvs: Variant = mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
				assert_true(uvs != null and not (uvs as PackedVector2Array).is_empty(), "UVs")
	Seabed.depth_override = func(_p: Vector2) -> float: return 60.0
	var ml: MarineLife = _ml()
	for id: StringName in MarineLife.KINDS:
		var kind: MarineMesh.Kind = MarineLife.KINDS[id]
		var got: Array[Animal] = ml.force_spawn(id, Vector2(0.0, -400.0), 2)
		for a: Animal in got:
			var mat := a.mesh_instance.mesh.surface_get_material(0) as ShaderMaterial
			var v: int = mini(a.index, (MarineMesh.FILES[kind] as Array).size() - 1)
			assert_eq(
				mat.get_shader_parameter(&"pattern"), MarineMesh.pattern(kind, v), String(a.name)
			)


## #115: the swim shader writes its own fog, so every swim material must get the haze: a share of
## the weather's for the animals, all of it for the fish, and all of it in Learn's thick fog.
func test_haze_reaches_every_material() -> void:
	var ml: MarineLife = _ml()
	var keep: Weather = Weather.main
	var w := Weather.new()
	w.environment = Environment.new()
	w.environment.fog_enabled = true
	w.environment.fog_density = 0.002
	Weather.main = w
	ml._update_haze()
	assert_gt(ml._mats.size(), 7, "a material per species, two for the orcas")
	for m: ShaderMaterial in ml._mats:
		var d: float = m.get_shader_parameter(&"haze_density")
		assert_almost_eq(d, 0.002 * MarineLife.HAZE_SHARE, 1e-6, "thinned haze")
	for m: ShaderMaterial in ml.fish._mats:
		assert_almost_eq(float(m.get_shader_parameter(&"haze_density")), 0.002, 1e-6, "fish")
	w.fog_overlay = 1.0
	ml._update_haze()
	assert_almost_eq(
		float(ml._mats[0].get_shader_parameter(&"haze_density")), 0.002, 1e-6, "thick fog hides"
	)
	Weather.main = keep
	w.free()


## The drawn colour (pattern x vertex colour) and area of every triangle: [luminance, area,
## centre, normal].
func _surface(kind: MarineMesh.Kind, far: bool) -> Array[Array]:
	var mesh: ArrayMesh = MarineMesh.build_far(kind) if far else MarineMesh.build(kind)
	var img: Image = MarineMesh.pattern(kind).get_image()
	if img.is_compressed():
		img.decompress()
	var arr: Array = mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var out: Array[Array] = []
	for t: int in idx.size() / 3:
		var a: int = idx[t * 3]
		var b: int = idx[t * 3 + 1]
		var c: int = idx[t * 3 + 2]
		# Four equal parts, so that a marking inside a large triangle counts.
		for w: Vector3 in [Vector3(4, 1, 1), Vector3(1, 4, 1), Vector3(1, 1, 4), Vector3(2, 2, 2)]:
			var k: Vector3 = w / 6.0
			var uv: Vector2 = uvs[a] * k.x + uvs[b] * k.y + uvs[c] * k.z
			var px := Vector2i(uv * Vector2(img.get_size()))
			px = px.clamp(Vector2i.ZERO, img.get_size() - Vector2i.ONE)
			var lum: float = img.get_pixelv(px).srgb_to_linear().get_luminance()
			var area: float = (vs[b] - vs[a]).cross(vs[c] - vs[a]).length() / 8.0
			out.append([lum, area, vs[a] * k.x + vs[b] * k.y + vs[c] * k.z, ns[a]])
	return out


## The orca is black and white in its real places, near and far: white on at least 15% of its
## surface, black on at least 40%. The humpback's flukes are white underneath and dark on top,
## and the reef shark's dorsal fin has a black tip.
func test_colour_patterns() -> void:
	for far: bool in [false, true]:
		var white: float = 0.0
		var black: float = 0.0
		var total: float = 0.0
		for s: Array in _surface(MarineMesh.Kind.ORCA, far):
			total += s[1]
			if s[0] > 0.7:
				white += s[1]
			elif s[0] < 0.1:
				black += s[1]
		gut.p("orca far=%s: %.2f white, %.2f black" % [far, white / total, black / total])
		assert_gte(white / total, 0.15, "white")
		assert_gte(black / total, 0.4, "black")
		var length: float = float(MarineMesh.LENGTH_M[MarineMesh.Kind.HUMPBACK])
		var under := Vector2.ZERO  # light area, all
		var top := Vector2.ZERO
		for s: Array in _surface(MarineMesh.Kind.HUMPBACK, far):
			if (s[2] as Vector3).z < length * 0.46 or absf((s[2] as Vector3).x) < 0.5:
				continue
			var light: float = s[1] if s[0] > 0.6 else 0.0
			if (s[3] as Vector3).y < -0.5:
				under += Vector2(light, s[1])
			elif (s[3] as Vector3).y > 0.5:
				top += Vector2(light, s[1])
		assert_gt(under.x, under.y * 0.5, "white fluke undersides")
		assert_lt(top.x, top.y * 0.1, "dark fluke tops")
		var tip_dark: bool = true
		var tips: int = 0
		for s: Array in _surface(MarineMesh.Kind.SHARK, far):
			var at: Vector3 = s[2]
			if at.y > 0.28 and absf(at.z) < 0.3:
				tips += 1
				tip_dark = tip_dark and s[0] < 0.1
		assert_gt(tips, 0, "a dorsal fin tip")
		assert_true(tip_dark, "the reef shark's black fin tip")


## An orca's blow is a small short puff, a humpback's a taller column; at most 150 particles a
## blow; the blow drifts with the wind it is given.
func test_blow_shapes() -> void:
	assert_lt(MarineFx.blow_rise_m(&"orca"), MarineFx.blow_rise_m(&"humpback"))
	assert_between(MarineFx.blow_rise_m(&"humpback"), 3.0, 5.0, "a 3-5 m column")
	assert_between(MarineFx.blow_rise_m(&"orca"), 1.0, 2.0, "a 1-2 m puff")
	assert_lte(MarineFx.blow_particles(&"humpback"), MarineFx.BLOW_MAX)
	var fx := MarineFx.new()
	fx.sounds = false
	add_child_autofree(fx)
	var wind := Vector2(4.0, -2.0)
	fx.blow(Vector3.ZERO, wind, &"humpback")
	var used: float = 0.0
	for e: Node in fx.get_children():
		var gp := e as GPUParticles3D
		if gp == null or gp.amount_ratio <= 0.0 or gp.process_material == null:
			continue
		var pm := gp.process_material as ParticleProcessMaterial
		if pm.gravity.length() > 0.0 and pm.gravity.y == 0.0:
			used += gp.amount * gp.amount_ratio
			assert_almost_eq(
				pm.gravity, Vector3(4.0, 0.0, -2.0) * MarineFx.BLOW_WIND_CARRY, Vector3.ONE * 1e-4
			)
	assert_almost_eq(used, float(MarineFx.blow_particles(&"humpback")), 0.5, "particles used")
	assert_lte(used, 150.0)
