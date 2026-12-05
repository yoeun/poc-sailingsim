@tool
extends Node3D
## Procedural low poly Pacific Northwest waters, in two styles:
## - SAN_JUANS: rocky fir-covered islands with golden meadows and madrones around a strait,
##   kelp beds, a lighthouse on a headland, day beacons on a rock, a mooring cove, a red barn.
## - INSIDE_PASSAGE: a deep fjord between steep forested walls with snowy peaks, waterfalls,
##   a tidewater glacier with floating ice at the head, lateral buoys at a narrows, an islet light.
##
## Units are meters, water level is y = 0, the region is centered on this node.

const LP := preload("res://scripts/island/lowpoly.gd")
const FLORA := preload("res://scripts/island/flora.gd")

enum Style { SAN_JUANS, INSIDE_PASSAGE }

@export var style: Style = Style.SAN_JUANS:
	set(v):
		style = v
		_queue_build()
@export var region_seed: int = 4:
	set(v):
		region_seed = v
		_queue_build()
@export_range(0, 12000) var tree_count: int = 4500:
	set(v):
		tree_count = v
		_queue_build()
@export var with_collision := true

const C_ROCK := Color(0.45, 0.44, 0.41)
const C_ROCK_DARK := Color(0.32, 0.31, 0.30)
const C_PEBBLE := Color(0.58, 0.52, 0.44)
const C_SEABED := Color(0.30, 0.33, 0.28)
const C_MEADOW := Color(0.64, 0.62, 0.38)
const C_FOREST_FLOOR := Color(0.22, 0.34, 0.18)
const C_SNOW := Color(0.94, 0.95, 0.97)
const C_ICE := Color(0.82, 0.91, 0.97)
const C_ICE_BLUE := Color(0.55, 0.76, 0.90)
const C_FIR := Color(0.12, 0.30, 0.17)
const C_WHITE := Color(0.95, 0.95, 0.92)
const C_RED := Color(0.78, 0.18, 0.15)
const C_GREEN := Color(0.10, 0.50, 0.25)
const C_METAL := Color(0.24, 0.25, 0.27)
const C_CEDAR := Color(0.55, 0.38, 0.25)

var size := Vector2(1600, 1200)
var cell := 10.0
var _fbm := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _build_queued := false
var _clear: Array[Vector3] = []  # x, radius, z: keep trees off buildings

# Features found while building, in local space.
var lighthouse := Vector3.ZERO
var cove := Vector3.ZERO
var moorings: Array[Vector3] = []
var anchorage := Vector3.ZERO
var glacier_face := Vector3.ZERO
var x_end := 0.0


func _ready() -> void:
	build()


func _queue_build() -> void:
	if not is_inside_tree() or _build_queued:
		return
	_build_queued = true
	_deferred_build.call_deferred()


func _deferred_build() -> void:
	_build_queued = false
	build()


# ---------------------------------------------------------------- shape

func height_at(x: float, z: float) -> float:
	return _sj_height(x, z) if style == Style.SAN_JUANS else _ip_height(x, z)


func _edge_fade(x: float, z: float, w: float) -> float:
	var d := minf(size.x * 0.5 - absf(x), size.y * 0.5 - absf(z))
	return smoothstep(0.0, w, d)


func _sj_height(x: float, z: float) -> float:
	var v := _fbm.get_noise_2d(x, z) + _detail.get_noise_2d(x, z) * 0.08 + 0.1
	# A strait winds through the middle so there is always room to sail.
	var zc := 120.0 * sin(x / 260.0)
	v -= 0.32 * exp(-pow((z - zc) / 150.0, 2.0))
	v = lerpf(-0.5, v, _edge_fade(x, z, 160.0))
	var h := 75.0 * pow(v, 0.75) if v > 0.0 else v * 110.0
	return clampf(h, -45.0, 90.0)


func _fjord_center(x: float) -> float:
	return 150.0 * sin(x / 420.0) + 60.0 * sin(x / 170.0 + 1.0)


func _fjord_half_width(x: float) -> float:
	var w := 190.0 + 60.0 * _detail.get_noise_1d(x * 0.4)
	# A narrows in the middle of the fjord.
	return w - 80.0 * exp(-pow((x + 150.0) / 120.0, 2.0))


func _ip_height(x: float, z: float) -> float:
	var d := absf(z - _fjord_center(x))
	var w := _fjord_half_width(x)
	var e := d - w  # > 0 on land
	var m01 := _fbm.get_noise_2d(x, z) * 0.5 + 0.5
	var bumps := _detail.get_noise_2d(x * 3.0, z * 3.0) * 10.0
	var h: float
	if e >= 0.0:
		# Forested slopes of about 35 degrees up to the ridgeline.
		var ceiling := 260.0 + 520.0 * m01
		h = minf(e * 0.7, ceiling) + bumps * minf(e / 40.0, 1.0) + 0.5
	else:
		h = -minf(-e * 1.1, 60.0) + bumps * 0.4
		if x > x_end:
			# The glacier fills the valley at the head, ending in an ice cliff at the water.
			h = 26.0 + (x - x_end) * 0.28 + bumps * 0.3
	return h


func _is_glacier(x: float, z: float, y: float) -> bool:
	return style == Style.INSIDE_PASSAGE and x > x_end - 14.0 and absf(z - _fjord_center(x)) < _fjord_half_width(x) + 2.0 \
		and y > -20.0


# ---------------------------------------------------------------- build

func build() -> void:
	for c in get_children():
		if c.has_meta("generated"):
			c.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = region_seed
	_fbm.seed = region_seed
	_fbm.fractal_type = FastNoiseLite.FRACTAL_FBM
	_fbm.fractal_octaves = 4
	_detail.seed = region_seed + 7
	if style == Style.SAN_JUANS:
		size = Vector2(1600, 1200)
		cell = 10.0
		_fbm.frequency = 0.0035
		_detail.frequency = 0.02
	else:
		size = Vector2(2600, 2000)
		cell = 13.0
		_fbm.frequency = 0.004
		_detail.frequency = 0.006
		x_end = size.x * 0.5 - 380.0

	var solid := StandardMaterial3D.new()
	solid.vertex_color_use_as_albedo = true
	solid.vertex_color_is_srgb = true
	solid.roughness = 0.95
	var terrain := _add_mesh("Terrain", _build_terrain(rng), solid)
	var trees := _st()
	var props := _st()
	_clear.clear()
	lighthouse = Vector3.ZERO
	if style == Style.SAN_JUANS:
		_build_san_juans_props(rng, props)
	else:
		_build_inside_passage_props(rng, props)
	_build_trees(rng, trees)
	_add_mesh("Trees", trees.commit(), solid)
	_add_mesh("Props", props.commit(), solid)
	if style == Style.INSIDE_PASSAGE:
		var fall_mat := solid.duplicate() as StandardMaterial3D
		fall_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fall_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var falls := _add_mesh("Waterfalls", _build_waterfalls(rng), fall_mat)
		falls.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in moorings.size():
		var mk := Marker3D.new()
		mk.name = "Mooring%d" % (i + 1)
		mk.position = moorings[i]
		_adopt(mk)
	var an := Marker3D.new()
	an.name = "Anchorage"
	an.position = anchorage
	_adopt(an)
	if with_collision:
		var body := StaticBody3D.new()
		body.name = "Collision"
		var cs := CollisionShape3D.new()
		cs.shape = terrain.mesh.create_trimesh_shape()
		body.add_child(cs)
		_adopt(body)


func _st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _adopt(n: Node) -> void:
	n.set_meta("generated", true)
	add_child(n)


func _add_mesh(n: String, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	mi.material_override = mat
	_adopt(mi)
	return mi


func get_preview_info() -> Dictionary:
	var views := {}
	var berths: Array = []
	if style == Style.SAN_JUANS:
		var to_cove := (cove - lighthouse)
		to_cove.y = 0.0
		views["aerial"] = [Vector3(-size.x * 0.55, 420, size.y * 0.55), Vector3(0, 0, 0), 55.0]
		views["strait"] = [Vector3(-size.x * 0.42, 6, 120.0 * sin(-size.x * 0.42 / 260.0)),
			Vector3(0, 10, 120.0 * sin(0.0)), 60.0]
		var sea := _seaward(lighthouse)
		views["lighthouse"] = [lighthouse + sea * 110.0 + sea.cross(Vector3.UP) * 40.0 + Vector3(0, 18 - lighthouse.y, 0), lighthouse + Vector3.UP * 5, 55.0]
		var out := _seaward(cove)
		views["cove"] = [cove - out * 10.0 + Vector3.UP * 60.0 + out.cross(Vector3.UP) * 90.0, cove, 55.0]
		if moorings.size() > 0:
			berths.append(Transform3D(Basis(Vector3.UP, 0.6), moorings[0] + Vector3(0, 0, 6)))
	else:
		var xs := -size.x * 0.45
		views["aerial"] = [Vector3(-size.x * 0.62, 700, 650), Vector3(200, 0, 0), 55.0]
		views["fjord"] = [Vector3(xs, 8, _fjord_center(xs)), Vector3(xs + 600, 60, _fjord_center(xs + 600)), 62.0]
		views["glacier"] = [glacier_face + Vector3(-260, 30, 60), glacier_face + Vector3(60, 25, 0), 58.0]
		views["narrows"] = [Vector3(-450, 25, _fjord_center(-450) + 40), Vector3(-150, 0, _fjord_center(-150)), 58.0]
		berths.append(Transform3D(Basis(Vector3.UP, 1.2), anchorage))
	return {"berths": berths, "views": views}


# ---------------------------------------------------------------- terrain

func _build_terrain(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := _st()
	var nx := int(size.x / cell)
	var nz := int(size.y / cell)
	var grid := PackedVector3Array()
	grid.resize((nx + 1) * (nz + 1))
	for i in nx + 1:
		for j in nz + 1:
			var jit := 0.0 if i == 0 or j == 0 or i == nx or j == nz else 0.35 * cell
			var x := -size.x * 0.5 + i * cell + rng.randf_range(-jit, jit)
			var z := -size.y * 0.5 + j * cell + rng.randf_range(-jit, jit)
			grid[i * (nz + 1) + j] = Vector3(x, height_at(x, z), z)
	for i in nx:
		for j in nz:
			var a := grid[i * (nz + 1) + j]
			var b := grid[(i + 1) * (nz + 1) + j]
			var c := grid[(i + 1) * (nz + 1) + j + 1]
			var d := grid[i * (nz + 1) + j + 1]
			if (i + j) % 2 == 0:
				_ground_tri(st, rng, a, b, c)
				_ground_tri(st, rng, a, c, d)
			else:
				_ground_tri(st, rng, a, b, d)
				_ground_tri(st, rng, b, c, d)
	return st.commit()


func _ground_tri(st: SurfaceTool, rng: RandomNumberGenerator, a: Vector3, b: Vector3, c: Vector3) -> void:
	var m := (a + b + c) / 3.0
	var ny := absf((b - a).cross(c - a).normalized().y)
	var col: Color
	if _is_glacier(m.x, m.z, m.y):
		col = LP.vary(C_ICE if rng.randf() < 0.75 else C_ICE_BLUE, rng, 0.03)
	elif m.y < -3.0:
		col = LP.vary(C_SEABED, rng, 0.03)
	elif m.y < 1.8:
		col = LP.vary(C_PEBBLE if ny > 0.85 else C_ROCK, rng, 0.04)
	elif style == Style.INSIDE_PASSAGE and m.y > 420.0 + _detail.get_noise_2d(m.x * 4.0, m.z * 4.0) * 60.0:
		col = LP.vary(C_SNOW if ny > 0.45 else C_ROCK_DARK, rng, 0.02)
	elif ny < 0.62 or (style == Style.INSIDE_PASSAGE and m.y > 330.0):
		col = LP.vary(C_ROCK, rng, 0.05)
	elif style == Style.SAN_JUANS and _meadow(m.x, m.z) and m.y < 70.0:
		col = LP.vary(C_MEADOW, rng, 0.04)
	else:
		col = LP.vary(C_FOREST_FLOOR, rng, 0.04)
	LP.tri(st, a, b, c, col, Vector3.UP)


## Direction (horizontal) from p toward the most open water.
func _seaward(p: Vector3) -> Vector3:
	var best := -1e9
	var dir := Vector3.RIGHT
	for k in 16:
		var a := TAU * k / 16.0
		var d := Vector3(cos(a), 0, sin(a))
		var depth := 0.0
		for f: float in [30.0, 60.0, 100.0, 150.0]:
			depth -= height_at(p.x + d.x * f, p.z + d.z * f)
		if depth > best:
			best = depth
			dir = d
	return dir


func _meadow(x: float, z: float) -> bool:
	return _detail.get_noise_2d(x * 0.35 + 900.0, z * 0.35) > 0.18


func _slope_ok(p: Vector3) -> bool:
	var e := 3.0
	var dx := height_at(p.x + e, p.z) - height_at(p.x - e, p.z)
	var dz := height_at(p.x, p.z + e) - height_at(p.x, p.z - e)
	return Vector2(dx, dz).length() / (2.0 * e) < 1.2


func _random_point(rng: RandomNumberGenerator, margin := 40.0) -> Vector3:
	var x := rng.randf_range(-size.x * 0.5 + margin, size.x * 0.5 - margin)
	var z := rng.randf_range(-size.y * 0.5 + margin, size.y * 0.5 - margin)
	return Vector3(x, height_at(x, z), z)


## How many of 8 directions hit land (h > 0) within `r` meters.
func _land_dirs(p: Vector3, r: float) -> int:
	var n := 0
	for k in 8:
		var a := TAU * k / 8.0
		for f: float in [0.35, 0.7, 1.0]:
			if height_at(p.x + cos(a) * r * f, p.z + sin(a) * r * f) > 0.0:
				n += 1
				break
	return n


# ---------------------------------------------------------------- trees

func _build_trees(rng: RandomNumberGenerator, st: SurfaceTool) -> void:
	var placed := 0
	var tries := 0
	var tree_line := 340.0 if style == Style.INSIDE_PASSAGE else 1000.0
	while placed < tree_count and tries < tree_count * 6:
		tries += 1
		var p := _random_point(rng, 15.0)
		if p.y < 2.5 or p.y > tree_line or _is_glacier(p.x, p.z, p.y) or not _slope_ok(p):
			continue
		if style == Style.SAN_JUANS and _meadow(p.x, p.z) and rng.randf() < 0.93:
			continue
		var blocked := false
		for k in _clear:
			if Vector2(p.x - k.x, p.z - k.z).length() < k.y:
				blocked = true
				break
		if blocked:
			continue
		var h := rng.randf_range(12.0, 26.0) * (1.0 - smoothstep(tree_line - 120.0, tree_line, p.y) * 0.5)
		var col := C_FIR.lerp(Color(0.18, 0.36, 0.20), rng.randf() * 0.6)
		FLORA.conifer(st, rng, p, h, col)
		placed += 1


# ---------------------------------------------------------------- San Juans dressing

func _build_san_juans_props(rng: RandomNumberGenerator, st: SurfaceTool) -> void:
	# Lighthouse on an exposed rocky headland.
	var best := -1
	for i in 1500:
		var p := _random_point(rng, 120.0)
		if p.y < 5.0 or p.y > 18.0 or not _slope_ok(p):
			continue
		var exposure := 8 - _land_dirs(p, 40.0)
		if exposure > best:
			best = exposure
			lighthouse = p
			if exposure >= 5:
				break
	_lighthouse_pnw(st, rng, lighthouse)
	_clear.append(Vector3(lighthouse.x, 30.0, lighthouse.z))
	# Mooring cove: water sheltered on most sides.
	best = -1
	for i in 1500:
		var p := _random_point(rng, 150.0)
		if p.y > -5.0 or p.y < -16.0:
			continue
		var shelter := _land_dirs(p, 140.0)
		if shelter > best:
			best = shelter
			cove = Vector3(p.x, 0, p.z)
			if shelter >= 6:
				break
	moorings.clear()
	for i in 6:
		var q := cove + Vector3(rng.randf_range(-45, 45), 0, rng.randf_range(-45, 45))
		var hq := height_at(q.x, q.z)
		if hq < -3.0 and hq > -20.0:
			moorings.append(Vector3(q.x, 0, q.z))
	for m in moorings:
		LP.blob(st, m, Vector3(0.5, 0.45, 0.5), C_WHITE, rng, 0.04, 0.0)
		LP.prism(st, m + Vector3.UP * 0.05, m + Vector3.UP * 0.2, 0.52, 0.48, 8, Color(0.15, 0.35, 0.75), false)
	anchorage = cove + Vector3(30, 0, -30)
	# Cabins on the cove shore.
	var cabins := 0
	for i in 600:
		if cabins >= 3:
			break
		var a := rng.randf() * TAU
		var p := cove + Vector3(cos(a), 0, sin(a)) * rng.randf_range(60.0, 140.0)
		p.y = height_at(p.x, p.z)
		if p.y < 3.0 or p.y > 14.0 or not _slope_ok(p):
			continue
		var face := (cove - p)
		face.y = 0.0
		_cabin(st, rng, p, face.normalized())
		cabins += 1
	# A red barn in a meadow.
	for i in 2000:
		var p := _random_point(rng, 100.0)
		if p.y > 6.0 and p.y < 40.0 and _meadow(p.x, p.z) and _slope_ok(p):
			_barn(st, rng, p)
			break
	# Rocks awash with day beacons (red triangle / green square), in the strait.
	var beacons := 0
	for i in 3000:
		if beacons >= 4:
			break
		var p := _random_point(rng, 100.0)
		if p.y > -1.5 or p.y < -5.0:
			continue
		var zc := 120.0 * sin(p.x / 260.0)
		var red := p.z > zc
		LP.blob(st, Vector3(p.x, -0.6, p.z), Vector3(3.0, 1.2, 2.5), C_ROCK_DARK, rng, 0.3, 0.04)
		_day_beacon(st, Vector3(p.x, 0, p.z), red)
		beacons += 1
	# Kelp beds off rocky shores.
	for i in 5000:
		var p := _random_point(rng, 30.0)
		if p.y > -2.0 or p.y < -9.0:
			continue
		var c := Color(0.42, 0.36, 0.16)
		for k in rng.randi_range(4, 9):
			var q := Vector3(p.x + rng.randf_range(-6, 6), 0.03, p.z + rng.randf_range(-6, 6))
			var r := rng.randf_range(0.4, 1.0)
			LP.tri(st, q + Vector3(r, 0, 0), q + Vector3(-r * 0.5, 0, r * 0.8), q + Vector3(-r * 0.5, 0, -r * 0.8),
				LP.vary(c, rng, 0.05), Vector3.UP)
	# Madrones leaning out over the water.
	var mad := 0
	for i in 6000:
		if mad >= 60:
			break
		var p := _random_point(rng, 40.0)
		if p.y < 3.0 or p.y > 12.0 or not _slope_ok(p):
			continue
		var g := Vector3(height_at(p.x - 8, p.z) - height_at(p.x + 8, p.z), 0, height_at(p.x, p.z - 8) - height_at(p.x, p.z + 8))
		if g.length() < 0.5:
			continue
		FLORA.madrone(st, rng, p, g.normalized())
		mad += 1


func _lighthouse_pnw(st: SurfaceTool, rng: RandomNumberGenerator, p: Vector3) -> void:
	var b := p + Vector3.DOWN * 0.5
	LP.prism(st, b, b + Vector3.UP * 11.0, 1.4, 1.1, 8, C_WHITE)
	var top := b + Vector3.UP * 11.0
	LP.prism(st, top, top + Vector3.UP * 0.2, 1.5, 1.5, 8, C_METAL)
	LP.prism(st, top + Vector3.UP * 0.2, top + Vector3.UP * 1.4, 0.8, 0.8, 8, Color(1.0, 0.92, 0.6))
	LP.prism(st, top + Vector3.UP * 1.4, top + Vector3.UP * 2.3, 1.0, 0.05, 8, C_RED, true, true)
	# Fog signal building with a red roof.
	var hb := Basis(Vector3.UP, rng.randf() * TAU)
	var hp := p + hb * Vector3(6.0, 0, 0)
	hp.y = height_at(hp.x, hp.z)
	LP.box(st, Transform3D(hb, hp + Vector3.UP * 1.0), Vector3(4.5, 3.0, 6.0), C_WHITE)
	for sgn: float in [-1.0, 1.0]:
		var rb := hb * Basis(Vector3.BACK, -sgn * deg_to_rad(30))
		LP.box(st, Transform3D(rb, hp + Vector3.UP * 3.25 + hb.x * sgn * 1.2), Vector3(2.9, 0.15, 6.4), C_RED)


func _cabin(st: SurfaceTool, rng: RandomNumberGenerator, p: Vector3, face: Vector3) -> void:
	_clear.append(Vector3(p.x, 9.0, p.z))
	var b := Basis(face, Vector3.UP, face.cross(Vector3.UP))
	var base := p + Vector3.UP * 0.3
	LP.box(st, Transform3D(b, base + Vector3.UP * 1.3), Vector3(5.0, 2.6, 6.0), LP.vary(C_CEDAR, rng, 0.05))
	LP.box(st, Transform3D(b, base + b * Vector3(2.51, 1.0, 0)), Vector3(0.04, 2.0, 0.9), Color(0.25, 0.22, 0.20))
	for z: float in [-1.8, 1.8]:
		LP.box(st, Transform3D(b, base + b * Vector3(2.51, 1.5, z)), Vector3(0.04, 0.8, 1.0), Color(0.85, 0.80, 0.55))
	var roof := Color(0.20, 0.32, 0.26)
	for sgn: float in [-1.0, 1.0]:
		var rb := b * Basis(Vector3.BACK, -sgn * deg_to_rad(32))
		LP.box(st, Transform3D(rb, base + Vector3.UP * 3.35 + b.x * sgn * 1.35), Vector3(3.3, 0.15, 6.6), roof)
	LP.box(st, Transform3D(b, base + b * Vector3(-1.5, 3.8, 1.8)), Vector3(0.6, 1.6, 0.6), C_ROCK)  # chimney


func _barn(st: SurfaceTool, rng: RandomNumberGenerator, p: Vector3) -> void:
	_clear.append(Vector3(p.x, 16.0, p.z))
	var b := Basis(Vector3.UP, rng.randf() * TAU)
	var base := p + Vector3.UP * 0.2
	var red := Color(0.62, 0.16, 0.12)
	LP.box(st, Transform3D(b, base + Vector3.UP * 2.5), Vector3(10.0, 5.0, 14.0), red)
	LP.box(st, Transform3D(b, base + b * Vector3(5.02, 1.8, 0)), Vector3(0.05, 3.6, 3.4), C_WHITE)
	LP.box(st, Transform3D(b, base + b * Vector3(5.04, 1.8, 0)), Vector3(0.05, 3.0, 2.8), red.darkened(0.2))
	for sgn: float in [-1.0, 1.0]:
		var rb := b * Basis(Vector3.BACK, -sgn * deg_to_rad(38))
		LP.box(st, Transform3D(rb, base + Vector3.UP * 7.0 + b.x * sgn * 2.6), Vector3(6.6, 0.2, 14.6), Color(0.35, 0.36, 0.38))


func _day_beacon(st: SurfaceTool, p: Vector3, red: bool) -> void:
	LP.prism(st, p + Vector3.DOWN * 1.5, p + Vector3.UP * 5.0, 0.18, 0.15, 6, Color(0.40, 0.33, 0.25))
	var t := p + Vector3.UP * 5.6
	var col := C_RED if red else C_GREEN
	if red:  # triangle daymark
		LP.tri(st, t + Vector3(-0.8, -0.6, 0.2), t + Vector3(0.8, -0.6, 0.2), t + Vector3(0, 0.8, 0.2), col, Vector3.BACK)
		LP.tri(st, t + Vector3(-0.8, -0.6, -0.2), t + Vector3(0.8, -0.6, -0.2), t + Vector3(0, 0.8, -0.2), col, Vector3.FORWARD)
	else:  # square daymark
		LP.box(st, Transform3D(Basis(), t), Vector3(1.3, 1.3, 0.1), col)


# ---------------------------------------------------------------- Inside Passage dressing

func _build_inside_passage_props(rng: RandomNumberGenerator, st: SurfaceTool) -> void:
	var gx := x_end + 15.0
	glacier_face = Vector3(gx, 0, _fjord_center(gx))
	# Brash ice and small bergs drifting off the glacier face.
	for i in 90:
		var x := gx - rng.randf_range(10.0, 420.0) * pow(rng.randf(), 1.5) - 10.0
		var w := _fjord_half_width(x)
		var z := _fjord_center(x) + rng.randf_range(-w, w) * 0.8
		if height_at(x, z) > -4.0:
			continue
		var s := rng.randf_range(0.8, 5.0) * (1.0 if rng.randf() < 0.85 else 2.0)
		LP.blob(st, Vector3(x, s * 0.1, z), Vector3(s, s * 0.5, s * 0.8), C_ICE.lerp(C_ICE_BLUE, rng.randf() * 0.5), rng, 0.3, 0.03)
	# Lateral buoys through the narrows: red to starboard heading up-fjord (+x).
	for x: float in [-260.0, -150.0, -40.0]:
		var w := _fjord_half_width(x)
		var c := _fjord_center(x)
		var dz := _fjord_center(x + 1.0) - c
		var side := Vector3(-dz, 0, 1.0).normalized()  # left of travel toward +x
		var rp := Vector3(x, 0, c) - side * (w - 45.0)
		var gp := Vector3(x, 0, c) + side * (w - 45.0)
		LP.prism(st, rp + Vector3.DOWN * 0.5, rp + Vector3.UP * 0.5, 0.7, 0.7, 8, C_RED)
		LP.prism(st, rp + Vector3.UP * 0.5, rp + Vector3.UP * 2.6, 0.6, 0.05, 8, C_RED)
		LP.prism(st, gp + Vector3.DOWN * 0.5, gp + Vector3.UP * 0.5, 0.7, 0.7, 8, C_GREEN)
		LP.prism(st, gp + Vector3.UP * 0.5, gp + Vector3.UP * 2.2, 0.5, 0.5, 8, C_GREEN)
	# Light station on the highest islet, else on the shore near the entrance.
	var best := -1000.0
	for i in 3000:
		var x := rng.randf_range(-size.x * 0.45, x_end - 200.0)
		var z := _fjord_center(x) + rng.randf_range(-1, 1) * _fjord_half_width(x) * 0.6
		var h := height_at(x, z)
		if h > 2.0 and h < 30.0 and h > best:
			best = h
			lighthouse = Vector3(x, h, z)
	if best < -999.0:
		var x := -size.x * 0.4
		var z := _fjord_center(x) + _fjord_half_width(x) + 20.0
		lighthouse = Vector3(x, height_at(x, z), z)
	_clear.append(Vector3(lighthouse.x, 18.0, lighthouse.z))
	var lb := Basis(Vector3.UP, 0.3)
	LP.box(st, Transform3D(lb, lighthouse + Vector3.UP * 1.5), Vector3(7.0, 3.5, 7.0), C_WHITE)
	LP.box(st, Transform3D(lb, lighthouse + Vector3.UP * 5.5), Vector3(2.4, 5.0, 2.4), C_WHITE)
	LP.prism(st, lighthouse + Vector3.UP * 8.0, lighthouse + Vector3.UP * 9.2, 0.9, 0.9, 8, Color(1.0, 0.92, 0.6))
	LP.prism(st, lighthouse + Vector3.UP * 9.2, lighthouse + Vector3.UP * 10.0, 1.1, 0.05, 8, C_RED, true, true)
	for sgn: float in [-1.0, 1.0]:
		var rb := lb * Basis(Vector3.BACK, -sgn * deg_to_rad(28))
		LP.box(st, Transform3D(rb, lighthouse + Vector3.UP * 3.9 + lb.x * sgn * 1.7), Vector3(4.0, 0.15, 7.4), C_RED)
	# Anchorage in a bight, clear of the channel.
	var ax := -size.x * 0.3
	anchorage = Vector3(ax, 0, _fjord_center(ax) + _fjord_half_width(ax) * 0.55)
	# A cabin above the anchorage.
	var cp := anchorage + Vector3(0, 0, 70)
	for i in 40:
		cp.y = height_at(cp.x, cp.z)
		if cp.y > 3.0:
			break
		cp.z += 6.0
	_cabin(st, rng, cp + Vector3(0, 0, 8), Vector3(0, 0, -1))


func _build_waterfalls(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := _st()
	for i in 7:
		var x := rng.randf_range(-size.x * 0.4, x_end - 100.0)
		var sgn := 1.0 if rng.randf() < 0.5 else -1.0
		var c := _fjord_center(x)
		# Walk from the water up the wall until the cliff is high enough.
		var z := c
		var pts := PackedVector3Array()
		for k in 200:
			var h := height_at(x, z)
			if h > 0.0:
				pts.append(Vector3(x, h + 0.8, z))
			if h > 230.0:
				break
			z += sgn * 3.0
		for k in range(pts.size() - 1):
			var w := 2.5 + k * 0.02
			var col := Color(0.92, 0.96, 1.0) if k % 3 != 0 else Color(0.80, 0.88, 0.95)
			LP.quad(st, pts[k] + Vector3(-w, 0, 0), pts[k] + Vector3(w, 0, 0), pts[k + 1] + Vector3(w, 0, 0),
				pts[k + 1] + Vector3(-w, 0, 0), col, Vector3(0, 0, -sgn))
	return st.commit()
