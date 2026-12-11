@tool
class_name DockBuilder
extends RefCounted
## Timber T-dock geometry, berths and approach point (#50), in the island's local space.
## Surface 0 of the dock mesh is the deck planking (top exactly at deck_y), surface 1 the rest.
## The deck stands DECK_FREEBOARD_M above the region's highest tide, at least DECK_Y (#91:
## a 4.4 m tide range would put a 1.3 m deck under water).

const DECK_Y: float = 1.3  # lowest deck top above mean sea level
const DECK_FREEBOARD_M: float = 0.8  # deck top above the highest astronomical tide
const PIER_W: float = 3.0
const HEAD_LEN: float = 16.0  # along the shore
const HEAD_D: float = 4.0  # across, shore to sea
const PILING_STEP: float = 4.0
const PILING_W: float = 0.3
const PILING_R: float = 0.15  # contact circle of a piling (#90)
const PIER_OVERLAP_M: float = 0.5  # the pier's contact box reaches this far into the T-head
const CLEAT_STEP: float = 4.0
const BERTH_OFF: float = 2.2  # berth centreline from the T-head edge
const BOAT_LEN: float = 9.75  # design boat (32 ft sloop)
const APPROACH_M: float = 30.0
## Issue #8: the biggest boat a berth takes (length, beam). The seaward berth lies along the
## 16 m T-head, the shoreward one is pushed along it clear of the pier; draft is the depth
## under the T-head less DRAFT_MARGIN_M.
const SEA_BERTH_MAX_LOA: float = 14.0
const SHORE_BERTH_MAX_LOA: float = 11.0
const BERTH_MAX_BEAM: float = 4.4
const DRAFT_MARGIN_M: float = 0.7
const HEAD_DEPTH: float = 4.2  # seabed under the T-head is lowered to this
const HEAD_CLEAR_M: float = 20.0  # ... within this radius of the T-head centre
const HEAD_BLEND_M: float = 6.0  # full depth inside HEAD_CLEAR_M − HEAD_BLEND_M
const PLANK_W: float = 0.32
const C_WOOD := Color("#9b7653")
const C_WOOD_DARK := Color(0.40, 0.29, 0.19)
const C_ALGAE := Color(0.28, 0.30, 0.22)
const C_METAL := Color(0.24, 0.25, 0.27)
const C_TRIM := Color(0.96, 0.95, 0.91)
const C_LAMP := Color(1.0, 0.88, 0.55)

var dir := Vector3.FORWARD  # out to sea along the pier
var side := Vector3.RIGHT  # along the T-head
var start := Vector3.ZERO  # shore end of the pier, at deck height
var end := Vector3.ZERO  # where the pier meets the T-head, at deck height
var head_center := Vector3.ZERO  # at deck height
var head_depth: float = HEAD_DEPTH  # m below MSL; big-tide regions dredge deeper (#74)
var deck_y: float = DECK_Y  # deck top above MSL; set before setup() (deck_for)


## Deck height for a region whose highest astronomical tide is high_water_m above MSL.
static func deck_for(high_water_m: float) -> float:
	return maxf(DECK_Y, high_water_m + DECK_FREEBOARD_M)


## The pier runs out along out_dir from `base` (local, y ignored; the island centre by default):
## its shore end start_dist along, the T-head head_dist along.
func setup(
	out_dir: Vector3, start_dist: float, head_dist: float, base: Vector3 = Vector3.ZERO
) -> void:
	dir = out_dir.normalized()
	side = dir.cross(Vector3.UP)
	var b := Vector3(base.x, 0.0, base.z)
	start = b + dir * start_dist + Vector3.UP * deck_y
	end = b + dir * head_dist + Vector3.UP * deck_y
	head_center = end + dir * HEAD_D * 0.5


func basis() -> Basis:
	return Basis(dir, Vector3.UP, side)


## Horizontal distance from local point p (x, z) to the pier centreline.
func dist_to_pier(p: Vector2) -> float:
	var a := Vector2(start.x, start.z)
	var b := Vector2(end.x, end.z)
	var ab: Vector2 = b - a
	var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func dist_to_head(p: Vector2) -> float:
	return p.distance_to(Vector2(head_center.x, head_center.z))


## The seabed cap near the T-head: −head_depth inside, blending out to +INF at HEAD_CLEAR_M.
func head_cap(p: Vector2) -> float:
	var d: float = dist_to_head(p)
	if d >= HEAD_CLEAR_M:
		return INF
	var t: float = smoothstep(HEAD_CLEAR_M - HEAD_BLEND_M, HEAD_CLEAR_M, d)
	return lerpf(-head_depth, 40.0, t * t)


## Berths at y = 0: seaward side centred, shoreward side moved along the T-head clear of the
## pier. −Z = bow, along +side.
func berths() -> Array[Transform3D]:
	var b := Basis.looking_at(side, Vector3.UP)
	var off: float = HEAD_D * 0.5 + BERTH_OFF
	var shore_shift: float = PIER_W * 0.5 + 0.5 + BOAT_LEN * 0.5
	var sea := Vector3(head_center.x, 0.0, head_center.z) + dir * off
	var shore := Vector3(head_center.x, 0.0, head_center.z) - dir * off + side * shore_shift
	return [Transform3D(b, sea), Transform3D(b, shore)]


## The biggest boat each of berths(): Vector3(length overall, beam, draft), metres.
func berth_limits() -> Array[Vector3]:
	var draft: float = head_depth - DRAFT_MARGIN_M
	return [
		Vector3(SEA_BERTH_MAX_LOA, BERTH_MAX_BEAM, draft),
		Vector3(SHORE_BERTH_MAX_LOA, BERTH_MAX_BEAM, draft),
	]


func approach_point() -> Vector3:
	return Vector3(head_center.x, 0.0, head_center.z) + dir * APPROACH_M


## Hull contact shapes (#90), island-local at sea level: one box under the pier deck
## (reaching 0.5 m into the T-head so its inner end face is never the nearest), one under the
## T-head, and a circle for every piling. The two boxes are secure edges of dock_id (#83).
func contact_shapes(dock_id: StringName = &"") -> Array[ContactShape]:
	var b: Basis = basis()
	var out: Array[ContactShape] = []
	var length: float = start.distance_to(end)
	var pier_mid: Vector3 = start.lerp(end + dir * PIER_OVERLAP_M, 0.5)
	out.append(
		(
			ContactShape
			. box(
				Transform3D(b, Vector3(pier_mid.x, 0.0, pier_mid.z)),
				Vector2((length + PIER_OVERLAP_M) * 0.5, PIER_W * 0.5),
				deck_y
			)
			. as_edge(dock_id)
		)
	)
	out.append(
		(
			ContactShape
			. box(
				Transform3D(b, Vector3(head_center.x, 0.0, head_center.z)),
				Vector2(HEAD_D * 0.5, HEAD_LEN * 0.5),
				deck_y
			)
			. as_edge(dock_id)
		)
	)
	for p: Vector4 in piling_spots():
		out.append(ContactShape.circle(Vector3(p.x, 0.0, p.z), PILING_R, p.w))
	return out


## Every piling: Vector4(x, y, z, top height above sea level), island-local.
func piling_spots() -> Array[Vector4]:
	var out: Array[Vector4] = []
	var length: float = start.distance_to(end)
	var t: float = 0.0
	while t <= length + 0.01:
		for s: float in [-1.0, 1.0]:
			var p: Vector3 = start + dir * t + side * s * (PIER_W * 0.5 + 0.1)
			out.append(Vector4(p.x, 0.0, p.z, deck_y - 0.05))
		t += PILING_STEP
	var k: float = -HEAD_LEN * 0.5
	while k <= HEAD_LEN * 0.5 + 0.01:
		var sea: Vector3 = end + dir * (HEAD_D + 0.1) + side * k
		out.append(Vector4(sea.x, 0.0, sea.z, deck_y + 0.85))
		if absf(k) > PIER_W * 0.5 + 0.3:
			var shore: Vector3 = end - dir * 0.1 + side * k
			out.append(Vector4(shore.x, 0.0, shore.z, deck_y + 0.85))
		k += PILING_STEP
	return out


## Detailed dock mesh. `height_fn(p: Vector2) -> float` is the island's local ground height;
## crates and barrels go into `props` ("crate"/"barrel" -> Array[Transform3D]).
func build_mesh(height_fn: Callable, rng: RandomNumberGenerator, props: Dictionary) -> ArrayMesh:
	var deck: SurfaceTool = LowPoly.new_st()
	var st: SurfaceTool = LowPoly.new_st()
	_planks(deck, rng)
	_frame(st)
	_pilings(st, height_fn)
	_fittings(st)
	_cargo(props, rng)
	var g: float = height_fn.call(Vector2(start.x, start.z))
	if g < deck_y - 0.15:  # a step down onto the beach
		var c: Vector3 = start - dir * 0.45 + Vector3.UP * ((g - deck_y) * 0.5 - 0.15)
		LowPoly.box(st, Transform3D(basis(), c), Vector3(0.6, deck_y - g, PIER_W), _wood(rng))
	var mesh: ArrayMesh = deck.commit()
	st.commit(mesh)
	return mesh


## Far version: deck slabs only.
func build_simple(st: SurfaceTool) -> void:
	var length: float = start.distance_to(end)
	var b: Basis = basis()
	var c: Vector3 = start.lerp(end, 0.5) + Vector3.DOWN * 0.2
	LowPoly.box(st, Transform3D(b, c), Vector3(length, 0.4, PIER_W), C_WOOD)
	LowPoly.box(
		st, Transform3D(b, head_center + Vector3.DOWN * 0.2), Vector3(HEAD_D, 0.4, HEAD_LEN), C_WOOD
	)


func _wood(rng: RandomNumberGenerator) -> Color:
	return LowPoly.vary(C_WOOD, rng, 0.07)


func _planks(st: SurfaceTool, rng: RandomNumberGenerator) -> void:
	var b: Basis = basis()
	var length: float = start.distance_to(end)
	var n: int = maxi(1, int(length / PLANK_W))
	for i: int in n:  # pier planks run across the walkway
		var c: Vector3 = start + dir * ((i + 0.5) * length / n) + Vector3.DOWN * 0.04
		var pb: Basis = b.rotated(Vector3.UP, rng.randf_range(-0.02, 0.02))
		LowPoly.box(st, Transform3D(pb, c), Vector3(length / n - 0.045, 0.08, PIER_W), _wood(rng))
	var m: int = int(HEAD_LEN / PLANK_W)
	for i: int in m:  # T-head planks run out to sea
		var c: Vector3 = (
			head_center + side * (-HEAD_LEN * 0.5 + (i + 0.5) * HEAD_LEN / m) + Vector3.DOWN * 0.04
		)
		LowPoly.box(st, Transform3D(b, c), Vector3(HEAD_D, 0.08, HEAD_LEN / m - 0.045), _wood(rng))


func _frame(st: SurfaceTool) -> void:
	var b: Basis = basis()
	var length: float = start.distance_to(end)
	for s: float in [-1.0, 1.0]:  # stringers
		var c: Vector3 = (
			start.lerp(end, 0.5) + side * s * (PIER_W * 0.5 - 0.25) + Vector3.DOWN * 0.2
		)
		LowPoly.box(st, Transform3D(b, c), Vector3(length, 0.2, 0.16), C_WOOD_DARK)
	for k: float in [0.25, HEAD_D * 0.5, HEAD_D - 0.25]:  # bearers
		LowPoly.box(
			st,
			Transform3D(b, end + dir * k + Vector3.DOWN * 0.2),
			Vector3(0.16, 0.2, HEAD_LEN),
			C_WOOD_DARK
		)
	for s: float in [-1.0, 1.0]:  # fascia boards along both T-head edges
		var c: Vector3 = head_center + dir * s * (HEAD_D * 0.5 + 0.05) + Vector3.DOWN * 0.17
		LowPoly.box(st, Transform3D(b, c), Vector3(0.08, 0.26, HEAD_LEN), C_WOOD_DARK)


func _pilings(st: SurfaceTool, height_fn: Callable) -> void:
	var b: Basis = basis()
	var length: float = start.distance_to(end)
	var t: float = 0.0
	while t <= length + 0.01:
		for s: float in [-1.0, 1.0]:
			_piling(st, start + dir * t + side * s * (PIER_W * 0.5 + 0.1), deck_y - 0.05, height_fn)
		if t > 0.01:
			LowPoly.box(
				st,
				Transform3D(b, start + dir * t + Vector3.DOWN * 0.42),
				Vector3(0.18, 0.18, PIER_W + 0.5),
				C_WOOD_DARK
			)
		t += PILING_STEP
	var k: float = -HEAD_LEN * 0.5
	while k <= HEAD_LEN * 0.5 + 0.01:
		_piling(st, end + dir * (HEAD_D + 0.1) + side * k, deck_y + 0.85, height_fn)
		if absf(k) > PIER_W * 0.5 + 0.3:
			_piling(st, end - dir * 0.1 + side * k, deck_y + 0.85, height_fn)
		k += PILING_STEP


## A 0.3 m square piling from the seabed to `top_y` at the x, z of `top_p`.
func _piling(st: SurfaceTool, top_p: Vector3, top_y: float, height_fn: Callable) -> void:
	var ground: float = float(height_fn.call(Vector2(top_p.x, top_p.z))) - 0.5
	var b: Basis = basis()
	var p := Vector3(top_p.x, 0.0, top_p.z)
	if ground < 0.2:
		var algae_h: float = 0.2 - ground
		LowPoly.box(
			st,
			Transform3D(b, p + Vector3.UP * (ground + algae_h * 0.5)),
			Vector3(PILING_W, algae_h, PILING_W),
			C_ALGAE
		)
		ground = 0.2
	var h: float = top_y - ground
	LowPoly.box(
		st,
		Transform3D(b, p + Vector3.UP * (ground + h * 0.5)),
		Vector3(PILING_W, h, PILING_W),
		C_WOOD_DARK
	)
	if top_y > deck_y:
		LowPoly.box(st, Transform3D(b, p + Vector3.UP * top_y), Vector3(0.34, 0.04, 0.34), C_TRIM)


func _fittings(st: SurfaceTool) -> void:
	var b: Basis = basis()
	var v: float = -HEAD_LEN * 0.5 + CLEAT_STEP * 0.5
	while v < HEAD_LEN * 0.5:  # cleats on both long edges
		for s: float in [-1.0, 1.0]:
			var c: Vector3 = (
				head_center + dir * s * (HEAD_D * 0.5 - 0.3) + side * v + Vector3.UP * 0.05
			)
			LowPoly.box(st, Transform3D(b, c), Vector3(0.14, 0.1, 0.18), C_METAL)
			LowPoly.box(
				st, Transform3D(b, c + Vector3.UP * 0.1), Vector3(0.09, 0.06, 0.55), C_METAL
			)
		v += CLEAT_STEP
	for vv: float in [-4.8, -1.6, 1.6, 4.8]:  # fenders on the seaward face
		var c: Vector3 = head_center + dir * (HEAD_D * 0.5 + 0.25) + side * vv
		LowPoly.prism(
			st, c + Vector3.DOWN * 0.95, c + Vector3.DOWN * 0.3, 0.13, 0.13, 6, C_TRIM, true, true
		)
	var lp: Vector3 = head_center + dir * (HEAD_D * 0.5 + 0.16) + side * 6.0  # swim ladder
	var ladder: float = deck_y + 1.3  # down to 1.3 m below mean sea level
	for s: float in [-0.25, 0.25]:
		LowPoly.box(
			st,
			Transform3D(b, lp + side * s + Vector3.DOWN * (ladder * 0.5 - 0.2)),
			Vector3(0.05, ladder, 0.05),
			C_METAL
		)
	for i: int in int(ladder / 0.42):
		var c: Vector3 = lp + Vector3.DOWN * (0.3 + i * 0.32)
		LowPoly.box(st, Transform3D(b, c), Vector3(0.05, 0.04, 0.5), C_METAL)
	var lamp: Vector3 = head_center + dir * (HEAD_D * 0.5 - 0.35) - side * (HEAD_LEN * 0.5 - 0.35)
	LowPoly.prism(st, lamp, lamp + Vector3.UP * 2.6, 0.07, 0.05, 6, C_METAL)
	LowPoly.box(st, Transform3D(b, lamp + Vector3.UP * 2.75), Vector3(0.3, 0.32, 0.3), C_LAMP)
	LowPoly.box(st, Transform3D(b, lamp + Vector3.UP * 2.95), Vector3(0.42, 0.08, 0.42), C_METAL)


func _cargo(props: Dictionary, rng: RandomNumberGenerator) -> void:
	var b: Basis = basis()
	var deck := Vector3.UP * 0.0
	var cargo: Vector3 = end + dir * 0.9 - side * (HEAD_LEN * 0.5 - 1.3) + deck
	add_crate(props, rng, cargo, b)
	add_crate(props, rng, cargo + side * 0.95 + dir * 0.1, b)
	add_crate(props, rng, cargo + Vector3.UP * 0.8 + side * 0.45, b)
	add_barrel(props, cargo + dir * 1.2 - side * 0.1)
	add_barrel(props, cargo + dir * 1.2 + side * 0.65)
	var length: float = start.distance_to(end)
	var on_pier: Vector3 = start + dir * length * 0.55 + side * (PIER_W * 0.5 - 0.5)
	add_crate(props, rng, on_pier, b)
	add_barrel(props, on_pier + dir * 1.0)


static func add_crate(
	props: Dictionary, rng: RandomNumberGenerator, base: Vector3, b: Basis
) -> void:
	_add_prop(props, &"crate", Transform3D(b.rotated(Vector3.UP, rng.randf_range(-0.2, 0.2)), base))


static func add_barrel(props: Dictionary, base: Vector3) -> void:
	_add_prop(props, &"barrel", Transform3D(Basis(), base))


static func _add_prop(props: Dictionary, kind: StringName, xf: Transform3D) -> void:
	if not props.has(kind):
		var arr: Array[Transform3D] = []
		props[kind] = arr
	(props[kind] as Array[Transform3D]).append(xf)


## Crate mesh, base at the origin.
static func crate_mesh() -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var col := Color(0.74, 0.58, 0.36)
	LowPoly.box(st, Transform3D(Basis(), Vector3.UP * 0.4), Vector3(0.8, 0.8, 0.8), col)
	LowPoly.box(
		st, Transform3D(Basis(), Vector3.UP * 0.4), Vector3(0.84, 0.12, 0.84), col.darkened(0.25)
	)
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, LowPoly.material())
	return mesh


## Barrel mesh, base at the origin.
static func barrel_mesh() -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var col := Color(0.20, 0.42, 0.62)
	LowPoly.prism(st, Vector3.ZERO, Vector3.UP * 0.95, 0.32, 0.32, 8, col)
	LowPoly.prism(st, Vector3.UP * 0.2, Vector3.UP * 0.26, 0.335, 0.335, 8, C_METAL, false)
	LowPoly.prism(st, Vector3.UP * 0.7, Vector3.UP * 0.76, 0.335, 0.335, 8, C_METAL, false)
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, LowPoly.material())
	return mesh
