@tool
extends Node3D
## Procedural low poly tropical island: white sand beach, a dock with a T-head a 32 ft sloop
## can lie alongside, a dock house on stilts, and palm trees.
##
## Units are meters, water level is y = 0, the island is centered on this node.
## Everything is generated in _ready (and again in the editor when an export changes), so the
## scene file stays tiny. Change `island_seed` for a different island with the same layout.

const LP := preload("res://scripts/island/lowpoly.gd")
const FLORA := preload("res://scripts/island/flora.gd")

@export var island_seed: int = 7:
	set(v):
		island_seed = v
		_queue_build()
## Radius of the shoreline in meters (the shape wobbles around it).
@export_range(15.0, 200.0) var radius: float = 70.0:
	set(v):
		radius = v
		_queue_build()
## Compass direction the dock points out to sea (0 = +X, 90 = +Z).
@export_range(0.0, 360.0) var dock_angle_deg: float = 0.0:
	set(v):
		dock_angle_deg = v
		_queue_build()
@export_range(0.0, 40.0) var peak_height: float = 14.0:
	set(v):
		peak_height = v
		_queue_build()
@export_range(0, 120) var palm_count: int = 48:
	set(v):
		palm_count = v
		_queue_build()
## Off: no dock, buildings or berth, just a wild island (a cay or a high island).
@export var inhabited := true:
	set(v):
		inhabited = v
		_queue_build()
## Off: only the dock and the dock house (a quiet one-dock island).
@export var village := true:
	set(v):
		village = v
		_queue_build()
@export var with_collision := true

const DECK_Y := 1.3        ## dock deck height above water
const PIER_W := 2.4        ## walkway width
const HEAD_LEN := 16.0     ## T-head length along the shore (a 32 ft sloop is 9.75 m)
const HEAD_D := 3.6        ## T-head depth
const DOCK_S0 := 0.86      ## pier starts here (fraction of shore radius)
const DOCK_S1 := 1.30      ## T-head starts here (about 3.8 m of water)
const HOUSE_S := 0.78
const HOUSE_SIDE := 9.0    ## house offset from the pier, along the shore

# Seabed profile, past the shoreline (s = distance / shore radius).
const SEA_S := [1.0, 1.06, 1.15, 1.3, 1.5, 1.8, 2.4]
const SEA_H := [0.0, -0.8, -1.8, -3.8, -6.0, -10.0, -16.0]
# Terrain rings: [s, segments]. The inner rings use half the segments.
const RINGS_CORE := [0.12, 0.24]
const RINGS_INNER := [0.34, 0.43, 0.51]
const RINGS_OUTER := [0.59, 0.65, 0.71, 0.76, 0.81, 0.855, 0.895, 0.93, 0.96, 0.985, 1.01, 1.04,
	1.08, 1.13, 1.19, 1.27, 1.37, 1.5, 1.66, 1.86, 2.1, 2.4]
var seg_core := 24
var seg_inner := 48
var seg_outer := 96

const C_SAND := Color(0.97, 0.94, 0.85)
const C_SAND_WET := Color(0.90, 0.85, 0.71)
const C_SEABED := Color(0.86, 0.80, 0.62)
const C_GRASS := Color(0.40, 0.70, 0.24)
const C_JUNGLE := Color(0.17, 0.47, 0.20)
const C_ROCK := Color(0.52, 0.50, 0.46)
const C_WOOD := Color(0.69, 0.54, 0.37)
const C_WOOD_DARK := Color(0.42, 0.31, 0.21)
const C_ALGAE := Color(0.28, 0.30, 0.22)
const C_WALL := Color(0.45, 0.80, 0.74)
const C_TRIM := Color(0.96, 0.95, 0.91)
const C_ROOF := Color(0.76, 0.33, 0.24)
const C_SHUTTER := Color(0.97, 0.77, 0.27)
const C_GLASS := Color(0.12, 0.20, 0.26)
const C_METAL := Color(0.24, 0.25, 0.27)

var _shape := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _hill_center := Vector2.ZERO
var _hill2_center := Vector2.ZERO
var _build_queued := false
var _keepouts: Array[Vector3] = []   # x, radius, z
var _colliders: Array = []           # [Transform3D, size]

# Dock frame, in this node's local space. Filled by build().
var dock_dir := Vector3.RIGHT      ## points out to sea along the pier
var dock_side := Vector3.BACK      ## along the shore (T-head direction)
var dock_start := Vector3.ZERO     ## shore end of the pier, deck height
var dock_end := Vector3.ZERO       ## where the pier meets the T-head, deck height
var head_center := Vector3.ZERO
var house_center := Vector3.ZERO
var berth := Transform3D.IDENTITY  ## where a sloop lies alongside: y = 0, -Z = bow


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


## Dock layout for gameplay code and the preview.
func get_dock_info() -> Dictionary:
	return {
		"dir": dock_dir, "side": dock_side, "start": dock_start, "end": dock_end,
		"head_center": head_center, "house": house_center, "berth": berth,
	}


## Sloop placement and camera views for the preview scenes, in this node's local space.
func get_preview_info() -> Dictionary:
	var u := dock_dir
	var v := dock_side
	var rot := Basis(Vector3.UP, deg_to_rad(110))
	var views := {
		"topdown": [Vector3(0, 180, 70), Vector3(0, 0, 4), 50.0],
		"beach": [rot * (u * radius * 2.0) + Vector3.UP * 10, rot * (u * radius * 0.85) + Vector3.UP * 4, 50.0],
	}
	if inhabited:
		views["aerial"] = [head_center + u * 60 - v * 50 + Vector3.UP * 38, Vector3(0, 3, 0).lerp(head_center, 0.45), 55.0]
		views["approach"] = [head_center + u * 22 + v * 18 + Vector3.UP * 3.5, house_center + Vector3.UP * 3, 62.0]
		views["house"] = [dock_start + u * 7 - v * 3 + Vector3.UP * 2.6, house_center + Vector3.UP * 2.2, 62.0]
		views["village"] = [dock_start + u * 30 + v * 2 + Vector3.UP * 14, dock_start - u * 6 + Vector3.UP * 2, 60.0]
	return {"berths": [berth] if inhabited else [], "views": views}


# ---------------------------------------------------------------- shape

func radius_at(theta: float) -> float:
	return radius * (1.0 + 0.22 * _shape.get_noise_2d(cos(theta) * 50.0, sin(theta) * 50.0))


## Ground (or seabed) height at a local x, z.
func height_at(x: float, z: float) -> float:
	var th := atan2(z, x)
	var s := Vector2(x, z).length() / radius_at(th)
	return _height(s, Vector2(x, z))


func _height(s: float, p: Vector2) -> float:
	var h: float
	if s >= 1.0:
		h = _interp(SEA_S, SEA_H, s) + _detail.get_noise_2d(p.x, p.y) * 0.35 * clampf((s - 1.0) * 8.0, 0.0, 1.0)
	else:
		var beach := 1.1 * pow(clampf((1.0 - s) / 0.14, 0.0, 1.0), 0.8)
		var inland_w := smoothstep(0.86, 0.55, s)
		var d := p - _hill_center
		var hill := peak_height * exp(-d.length_squared() / pow(radius * 0.36, 2.0))
		var d2 := p - _hill2_center
		hill += peak_height * 0.55 * exp(-d2.length_squared() / pow(radius * 0.26, 2.0))
		var roll := (_detail.get_noise_2d(p.x * 0.6, p.y * 0.6) * 0.5 + 0.5) * 3.0
		h = beach + inland_w * (hill + roll) + _detail.get_noise_2d(p.x * 2.0, p.y * 2.0) * 0.15
		# Keep the ground under the pier below the deck.
		var dp := _dist_to_pier(Vector3(p.x, 0.0, p.y))
		h = minf(h, lerpf(0.75, h, smoothstep(2.0, 5.0, dp)))
	return h


static func _interp(xs: Array, ys: Array, x: float) -> float:
	for i in range(1, xs.size()):
		if x <= xs[i]:
			var t: float = (x - xs[i - 1]) / (xs[i] - xs[i - 1])
			return lerpf(ys[i - 1], ys[i], t)
	return ys[ys.size() - 1]


func _dist_to_pier(p: Vector3) -> float:
	var a := Vector2(dock_start.x, dock_start.z)
	var b := Vector2(dock_end.x, dock_end.z)
	var q := Vector2(p.x, p.z)
	var ab := b - a
	var t := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
	return q.distance_to(a + ab * t)


# ---------------------------------------------------------------- build

func build() -> void:
	for c in get_children():
		if c.has_meta("generated"):
			c.free()

	_keepouts.clear()
	_colliders.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = island_seed
	_shape.seed = island_seed
	_shape.frequency = 0.025
	_detail.seed = island_seed + 101
	_detail.frequency = 0.05

	var a := deg_to_rad(dock_angle_deg)
	dock_dir = Vector3(cos(a), 0.0, sin(a))
	dock_side = dock_dir.cross(Vector3.UP)
	var rd := radius_at(a)
	dock_start = dock_dir * rd * DOCK_S0 + Vector3.UP * DECK_Y
	dock_end = dock_dir * rd * DOCK_S1 + Vector3.UP * DECK_Y
	head_center = dock_end + dock_dir * HEAD_D * 0.5
	house_center = dock_dir * rd * HOUSE_S + dock_side * HOUSE_SIDE
	if not inhabited:  # park the dock far away so nothing carves or clears around it
		dock_start = Vector3(1e5, DECK_Y, 1e5)
		dock_end = dock_start + dock_dir
		house_center = Vector3(1e5, 0, 1e5)
	var behind := -Vector2(dock_dir.x, dock_dir.z) * radius * 0.25
	_hill_center = behind + Vector2(dock_side.x, dock_side.z) * rng.randf_range(0.1, 0.3) * radius
	_hill2_center = behind * 0.3 - Vector2(dock_side.x, dock_side.z) * rng.randf_range(0.3, 0.45) * radius

	var solid := StandardMaterial3D.new()
	solid.vertex_color_use_as_albedo = true
	solid.vertex_color_is_srgb = true
	solid.roughness = 0.92
	var leaves := solid.duplicate() as StandardMaterial3D
	leaves.cull_mode = BaseMaterial3D.CULL_DISABLED

	var terrain := _add_mesh("Terrain", _build_terrain(rng), solid)
	if inhabited:
		_add_mesh("Dock", _build_dock(rng), solid)
		_add_mesh("Buildings", _build_buildings(rng), solid)
	var trunks := _st()
	var fronds := _st()
	var props := _st()
	_build_vegetation(rng, trunks, fronds, props)
	_add_mesh("Trunks", trunks.commit(), solid)
	_add_mesh("Fronds", fronds.commit(), leaves)
	_add_mesh("Props", props.commit(), solid)

	if not inhabited:
		berth = Transform3D.IDENTITY
		if with_collision:
			_build_collision(terrain.mesh)
		return
	var m := Marker3D.new()
	m.name = "Berth"
	berth = Transform3D(Basis.looking_at(dock_side, Vector3.UP),
		head_center + dock_dir * (HEAD_D * 0.5 + 0.4 + 1.65) - Vector3.UP * DECK_Y)
	m.transform = berth
	_adopt(m)

	if with_collision:
		_build_collision(terrain.mesh)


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


func _build_collision(terrain_mesh: Mesh) -> void:
	var body := StaticBody3D.new()
	body.name = "Collision"
	var ts := CollisionShape3D.new()
	ts.shape = terrain_mesh.create_trimesh_shape()
	body.add_child(ts)
	var basis := Basis(dock_dir, Vector3.UP, dock_side)
	var length := dock_start.distance_to(dock_end)
	for spec in [] if not inhabited else [
		[dock_start.lerp(dock_end, 0.5) + Vector3.DOWN * 0.15, Vector3(length, 0.3, PIER_W)],
		[head_center + Vector3.DOWN * 0.15, Vector3(HEAD_D, 0.3, HEAD_LEN)],
	]:
		_colliders.append([Transform3D(basis, spec[0]), spec[1]])
	for spec in _colliders:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = spec[1]
		cs.shape = bs
		cs.transform = spec[0]
		body.add_child(cs)
	_adopt(body)


# ---------------------------------------------------------------- terrain

func _build_terrain(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := _st()
	var rings: Array[PackedVector3Array] = []
	var all_s: Array = RINGS_CORE + RINGS_INNER + RINGS_OUTER
	var last := all_s.size() - 1
	for ri in all_s.size():
		var s: float = all_s[ri]
		var n := seg_core if ri < RINGS_CORE.size() else (seg_inner if ri < RINGS_CORE.size() + RINGS_INNER.size() else seg_outer)
		var prev_s: float = 0.0 if ri == 0 else all_s[ri - 1]
		var ring := PackedVector3Array()
		for j in n:
			var jit := 0.0 if ri == last else 1.0
			var th := TAU * (j + rng.randf_range(-0.3, 0.3) * jit) / n
			var ss := s + rng.randf_range(-0.3, 0.3) * (s - prev_s) * jit
			var r := radius_at(th) * ss
			var x := cos(th) * r
			var z := sin(th) * r
			ring.append(Vector3(x, _height(ss, Vector2(x, z)), z))
		rings.append(ring)

	var center := Vector3(0.0, _height(0.0, Vector2.ZERO), 0.0)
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
		else:  # nb == 2 * na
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


## Subclasses can force a ground color (alpha 0 = no override).
func _ground_override(_m: Vector3) -> Color:
	return Color(0, 0, 0, 0)


func _ground_tri(st: SurfaceTool, rng: RandomNumberGenerator, a: Vector3, b: Vector3, c: Vector3) -> void:
	var y := (a.y + b.y + c.y) / 3.0
	var ymax := maxf(a.y, maxf(b.y, c.y))
	var n := (b - a).cross(c - a).normalized()
	var col: Color
	if y < -2.0:
		col = LP.vary(C_SEABED, rng, 0.03)
	elif y < 0.12:
		col = LP.vary(C_SAND_WET, rng, 0.02)
	elif ymax < 1.25 or (y < 1.9 and rng.randf() > (y - 1.15) / 0.75):
		col = LP.vary(C_SAND, rng, 0.02)
	elif absf(n.y) < 0.72 and y > 4.0:
		col = LP.vary(C_ROCK, rng, 0.05)
	else:
		var t := smoothstep(2.0, 9.0, y)
		col = LP.vary(C_GRASS.lerp(C_JUNGLE, t), rng, 0.05)
	var oc := _ground_override((a + b + c) / 3.0)
	if oc.a > 0.0:
		col = LP.vary(oc, rng, 0.03)
	LP.tri(st, a, b, c, col, Vector3.UP)


# ---------------------------------------------------------------- dock

func _wood(rng: RandomNumberGenerator) -> Color:
	return LP.vary(C_WOOD, rng, 0.07)


func _build_dock(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := _st()
	var u := dock_dir
	var v := dock_side
	var basis := Basis(u, Vector3.UP, v)
	var length := dock_start.distance_to(dock_end)

	# Pier planks run across the walkway.
	var n := int(length / 0.32)
	for i in n:
		var c := dock_start + u * ((i + 0.5) * length / n) + Vector3.DOWN * 0.04
		c.y += rng.randf_range(-0.012, 0.012)
		var b := basis.rotated(Vector3.UP, rng.randf_range(-0.02, 0.02))
		LP.box(st, Transform3D(b, c), Vector3(length / n - 0.045, 0.08, PIER_W), _wood(rng))
	# T-head planks run out to sea.
	var m := int(HEAD_LEN / 0.32)
	for i in m:
		var c := head_center + v * (-HEAD_LEN * 0.5 + (i + 0.5) * HEAD_LEN / m) + Vector3.DOWN * 0.04
		c.y += rng.randf_range(-0.012, 0.012)
		LP.box(st, Transform3D(basis, c), Vector3(HEAD_D, 0.08, HEAD_LEN / m - 0.045), _wood(rng))
	# Stringers and bearers under the deck.
	for side: float in [-1.0, 1.0]:
		var c := dock_start.lerp(dock_end, 0.5) + v * side * (PIER_W * 0.5 - 0.25) + Vector3.DOWN * 0.2
		LP.box(st, Transform3D(basis, c), Vector3(length, 0.2, 0.16), C_WOOD_DARK)
	for k: float in [0.25, HEAD_D * 0.5, HEAD_D - 0.25]:
		var c := dock_end + u * k + Vector3.DOWN * 0.2
		LP.box(st, Transform3D(basis, c), Vector3(0.16, 0.2, HEAD_LEN), C_WOOD_DARK)
	# Edge boards (fascia) along the T-head's seaward face.
	LP.box(st, Transform3D(basis, head_center + u * (HEAD_D * 0.5 + 0.05) + Vector3.DOWN * 0.17),
		Vector3(0.08, 0.26, HEAD_LEN), C_WOOD_DARK)

	# Pilings.
	var t := 0.0
	while t <= length + 0.01:
		for side: float in [-1.0, 1.0]:
			var p := dock_start + u * t + v * side * (PIER_W * 0.5 + 0.1)
			_piling(st, p, DECK_Y - 0.05, false)
			if t > 0.01:
				LP.box(st, Transform3D(basis, dock_start + u * t + Vector3.DOWN * 0.42),
					Vector3(0.18, 0.18, PIER_W + 0.5), C_WOOD_DARK)
		t += 3.2
	var k := -HEAD_LEN * 0.5
	while k <= HEAD_LEN * 0.5 + 0.01:
		_piling(st, dock_end + u * (HEAD_D + 0.12) + v * k, DECK_Y + 0.85, true)
		if absf(k) > PIER_W:
			_piling(st, dock_end - u * 0.12 + v * k, DECK_Y - 0.05, false)
		k += HEAD_LEN / 5.0

	# Cleats on the seaward edge.
	for vv: float in [-6.4, -2.2, 2.2, 6.4]:
		var c := head_center + u * (HEAD_D * 0.5 - 0.3) + v * vv + Vector3.UP * 0.05
		LP.box(st, Transform3D(basis, c), Vector3(0.14, 0.1, 0.18), C_METAL)
		LP.box(st, Transform3D(basis, c + Vector3.UP * 0.1), Vector3(0.09, 0.06, 0.55), C_METAL)
	# Fenders hanging between the pilings.
	for vv: float in [-4.8, -1.6, 1.6, 4.8]:
		var c := head_center + u * (HEAD_D * 0.5 + 0.25) + v * vv
		LP.prism(st, c + Vector3.DOWN * 0.95, c + Vector3.DOWN * 0.3, 0.13, 0.13, 6, C_TRIM, true, true)
	# Swim ladder.
	var lp := head_center + u * (HEAD_D * 0.5 + 0.16) + v * 4.2
	for side: float in [-0.25, 0.25]:
		var c := lp + v * side + Vector3.DOWN * 1.1
		LP.box(st, Transform3D(basis, c), Vector3(0.05, 2.6, 0.05), C_METAL)
	for i in 6:
		LP.box(st, Transform3D(basis, lp + Vector3.DOWN * (0.3 + i * 0.32)), Vector3(0.05, 0.04, 0.5), C_METAL)
	# Lamp post on the T-head corner.
	var lamp := head_center + u * (HEAD_D * 0.5 - 0.35) - v * (HEAD_LEN * 0.5 - 0.35)
	LP.prism(st, lamp, lamp + Vector3.UP * 2.6, 0.07, 0.05, 6, C_METAL)
	LP.box(st, Transform3D(basis, lamp + Vector3.UP * 2.75), Vector3(0.3, 0.32, 0.3), Color(1.0, 0.88, 0.55))
	LP.box(st, Transform3D(basis, lamp + Vector3.UP * 2.95), Vector3(0.42, 0.08, 0.42), C_METAL)
	# Cargo waiting on the T-head's inner corner.
	var cargo := dock_end + u * 0.9 + v * (HEAD_LEN * 0.5 - 1.3)
	_crate(st, rng, cargo, basis)
	_crate(st, rng, cargo + v * -0.95 + u * 0.1, basis)
	_crate(st, rng, cargo + Vector3.UP * 0.8 + v * -0.45, basis)
	_barrel(st, rng, cargo + u * 1.2 + v * 0.1)
	_barrel(st, rng, cargo + u * 1.2 - v * 0.65)
	# A step down onto the beach.
	var g := height_at(dock_start.x, dock_start.z)
	if g < DECK_Y - 0.15:
		var c := dock_start - u * 0.45 + Vector3.DOWN * (DECK_Y - (g + DECK_Y) * 0.5) + Vector3.DOWN * 0.15
		LP.box(st, Transform3D(basis, c), Vector3(0.6, DECK_Y - g, PIER_W), _wood(rng))
	return st.commit()


func _piling(st: SurfaceTool, top_p: Vector3, top_y: float, capped: bool) -> void:
	var ground := height_at(top_p.x, top_p.z) - 0.8
	var p := Vector3(top_p.x, 0.0, top_p.z)
	var r := 0.17
	if ground < 0.2:
		LP.prism(st, p + Vector3.UP * ground, p + Vector3.UP * 0.2, r, r, 6, C_ALGAE, false)
		LP.prism(st, p + Vector3.UP * 0.2, p + Vector3.UP * top_y, r, r, 6, C_WOOD_DARK, true, false,
			C_TRIM if capped else Color(0, 0, 0, 0))
	else:
		LP.prism(st, p + Vector3.UP * ground, p + Vector3.UP * top_y, r, r, 6, C_WOOD_DARK)


func _crate(st: SurfaceTool, rng: RandomNumberGenerator, base: Vector3, basis: Basis) -> void:
	var b := basis.rotated(Vector3.UP, rng.randf_range(-0.2, 0.2))
	var col := LP.vary(Color(0.74, 0.58, 0.36), rng, 0.06)
	LP.box(st, Transform3D(b, base + Vector3.UP * 0.4), Vector3(0.8, 0.8, 0.8), col)
	LP.box(st, Transform3D(b, base + Vector3.UP * 0.4), Vector3(0.84, 0.12, 0.84), col.darkened(0.25))


func _barrel(st: SurfaceTool, rng: RandomNumberGenerator, base: Vector3) -> void:
	var col := LP.vary(Color(0.20, 0.42, 0.62), rng, 0.05)
	LP.prism(st, base, base + Vector3.UP * 0.95, 0.32, 0.32, 8, col)
	LP.prism(st, base + Vector3.UP * 0.2, base + Vector3.UP * 0.26, 0.335, 0.335, 8, C_METAL, false)
	LP.prism(st, base + Vector3.UP * 0.7, base + Vector3.UP * 0.76, 0.335, 0.335, 8, C_METAL, false)


# ---------------------------------------------------------------- buildings

## A spot along the shore: `side` meters along the beach from the pier (+ = dock_side),
## `s` = fraction of the shore radius. Returns [ground center, basis facing the sea].
func _site(side: float, s: float, yaw := 0.0) -> Array:
	var th := deg_to_rad(dock_angle_deg) + side / radius_at(deg_to_rad(dock_angle_deg))
	var out := Vector3(cos(th), 0.0, sin(th))
	var c := out * radius_at(th) * s
	c.y = height_at(c.x, c.z)
	var b := Basis(out, Vector3.UP, out.cross(Vector3.UP)).rotated(Vector3.UP, yaw)
	return [c, b]


func _keep_clear(c: Vector3, r: float) -> void:
	_keepouts.append(Vector3(c.x, r, c.z))


func _collide(c: Vector3, b: Basis, size: Vector3) -> void:
	_colliders.append([Transform3D(b, c), size])


func _lbox(st: SurfaceTool, X: Transform3D, pos: Vector3, size: Vector3, col: Color, rot := Vector3.ZERO) -> void:
	LP.box(st, X * Transform3D(Basis.from_euler(rot), pos), size, col)


func _ground_max(c: Vector3, b: Basis, hx: float, hz: float) -> Vector2:
	var gmax := -100.0
	var gmin := 100.0
	for lx: float in [-hx, 0.0, hx]:
		for lz: float in [-hz, 0.0, hz]:
			var w := c + b * Vector3(lx, 0, lz)
			var g := height_at(w.x, w.z)
			gmax = maxf(gmax, g)
			gmin = minf(gmin, g)
	return Vector2(gmin, gmax)


func _build_buildings(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := _st()
	var hb := Basis(dock_dir, Vector3.UP, dock_side)
	# Dock house, next to the pier.
	_house(st, rng, house_center, hb, {
		"hw": 2.7, "body_d": 4.4, "porch_d": 1.95,
		"wall": C_WALL, "roof": C_ROOF, "shutter": C_SHUTTER, "door": Color(0.55, 0.33, 0.22)})
	if not village:
		return st.commit()
	# Cargo shed on the other side of the pier.
	var site := _site(-13.0, 0.80)
	_shed(st, rng, site[0], site[1])
	# Beach bar with umbrellas.
	site = _site(23.0, 0.87)
	_beach_bar(st, rng, site[0], site[1])
	# Cottages.
	var cottages := [
		[34.0, 0.77, Color(0.96, 0.68, 0.66), Color(0.20, 0.52, 0.52), C_TRIM, Color(0.20, 0.52, 0.52)],
		[-27.0, 0.78, Color(0.99, 0.86, 0.46), Color(0.86, 0.86, 0.83), Color(0.25, 0.52, 0.76), Color(0.25, 0.52, 0.76)],
		[-38.5, 0.75, Color(0.74, 0.68, 0.90), C_ROOF, Color(0.45, 0.80, 0.62), Color(0.45, 0.80, 0.62)],
	]
	for c: Array in cottages:
		site = _site(c[0], c[1], rng.randf_range(-0.15, 0.15))
		_house(st, rng, site[0], site[1], {
			"hw": 2.1, "body_d": 3.6, "porch_d": 1.6, "wall": c[2], "roof": c[3], "shutter": c[4], "door": c[5]})
	return st.commit()


## Raised wooden house with a front porch and gable roof. +x of `b` faces the sea.
func _house(st: SurfaceTool, rng: RandomNumberGenerator, center: Vector3, b: Basis, cfg: Dictionary) -> void:
	var hw: float = cfg.hw
	var body_d: float = cfg.body_d
	var porch_d: float = cfg.porch_d
	var wall: Color = cfg.wall
	var roof: Color = cfg.roof
	var total := body_d + porch_d
	var hx := total * 0.5
	var hz := hw + 0.3
	var g := _ground_max(center, b, hx, hz)
	var floor_y := g.y + 0.75
	var X := Transform3D(b, Vector3(center.x, floor_y, center.z))
	_collide(X * Vector3(0, 1.6, 0), b, Vector3(total, 3.6, hz * 2.0))
	_keep_clear(center, maxf(hx, hz) + 3.0)

	# Platform and stilts.
	_lbox(st, X, Vector3(0, -0.1, 0), Vector3(total, 0.2, hz * 2.0), LP.vary(C_WOOD, rng, 0.03))
	var xs: Array = [-hx + 0.25, 0.0, hx - 0.25] if total > 5.0 else [-hx + 0.25, hx - 0.25]
	for lx: float in xs:
		for lz: float in [-(hz - 0.2), hz - 0.2]:
			var top := X * Vector3(lx, -0.2, lz)
			LP.prism(st, Vector3(top.x, height_at(top.x, top.z) - 0.5, top.z), top, 0.14, 0.14, 6, C_WOOD_DARK)

	# Walls with white trim.
	var bx0 := -hx + 0.15
	var bx1 := bx0 + body_d
	var bc := (bx0 + bx1) * 0.5
	_lbox(st, X, Vector3(bc, 1.4, 0), Vector3(body_d, 2.8, hw * 2.0), wall)
	for lx: float in [bx0, bx1]:
		for lz: float in [-hw, hw]:
			_lbox(st, X, Vector3(lx, 1.45, lz), Vector3(0.16, 2.9, 0.16), C_TRIM)
	_lbox(st, X, Vector3(bc, 2.8, 0), Vector3(body_d + 0.1, 0.14, hw * 2.0 + 0.1), C_TRIM)
	_lbox(st, X, Vector3(bc, 0.07, 0), Vector3(body_d + 0.1, 0.14, hw * 2.0 + 0.1), C_TRIM)

	# Door and windows on the sea side, windows on the ends.
	_lbox(st, X, Vector3(bx1 + 0.01, 1.12, 0), Vector3(0.04, 2.3, 1.25), C_TRIM)
	_lbox(st, X, Vector3(bx1 + 0.03, 1.05, 0), Vector3(0.05, 2.1, 1.0), cfg.door)
	var wz := hw * 0.65
	for lz: float in [-wz, wz]:
		_window(st, X, Vector3(bx1, 1.6, lz), Vector3.RIGHT, cfg.shutter)
	for lz: float in [-hw, hw]:
		_window(st, X, Vector3(bc, 1.6, lz), Vector3(0, 0, signf(lz)), cfg.shutter)

	# Gable roof over house and porch.
	var pitch := deg_to_rad(25.0)
	var eave_y := 2.85
	var half := hx + 0.2
	var ridge := eave_y + half * tan(pitch)
	var slab := half / cos(pitch) + 0.05
	var roof_len := hw * 2.0 + 1.2
	for sgn: float in [-1.0, 1.0]:
		_lbox(st, X, Vector3(sgn * half * 0.5, (eave_y + ridge) * 0.5 + 0.07, 0), Vector3(slab, 0.14, roof_len),
			LP.vary(roof, rng, 0.02), Vector3(0, 0, -sgn * pitch))
	_lbox(st, X, Vector3(0, ridge + 0.1, 0), Vector3(0.36, 0.12, roof_len + 0.1), roof.darkened(0.2))
	for lz: float in [-hw, hw]:
		var oo := b * Vector3(0, 0, signf(lz))
		var top := X * Vector3(0, ridge, lz)
		var bl := X * Vector3(bx0, 2.8, lz)
		var br := X * Vector3(bx1, 2.8, lz)
		var tl := X * Vector3(bx0, ridge - absf(bx0) * tan(pitch), lz)
		var tr := X * Vector3(bx1, ridge - absf(bx1) * tan(pitch), lz)
		LP.tri(st, top, tl, bl, wall, oo)
		LP.tri(st, top, bl, br, wall, oo)
		LP.tri(st, top, br, tr, wall, oo)

	# Porch posts and railings.
	var px := hx - 0.2
	var post_h := ridge - px * tan(pitch)
	for lz: float in [-(hz - 0.15), -0.95, 0.95, hz - 0.15]:
		_lbox(st, X, Vector3(px, post_h * 0.5, lz), Vector3(0.14, post_h, 0.14), C_TRIM)
	var fl := hz - 0.15 - 0.95
	var sl := px - bx1
	for seg: Array in [[Vector3(px, 0, -(0.95 + fl * 0.5)), Vector3(0.08, 0, fl)],
			[Vector3(px, 0, 0.95 + fl * 0.5), Vector3(0.08, 0, fl)],
			[Vector3(bx1 + sl * 0.5, 0, -(hz - 0.15)), Vector3(sl, 0, 0.08)],
			[Vector3(bx1 + sl * 0.5, 0, hz - 0.15), Vector3(sl, 0, 0.08)]]:
		var c: Vector3 = seg[0]
		var sz: Vector3 = seg[1]
		_lbox(st, X, c + Vector3.UP * 0.95, sz + Vector3.UP * 0.08, C_TRIM)
		_lbox(st, X, c + Vector3.UP * 0.3, sz + Vector3.UP * 0.06, C_TRIM)
		var along := Vector3(0, 0, 1) if sz.z > sz.x else Vector3(1, 0, 0)
		var span := maxf(sz.x, sz.z)
		var count := maxi(1, int(span / 0.3))
		for i in count + 1:
			_lbox(st, X, c + along * (-span * 0.5 + span * i / count) + Vector3.UP * 0.62, Vector3(0.05, 0.62, 0.05), C_TRIM)

	# Steps down to the sand.
	var front := X * Vector3(hx + 0.35, 0, 0)
	var drop := floor_y - height_at(front.x, front.z)
	var nsteps := maxi(1, ceili(drop / 0.22))
	var sh := drop / nsteps
	for i in nsteps - 1:
		var top_y := -sh * (i + 1)
		var bottom := -drop - 0.3
		_lbox(st, X, Vector3(hx + 0.3 * (i + 0.5), (top_y + bottom) * 0.5, 0), Vector3(0.3, top_y - bottom, 1.6),
			LP.vary(C_WOOD, rng, 0.04))
	# A rain barrel by the side.
	var spot := X * Vector3(bc, 0, hz + 0.9)
	spot.y = height_at(spot.x, spot.z)
	_barrel(st, rng, spot)


## Window with trim, glass and open shutters on a wall whose outward normal is `n` (local).
func _window(st: SurfaceTool, X: Transform3D, p: Vector3, n: Vector3, shutter: Color) -> void:
	var t := Vector3(n.z, 0, n.x).abs()  # along the wall
	var thick := n.abs() * 0.05
	var w := t * 1.0 + Vector3(0, 1.05, 0) + thick
	_lbox(st, X, p + n * 0.01, w, C_TRIM)
	_lbox(st, X, p + n * 0.025, t * 0.8 + Vector3(0, 0.85, 0) + thick, C_GLASS)
	for s: float in [-0.68, 0.68]:
		_lbox(st, X, p + n * 0.04 + t * s, t * 0.4 + Vector3(0, 0.95, 0) + thick, shutter)


## Corrugated cargo shed on a concrete slab with a sliding door facing the sea.
func _shed(st: SurfaceTool, rng: RandomNumberGenerator, center: Vector3, b: Basis) -> void:
	var D := 6.0   # along x (toward the sea)
	var W := 8.0   # along z (along the shore)
	var H := 3.4
	var g := _ground_max(center, b, D * 0.5 + 1.2, W * 0.5 + 0.3)
	var floor_y := g.y + 0.25
	var X := Transform3D(b, Vector3(center.x, floor_y, center.z))
	_collide(X * Vector3(0, H * 0.5, 0), b, Vector3(D, H, W))
	_keep_clear(center, 8.5)
	var concrete := Color(0.78, 0.77, 0.73)
	var slab_h := floor_y - g.x + 0.4
	_lbox(st, X, Vector3(0.6, -slab_h * 0.5, 0), Vector3(D + 1.2, slab_h, W + 0.6), concrete)
	var tin := Color(0.60, 0.70, 0.76)
	_lbox(st, X, Vector3(0, H * 0.5, 0), Vector3(D, H, W), tin)
	# Ribs give the corrugated look.
	var rib := tin.darkened(0.12)
	var z := -W * 0.5 + 0.25
	while z < W * 0.5:
		for sgn: float in [-1.0, 1.0]:
			if not (sgn > 0.0 and absf(z) < 1.75):
				_lbox(st, X, Vector3(sgn * (D * 0.5 + 0.03), H * 0.5, z), Vector3(0.06, H, 0.08), rib)
		z += 0.45
	var x := -D * 0.5 + 0.25
	while x < D * 0.5:
		for sgn: float in [-1.0, 1.0]:
			_lbox(st, X, Vector3(x, H * 0.5, sgn * (W * 0.5 + 0.03)), Vector3(0.08, H, 0.06), rib)
		x += 0.45
	# Door opening, half-open sliding door, rail, sign and lamp.
	_lbox(st, X, Vector3(D * 0.5 + 0.02, 1.45, 0), Vector3(0.04, 2.9, 3.2), Color(0.10, 0.10, 0.11))
	_lbox(st, X, Vector3(D * 0.5 + 0.12, 1.5, 2.0), Vector3(0.08, 3.0, 2.0), Color(0.74, 0.26, 0.20))
	_lbox(st, X, Vector3(D * 0.5 + 0.1, 3.08, 0.6), Vector3(0.1, 0.12, 6.6), C_METAL)
	_lbox(st, X, Vector3(D * 0.5 + 0.05, H - 0.05, -2.5), Vector3(0.06, 0.5, 2.2), C_TRIM)
	_lbox(st, X, Vector3(D * 0.5 + 0.07, H - 0.05, -2.5), Vector3(0.06, 0.12, 2.0), Color(0.74, 0.26, 0.20))
	_lbox(st, X, Vector3(D * 0.5 + 0.2, 3.25, -0.9), Vector3(0.25, 0.2, 0.3), Color(1.0, 0.88, 0.55))
	# Low gable roof, ridge running out to sea.
	var pitch := deg_to_rad(12.0)
	var half := W * 0.5 + 0.35
	var ridge := H + half * tan(pitch)
	for sgn: float in [-1.0, 1.0]:
		_lbox(st, X, Vector3(0, (H + ridge) * 0.5 + 0.06, sgn * half * 0.5), Vector3(D + 0.8, 0.12, half / cos(pitch) + 0.05),
			Color(0.55, 0.58, 0.60), Vector3(sgn * pitch, 0, 0))
	for sgn: float in [-1.0, 1.0]:
		var oo := b * Vector3(sgn, 0, 0)
		LP.tri(st, X * Vector3(sgn * D * 0.5, H, -W * 0.5), X * Vector3(sgn * D * 0.5, H, W * 0.5),
			X * Vector3(sgn * D * 0.5, ridge, 0), tin, oo)
	# Cargo out front.
	var base := X * Vector3(D * 0.5 + 0.7, 0, -2.6)
	_crate(st, rng, base, b)
	_crate(st, rng, base + b * Vector3(0, 0, 0.9), b)
	_crate(st, rng, base + b * Vector3(0, 0.8, 0.45), b)
	_lbox(st, X, Vector3(D * 0.5 + 0.7, 0.07, 3.0), Vector3(1.0, 0.14, 1.2), C_WOOD)
	_barrel(st, rng, X * Vector3(D * 0.5 + 0.6, 0.14, 2.8))


## Open-sided palapa bar with a thatched roof, stools, and umbrellas on the sand.
func _beach_bar(st: SurfaceTool, rng: RandomNumberGenerator, center: Vector3, b: Basis) -> void:
	var g := _ground_max(center, b, 3.2, 3.2)
	var X := Transform3D(b, Vector3(center.x, g.y + 0.25, center.z))
	_collide(X * Vector3(0, 1.5, 0), b, Vector3(6.0, 3.0, 6.0))
	_keep_clear(center, 9.0)
	var thatch := Color(0.82, 0.68, 0.42)
	LP.prism(st, X * Vector3(0, g.x - g.y - 0.6, 0), X * Vector3(0, 0, 0), 3.2, 3.2, 6, C_WOOD, true)
	for i in 6:
		var a := TAU * (i + 0.5) / 6.0
		var p := Vector3(cos(a), 0, sin(a)) * 2.7
		LP.prism(st, X * p, X * (p + Vector3.UP * 2.6), 0.1, 0.09, 5, C_WOOD_DARK)
	LP.prism(st, X * Vector3(0, 2.45, 0), X * Vector3(0, 4.9, 0), 4.0, 0.08, 8, thatch, true, true, thatch.darkened(0.25))
	LP.prism(st, X * Vector3(0, 2.25, 0), X * Vector3(0, 2.6, 0), 4.05, 3.95, 8, thatch.darkened(0.12), false)
	LP.prism(st, X * Vector3(0, 4.8, 0), X * Vector3(0, 5.3, 0), 0.12, 0.02, 5, C_WOOD_DARK)
	# Curved counter facing the sea, with stools.
	for deg: float in [-55.0, 0.0, 55.0]:
		var a := deg_to_rad(deg)
		var p := Vector3(cos(a), 0, sin(a)) * 1.5
		var rb := Vector3(0, -a, 0)
		_lbox(st, X, p + Vector3.UP * 0.55, Vector3(0.45, 1.1, 1.6), Color(0.45, 0.80, 0.74), rb)
		_lbox(st, X, p + Vector3(0, 1.13, 0) + Vector3(cos(a), 0, sin(a)) * 0.08, Vector3(0.7, 0.07, 1.75), C_WOOD, rb)
	for deg: float in [-60.0, -20.0, 20.0, 60.0]:
		var a := deg_to_rad(deg)
		var p := X * (Vector3(cos(a), 0, sin(a)) * 2.25)
		LP.prism(st, p, p + Vector3.UP * 0.72, 0.06, 0.06, 5, C_METAL, false)
		LP.prism(st, p + Vector3.UP * 0.72, p + Vector3.UP * 0.8, 0.22, 0.22, 8, Color(0.85, 0.35, 0.30))
	# Back shelf with bottles.
	_lbox(st, X, Vector3(-1.0, 0.8, 0), Vector3(0.4, 1.6, 1.8), C_WOOD_DARK)
	for i in 7:
		var col: Color = [Color(0.3, 0.6, 0.3), Color(0.8, 0.5, 0.2), Color(0.3, 0.4, 0.8), Color(0.9, 0.9, 0.9)][i % 4]
		_lbox(st, X, Vector3(-0.95, 1.73, -0.75 + i * 0.25), Vector3(0.1, 0.26, 0.1), col)
	# Umbrellas and loungers on the sand toward the water.
	var colors := [Color(0.95, 0.42, 0.35), Color(0.22, 0.60, 0.86), Color(0.98, 0.80, 0.30)]
	for i in 3:
		var p := X * Vector3(5.6 + (i % 2) * 0.8, 0, -4.0 + i * 4.0)
		p.y = height_at(p.x, p.z)
		LP.prism(st, p + Vector3.DOWN * 0.3, p + Vector3.UP * 2.3, 0.04, 0.04, 5, C_TRIM, false)
		LP.prism(st, p + Vector3.UP * 1.95, p + Vector3.UP * 2.5, 1.4, 0.05, 8, colors[i], true, true)
		var lb := b.rotated(Vector3.UP, rng.randf_range(-0.2, 0.2))
		var l := p + lb * Vector3(0.2, 0, 1.0)
		l.y = height_at(l.x, l.z)
		LP.box(st, Transform3D(lb, l + Vector3.UP * 0.25), Vector3(1.9, 0.1, 0.65), C_TRIM)
		LP.box(st, Transform3D(lb * Basis(Vector3.BACK, deg_to_rad(50)), l + lb * Vector3(-0.85, 0.55, 0)),
			Vector3(0.7, 0.1, 0.65), C_TRIM)
		for lx: float in [-0.8, 0.8]:
			LP.box(st, Transform3D(lb, l + lb * Vector3(lx, 0.1, 0)), Vector3(0.06, 0.3, 0.6), C_WOOD_DARK)


# ---------------------------------------------------------------- vegetation

func _build_vegetation(rng: RandomNumberGenerator, trunks: SurfaceTool, fronds: SurfaceTool, props: SurfaceTool) -> void:
	var placed: Array[Vector3] = []
	var tries := 0
	while placed.size() < palm_count and tries < palm_count * 80:
		tries += 1
		var th := rng.randf() * TAU
		var s := 0.93 - pow(rng.randf(), 1.5) * 0.6
		var p := _palm_spot(th, s, placed, 3.5)
		if p == Vector3.INF:
			continue
		_palm(trunks, fronds, rng, p, s)
		placed.append(p)
		if rng.randf() < 0.45 and placed.size() < palm_count:
			var q := p + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * rng.randf_range(1.6, 2.6)
			var th2 := atan2(q.z, q.x)
			var s2 := Vector2(q.x, q.z).length() / radius_at(th2)
			var q2 := _palm_spot(th2, s2, placed, 1.5)
			if q2 != Vector3.INF:
				_palm(trunks, fronds, rng, q2, s2)
				placed.append(q2)

	# Broadleaf trees and bushes inland, rocks on the shore.
	for i in 70:
		var th := rng.randf() * TAU
		var s := sqrt(rng.randf()) * 0.66
		var p := _palm_spot(th, s, placed, 3.2)
		if p == Vector3.INF or p.y < 1.6:
			continue
		placed.append(p)
		var h := rng.randf_range(3.5, 6.5)
		LP.prism(trunks, p + Vector3.DOWN * 0.3, p + Vector3.UP * h * 0.7, 0.22, 0.14, 5, C_WOOD_DARK, false)
		for k in 3:
			var off := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.4), rng.randf_range(-1, 1)) * 1.1
			var sc := Vector3.ONE * rng.randf_range(1.5, 2.2) * Vector3(1, 0.8, 1)
			LP.blob(props, p + Vector3.UP * h + off, sc, C_JUNGLE.lerp(C_GRASS, rng.randf() * 0.5), rng, 0.2, 0.04)
	for i in 120:
		var th := rng.randf() * TAU
		var s := sqrt(rng.randf()) * 0.8
		var p := _palm_spot(th, s, [], 0.0)
		if p == Vector3.INF:
			continue
		if p.y < 1.4:
			continue
		var sc := Vector3(rng.randf_range(1.0, 2.2), rng.randf_range(0.6, 1.2), rng.randf_range(1.0, 2.2))
		LP.blob(props, p + Vector3.UP * sc.y * 0.4, sc, C_JUNGLE.lerp(C_GRASS, rng.randf() * 0.6), rng, 0.25, 0.05)
	for i in 7:
		var th := rng.randf() * TAU
		if absf(wrapf(th - deg_to_rad(dock_angle_deg), -PI, PI)) < 0.5:
			continue
		var s := rng.randf_range(0.96, 1.06)
		var r := radius_at(th) * s
		var c := Vector3(cos(th) * r, 0.0, sin(th) * r)
		for k in rng.randi_range(2, 4):
			var q := c + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
			q.y = height_at(q.x, q.z)
			var sc := Vector3(rng.randf_range(0.6, 1.5), rng.randf_range(0.4, 0.9), rng.randf_range(0.6, 1.5))
			LP.blob(props, q, sc, C_ROCK, rng, 0.3, 0.05)


## A dry spot clear of the dock, the house and other trees, or Vector3.INF.
func _palm_spot(th: float, s: float, placed: Array, spacing: float) -> Vector3:
	var r := radius_at(th) * s
	var p := Vector3(cos(th) * r, 0.0, sin(th) * r)
	p.y = height_at(p.x, p.z)
	if p.y < 0.45:
		return Vector3.INF
	if _dist_to_pier(p) < 4.0:
		return Vector3.INF
	for k in _keepouts:
		if Vector2(p.x - k.x, p.z - k.z).length() < k.y:
			return Vector3.INF
	# Keep a clear lane between the house porch and the pier.
	var lane := Vector2(p.x, p.z) - Vector2(house_center.x, house_center.z)
	var to_pier := Vector2(dock_start.x - house_center.x, dock_start.z - house_center.z)
	if lane.length() < to_pier.length() + 2.0 and absf(lane.normalized().angle_to(to_pier.normalized())) < 0.5:
		return Vector3.INF
	for q in placed:
		if Vector2(p.x - q.x, p.z - q.z).length() < spacing:
			return Vector3.INF
	return p


func _palm(trunks: SurfaceTool, fronds: SurfaceTool, rng: RandomNumberGenerator, base: Vector3, s: float) -> void:
	var lean := lerpf(0.08, 0.42, smoothstep(0.55, 0.93, s)) * rng.randf_range(0.7, 1.2)
	FLORA.palm(trunks, fronds, rng, base, Vector3(base.x, 0.0, base.z).normalized(), lean)
