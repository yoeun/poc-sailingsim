@tool
extends Node3D
## Procedural low poly atoll: a ring reef around a lagoon, palm-covered motus (islets) on the
## ring, a deep pass into the lagoon marked with lateral buoys (red right returning), a lighthouse
## beside the pass, patch reefs, a mooring field and three practice marks in the lagoon.
##
## Units are meters, water level is y = 0, the lagoon is centered on this node.
## The pass faces `pass_angle_deg` (0 = +X).

const LP := preload("res://scripts/island/lowpoly.gd")
const FLORA := preload("res://scripts/island/flora.gd")

@export var atoll_seed: int = 3:
	set(v):
		atoll_seed = v
		_queue_build()
## Radius of the reef ring in meters.
@export_range(120.0, 600.0) var radius: float = 240.0:
	set(v):
		radius = v
		_queue_build()
@export_range(0.0, 360.0) var pass_angle_deg: float = 0.0:
	set(v):
		pass_angle_deg = v
		_queue_build()
@export_range(3.0, 20.0) var lagoon_depth: float = 9.0:
	set(v):
		lagoon_depth = v
		_queue_build()
@export var with_collision := true

const PASS_HALF := 14.0      ## half width of the full-depth part of the pass (m)
const PASS_DEPTH := 6.5
const REEF_IN := 26.0        ## reef flat width on the lagoon side of the ring line
const REEF_OUT := 10.0       ## reef flat width on the ocean side
const LIGHT_ARC := 95.0      ## lighthouse distance from the pass, along the ring (m)

const C_SAND := Color(0.97, 0.94, 0.85)
const C_LAGOON := Color(0.92, 0.88, 0.74)
const C_REEF_SAND := Color(0.80, 0.74, 0.58)
const REEF_TINTS := [Color(0.55, 0.42, 0.32), Color(0.46, 0.44, 0.28), Color(0.66, 0.48, 0.46),
	Color(0.50, 0.38, 0.48), Color(0.72, 0.58, 0.36)]
const C_RUBBLE := Color(0.56, 0.55, 0.50)
const C_DEEP := Color(0.30, 0.36, 0.42)
const C_GRASS := Color(0.40, 0.70, 0.24)
const C_JUNGLE := Color(0.17, 0.47, 0.20)
const C_WHITE := Color(0.96, 0.95, 0.91)
const C_RED := Color(0.82, 0.18, 0.16)
const C_GREEN := Color(0.10, 0.55, 0.25)
const C_YELLOW := Color(0.98, 0.80, 0.15)
const C_METAL := Color(0.24, 0.25, 0.27)

var _shape := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _motu := FastNoiseLite.new()
var _patches: Array[Vector3] = []   # x, radius, z
var _build_queued := false

var pass_dir := Vector3.RIGHT           ## out to sea through the pass
var lighthouse := Vector3.ZERO
var moorings: Array[Vector3] = []       ## mooring ball positions (y = 0)
var anchorage := Vector3.ZERO           ## sandy bottom, clear of coral, about lagoon_depth deep
var practice_marks: Array[Vector3] = [] ## yellow marks for tack/jibe/crew-overboard drills
var markers: Array[Dictionary] = []     ## {"pos": Vector3, "kind": "red"|"green"|"safe"}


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

func ring_radius(theta: float) -> float:
	return radius * (1.0 + 0.05 * _shape.get_noise_2d(cos(theta) * 40.0, sin(theta) * 40.0))


func height_at(x: float, z: float) -> float:
	return _height(Vector2(x, z))


func _pass_arc(theta: float) -> float:
	return wrapf(theta - deg_to_rad(pass_angle_deg), -PI, PI) * ring_radius(theta)


func _height(p: Vector2) -> float:
	var th := atan2(p.y, p.x)
	var rr := ring_radius(th)
	var d := p.length() - rr
	var n := _detail.get_noise_2d(p.x * 0.15, p.y * 0.15)
	var h: float
	if d > REEF_OUT:
		h = maxf(-1.0 - (d - REEF_OUT) * 1.1, -40.0)
	elif d > -REEF_IN:
		h = -1.0 + n * 0.35 - maxf(d - 4.0, 0.0) * 0.05
	else:
		h = lerpf(-0.9, -lagoon_depth, smoothstep(-REEF_IN, -REEF_IN - 30.0, d)) + n * 0.6
	# Motus: sandy islets sitting on the reef flat.
	var arc := _pass_arc(th)
	var m := smoothstep(-0.12, 0.18, _motu.get_noise_2d(cos(th) * 60.0, sin(th) * 60.0))
	m *= smoothstep(40.0, 75.0, absf(arc))
	m = maxf(m, exp(-pow((arc - LIGHT_ARC) / 30.0, 2.0)))  # the lighthouse motu
	var b := clampf(1.0 - absf(d + 9.0) / 13.0, 0.0, 1.0)
	b = b * b * (3.0 - 2.0 * b)
	h = lerpf(h, 1.9 + n * 0.5, b * m)
	# The pass: deep water through the reef.
	var c := smoothstep(PASS_HALF + 12.0, PASS_HALF, absf(arc)) * smoothstep(-REEF_IN - 40.0, -REEF_IN, d)
	h = lerpf(h, minf(h, -PASS_DEPTH + n * 0.4), c)
	# Patch reefs in the lagoon.
	for pr in _patches:
		var dist := Vector2(p.x - pr.x, p.y - pr.z).length() / pr.y
		if dist < 1.6:
			h = maxf(h, -0.9 - dist * dist * 3.0 + n * 0.3)
	return h


# ---------------------------------------------------------------- build

func build() -> void:
	for c in get_children():
		if c.has_meta("generated"):
			c.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = atoll_seed
	_shape.seed = atoll_seed
	_shape.frequency = 0.03
	_detail.seed = atoll_seed + 11
	_detail.frequency = 0.05
	_motu.seed = atoll_seed + 23
	_motu.frequency = 0.035
	var pa := deg_to_rad(pass_angle_deg)
	pass_dir = Vector3(cos(pa), 0, sin(pa))
	var side := pass_dir.cross(Vector3.UP)  # +side = green side when entering

	# Lagoon layout: mooring field and practice triangle on one side of the pass approach,
	# patch reefs scattered elsewhere.
	var lagoon_r := radius - REEF_IN - 30.0
	var mf := pass_dir * (lagoon_r - 50.0) + side * 55.0
	moorings.clear()
	for i in 3:
		for j in 3:
			moorings.append(mf + pass_dir * (i - 1) * 28.0 + side * (j - 1) * 28.0 + side * (i % 2) * 14.0)
	var pc := pass_dir * lagoon_r * 0.25 - side * lagoon_r * 0.25
	practice_marks.clear()
	for k in 3:
		var a := TAU * k / 3.0 + 0.3
		practice_marks.append(pc + Vector3(cos(a), 0, sin(a)) * 70.0)
	anchorage = -pass_dir * lagoon_r * 0.35 + side * lagoon_r * 0.35
	_patches.clear()
	var tries := 0
	while _patches.size() < 10 and tries < 400:
		tries += 1
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * (lagoon_r - 25.0)
		var q := Vector3(cos(a) * r, 0, sin(a) * r)
		var ok := q.distance_to(mf) > 75.0 and q.distance_to(pc) > 95.0 and q.distance_to(anchorage) > 70.0
		# keep the channel from the pass to the moorings clear
		var along := q.dot(pass_dir)
		if along > 0.0 and absf(q.dot(side)) < 40.0:
			ok = false
		for pr in _patches:
			if Vector2(q.x - pr.x, q.z - pr.z).length() < 45.0:
				ok = false
		if ok:
			_patches.append(Vector3(q.x, rng.randf_range(9.0, 18.0), q.z))

	var solid := StandardMaterial3D.new()
	solid.vertex_color_use_as_albedo = true
	solid.vertex_color_is_srgb = true
	solid.roughness = 0.92
	var leaves := solid.duplicate() as StandardMaterial3D
	leaves.cull_mode = BaseMaterial3D.CULL_DISABLED

	var terrain := _add_mesh("Terrain", _build_terrain(rng), solid)
	var trunks := _st()
	var fronds := _st()
	var props := _st()
	var coral := _st()
	_build_vegetation(rng, trunks, fronds, props)
	_build_corals(rng, coral)
	_build_lighthouse(rng, props)
	_build_nav_aids(rng, props)
	_add_mesh("Trunks", trunks.commit(), solid)
	_add_mesh("Fronds", fronds.commit(), leaves)
	_add_mesh("Props", props.commit(), solid)
	_add_mesh("Corals", coral.commit(), solid)
	var surf_mat := solid.duplicate() as StandardMaterial3D
	surf_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	surf_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var surf := _add_mesh("Surf", _build_surf(rng), surf_mat)
	surf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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


## Sloop on a mooring, plus camera views for the preview scenes (local space).
func get_preview_info() -> Dictionary:
	var side := pass_dir.cross(Vector3.UP)
	var m0 := moorings[4]
	var moored := Transform3D(Basis.looking_at(pass_dir, Vector3.UP), m0 - pass_dir * 6.0)
	var pass_mouth := pass_dir * (radius + 40.0)
	var reef_spot := Vector3(cos(deg_to_rad(pass_angle_deg) + 0.9), 0, sin(deg_to_rad(pass_angle_deg) + 0.9)) * radius
	return {
		"berths": [moored],
		"views": {
			"aerial": [pass_dir * radius * 1.7 - side * radius * 0.9 + Vector3.UP * radius * 0.75, Vector3.ZERO, 55.0],
			"topdown": [Vector3(0, radius * 2.4, radius * 0.5), Vector3.ZERO, 50.0],
			"pass": [pass_mouth + pass_dir * 70.0 - side * 10.0 + Vector3.UP * 9.0, pass_dir * (radius - 40.0), 55.0],
			"reef": [reef_spot * 1.1 + Vector3.UP * 16.0, reef_spot * 0.98 + side * 20.0, 60.0],
			"moorings": [m0 + pass_dir * 45.0 + side * 60.0 + Vector3.UP * 14.0, m0, 55.0],
		},
	}


# ---------------------------------------------------------------- terrain

func _ring_list() -> Array:
	# [radius in m, segments]. Fine rings across the reef, coarse in the lagoon and the deep.
	var rings := []
	for r: float in [25.0, 55.0]:
		rings.append([r, 24])
	for r: float in [85.0, 115.0]:
		rings.append([r, 48])
	for r: float in [140.0, 160.0, 176.0]:
		rings.append([r, 96])
	var r0 := radius - REEF_IN - 40.0
	var r := minf(r0 - 18.0, 190.0)
	if r > 176.0:
		rings.append([r, 192])
	var x := r0
	while x < radius + REEF_OUT + 14.0:
		rings.append([x, 384])
		x += 4.0
	for dx: float in [8.0, 16.0, 28.0, 45.0, 70.0, 100.0, 140.0]:
		rings.append([radius + REEF_OUT + 14.0 + dx, 384])
	return rings


func _build_terrain(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := _st()
	var spec := _ring_list()
	var rings: Array[PackedVector3Array] = []
	for ri in spec.size():
		var base_r: float = spec[ri][0]
		var n: int = spec[ri][1]
		var prev_r: float = 0.0 if ri == 0 else spec[ri - 1][0]
		var jit := 0.0 if ri == spec.size() - 1 else 1.0
		var ring := PackedVector3Array()
		for j in n:
			var th := TAU * (j + rng.randf_range(-0.3, 0.3) * jit) / n
			var scale := ring_radius(th) / radius
			var rr := (base_r + rng.randf_range(-0.3, 0.3) * (base_r - prev_r) * jit) * scale
			var x := cos(th) * rr
			var z := sin(th) * rr
			ring.append(Vector3(x, _height(Vector2(x, z)), z))
		rings.append(ring)
	var center := Vector3(0, _height(Vector2.ZERO), 0)
	var r0 := rings[0]
	for j in r0.size():
		_ground_tri(st, rng, center, r0[j], r0[(j + 1) % r0.size()])
	for ri in range(rings.size() - 1):
		var A := rings[ri]
		var B := rings[ri + 1]
		var na := A.size()
		var nb := B.size()
		if na == nb:
			for j in na:
				var k := (j + 1) % na
				if (j + ri) % 2 == 0:
					_ground_tri(st, rng, A[j], B[j], B[k])
					_ground_tri(st, rng, A[j], B[k], A[k])
				else:
					_ground_tri(st, rng, A[j], B[j], A[k])
					_ground_tri(st, rng, A[k], B[j], B[k])
		else:
			for j in na:
				var a0 := A[j]
				var a1 := A[(j + 1) % na]
				var b0 := B[2 * j]
				var b1 := B[2 * j + 1]
				var b2 := B[(2 * j + 2) % nb]
				_ground_tri(st, rng, a0, b0, b1)
				_ground_tri(st, rng, a0, b1, a1)
				_ground_tri(st, rng, a1, b1, b2)
	return st.commit()


func _ground_tri(st: SurfaceTool, rng: RandomNumberGenerator, a: Vector3, b: Vector3, c: Vector3) -> void:
	var m := (a + b + c) / 3.0
	var y := m.y
	var d := Vector2(m.x, m.z).length() - ring_radius(atan2(m.z, m.x))
	var col: Color
	if y > 1.1 and rng.randf() < smoothstep(1.1, 1.6, y):
		col = LP.vary(C_GRASS.lerp(C_JUNGLE, rng.randf() * 0.5), rng, 0.04)
	elif y > 0.05:
		col = LP.vary(C_SAND, rng, 0.02)
	elif y > -1.6:
		if rng.randf() < 0.4:
			col = LP.vary(REEF_TINTS[rng.randi() % REEF_TINTS.size()], rng, 0.04)
		else:
			col = LP.vary(C_REEF_SAND, rng, 0.03)
	elif d < -REEF_IN or absf(_pass_arc(atan2(m.z, m.x))) < PASS_HALF + 6.0:
		col = LP.vary(C_LAGOON, rng, 0.03)
	elif y > -12.0:
		col = LP.vary(C_RUBBLE, rng, 0.05)
	else:
		col = LP.vary(C_DEEP, rng, 0.03)
	LP.tri(st, a, b, c, col, Vector3.UP)


# ---------------------------------------------------------------- dressing

func _random_ring_point(rng: RandomNumberGenerator, d_min: float, d_max: float) -> Vector3:
	var th := rng.randf() * TAU
	var r := ring_radius(th) + rng.randf_range(d_min, d_max)
	var p := Vector3(cos(th) * r, 0, sin(th) * r)
	p.y = _height(Vector2(p.x, p.z))
	return p


func _build_vegetation(rng: RandomNumberGenerator, trunks: SurfaceTool, fronds: SurfaceTool, props: SurfaceTool) -> void:
	var placed: Array[Vector3] = []
	var tries := 0
	while placed.size() < 170 and tries < 6000:
		tries += 1
		var p := _random_ring_point(rng, -22.0, 4.0)
		if p.y < 0.6 or p.distance_to(lighthouse_spot()) < 9.0:
			continue
		var ok := true
		for q in placed:
			if Vector2(p.x - q.x, p.z - q.z).length() < 3.2:
				ok = false
				break
		if not ok:
			continue
		placed.append(p)
		var out := Vector3(p.x, 0, p.z).normalized()
		var d := Vector2(p.x, p.z).length() - ring_radius(atan2(p.z, p.x))
		# lean toward whichever shore is closer
		FLORA.palm(trunks, fronds, rng, p, out if d > -9.0 else -out, rng.randf_range(0.1, 0.4))
	for i in 160:
		var p := _random_ring_point(rng, -20.0, 2.0)
		if p.y < 1.0 or p.distance_to(lighthouse_spot()) < 8.0:
			continue
		var sc := Vector3(rng.randf_range(0.8, 1.8), rng.randf_range(0.5, 1.0), rng.randf_range(0.8, 1.8))
		LP.blob(props, p + Vector3.UP * sc.y * 0.3, sc, C_JUNGLE.lerp(C_GRASS, rng.randf() * 0.6), rng, 0.25, 0.05)


func _build_corals(rng: RandomNumberGenerator, st: SurfaceTool) -> void:
	for i in 1400:
		var p := _random_ring_point(rng, -REEF_IN, REEF_OUT + 4.0)
		if p.y > -0.5 or p.y < -3.5:
			continue
		var size := rng.randf_range(0.7, 2.0)
		p.y = minf(p.y, -0.35 - size * 0.6)
		FLORA.coral(st, rng, p, size)
	for pr in _patches:
		for i in 26:
			var a := rng.randf() * TAU
			var r := sqrt(rng.randf()) * pr.y * 1.2
			var p := Vector3(pr.x + cos(a) * r, 0, pr.z + sin(a) * r)
			var size := rng.randf_range(0.6, 1.8)
			p.y = minf(_height(Vector2(p.x, p.z)), -0.3 - size * 0.6)
			FLORA.coral(st, rng, p, size)


func lighthouse_spot() -> Vector3:
	var th := deg_to_rad(pass_angle_deg) + LIGHT_ARC / radius
	var r := ring_radius(th) - 9.0
	var p := Vector3(cos(th) * r, 0, sin(th) * r)
	p.y = _height(Vector2(p.x, p.z))
	return p


func _build_lighthouse(rng: RandomNumberGenerator, st: SurfaceTool) -> void:
	lighthouse = lighthouse_spot()
	var p := lighthouse + Vector3.DOWN * 0.3
	var h := 15.0
	var bands := 5
	for i in bands:
		var t0 := float(i) / bands
		var t1 := float(i + 1) / bands
		LP.prism(st, p + Vector3.UP * h * t0, p + Vector3.UP * h * t1, lerpf(1.7, 1.05, t0), lerpf(1.7, 1.05, t1), 8,
			C_RED if i % 2 == 1 else C_WHITE, i == bands - 1)
	var top := p + Vector3.UP * h
	LP.prism(st, top, top + Vector3.UP * 0.2, 1.55, 1.55, 8, C_METAL)  # gallery deck
	for i in 8:
		var a := TAU * i / 8.0
		var q := top + Vector3(cos(a), 0, sin(a)) * 1.45
		LP.prism(st, q, q + Vector3.UP * 0.9, 0.03, 0.03, 4, C_METAL, false)
	LP.prism(st, top + Vector3.UP * 0.85, top + Vector3.UP * 0.92, 1.5, 1.5, 8, C_METAL, false)
	LP.prism(st, top + Vector3.UP * 0.2, top + Vector3.UP * 1.6, 0.8, 0.8, 8, Color(1.0, 0.92, 0.6))  # lantern
	LP.prism(st, top + Vector3.UP * 1.6, top + Vector3.UP * 2.5, 1.0, 0.05, 8, C_RED, true, true)
	# Keeper's hut.
	var out := Vector3(lighthouse.x, 0, lighthouse.z).normalized()
	var hb := Basis(-out, Vector3.UP, (-out).cross(Vector3.UP))
	var hut := lighthouse - out * 6.0
	hut.y = _height(Vector2(hut.x, hut.z))
	LP.box(st, Transform3D(hb, hut + Vector3.UP * 1.2), Vector3(3.5, 2.8, 4.5), C_WHITE)
	LP.box(st, Transform3D(hb, hut + Vector3(0, 0.95, 0) + hb.x * 1.76), Vector3(0.05, 1.9, 0.9), Color(0.25, 0.45, 0.65))
	for sgn: float in [-1.0, 1.0]:
		var rb := hb * Basis(Vector3.BACK, -sgn * deg_to_rad(28))
		LP.box(st, Transform3D(rb, hut + Vector3.UP * 3.15 + hb.x * sgn * 1.0), Vector3(2.4, 0.12, 5.1), C_RED)


## Lateral marks through the pass (red to starboard when entering from sea), a safe-water
## mark off the entrance, the mooring field and the practice marks.
func _build_nav_aids(rng: RandomNumberGenerator, st: SurfaceTool) -> void:
	var side := pass_dir.cross(Vector3.UP)
	markers.clear()
	for d: float in [30.0, 8.0, -16.0, -42.0]:
		var c := pass_dir * (radius + d)
		markers.append({"pos": c - side * (PASS_HALF + 2.0), "kind": "red"})
		markers.append({"pos": c + side * (PASS_HALF + 2.0), "kind": "green"})
	markers.append({"pos": pass_dir * (radius + 90.0), "kind": "safe"})
	for m in markers:
		var p: Vector3 = m.pos
		match m.kind:
			"red":  # nun: cone top
				LP.prism(st, p + Vector3.DOWN * 0.5, p + Vector3.UP * 0.5, 0.7, 0.7, 8, C_RED)
				LP.prism(st, p + Vector3.UP * 0.5, p + Vector3.UP * 2.6, 0.6, 0.05, 8, C_RED)
			"green":  # can: flat top
				LP.prism(st, p + Vector3.DOWN * 0.5, p + Vector3.UP * 0.5, 0.7, 0.7, 8, C_GREEN)
				LP.prism(st, p + Vector3.UP * 0.5, p + Vector3.UP * 2.2, 0.5, 0.5, 8, C_GREEN, true, false, C_GREEN.darkened(0.2))
			"safe":  # red and white vertical stripes, red ball topmark
				for i in 8:
					var a0 := TAU * i / 8.0
					var a1 := TAU * (i + 1) / 8.0
					var col := C_RED if i % 2 == 0 else C_WHITE
					for t: Array in [[0.0, 0.7], [0.7, 0.3]]:
						var y0 := -0.4 if t[0] == 0.0 else 2.2
						var r0: float = t[1]
						r0 = 0.75 if t[0] == 0.0 else 0.3
						var r1 := 0.6 if t[0] == 0.0 else 0.3
						var y1 := 2.2 if t[0] == 0.0 else 2.6
						LP.quad(st, p + Vector3(cos(a0) * r0, y0, sin(a0) * r0), p + Vector3(cos(a1) * r0, y0, sin(a1) * r0),
							p + Vector3(cos(a1) * r1, y1, sin(a1) * r1), p + Vector3(cos(a0) * r1, y1, sin(a0) * r1), col,
							Vector3(cos((a0 + a1) * 0.5), 0, sin((a0 + a1) * 0.5)))
				LP.blob(st, p + Vector3.UP * 2.95, Vector3.ONE * 0.35, C_RED, rng, 0.05, 0.0)
	for m in moorings:
		LP.blob(st, m, Vector3(0.5, 0.45, 0.5), C_WHITE, rng, 0.04, 0.0)
		LP.prism(st, m + Vector3.UP * 0.05, m + Vector3.UP * 0.2, 0.52, 0.48, 8, Color(0.15, 0.35, 0.75), false)
	for m in practice_marks:
		LP.prism(st, m + Vector3.DOWN * 0.3, m + Vector3.UP * 1.7, 0.8, 0.8, 8, C_YELLOW)


## Breaking waves along the ocean edge of the reef: a ragged white band just above the water.
func _build_surf(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := _st()
	var n := 720
	var inner := PackedVector3Array()
	var outer := PackedVector3Array()
	var live: Array[bool] = []
	for j in n:
		var th := TAU * j / n
		var rr := ring_radius(th) + REEF_OUT - 2.0 + rng.randf_range(-1.5, 1.5)
		var w := rng.randf_range(1.5, 4.5)
		var dir := Vector3(cos(th), 0, sin(th))
		inner.append(dir * (rr - w * 0.4) + Vector3.UP * 0.06)
		outer.append(dir * (rr + w * 0.6) + Vector3.UP * 0.1)
		live.append(absf(_pass_arc(th)) > PASS_HALF + 10.0 and rng.randf() < 0.85)
	for j in n:
		var k := (j + 1) % n
		if not (live[j] and live[k]):
			continue
		var col := Color(1, 1, 1, rng.randf_range(0.55, 0.85))
		LP.quad(st, inner[j], inner[k], outer[k], outer[j], col, Vector3.UP)
	return st.commit()
