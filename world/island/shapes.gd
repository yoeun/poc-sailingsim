class_name IslandShapes
extends RefCounted
## Pure height functions for every island type (#79): the single source of an island's
## shape, above and below the water. `Island` builds its terrain from these, the region bake
## (tools/bake_region.gd) samples them into the depth and bottom images, and #91's builders
## call them too. HARBOR, CAY and HIGH come from #50's island; ATOLL and MARINA are ported
## from the proof of concept (poc/scripts/island/atoll.gd, marina.gd).
##
## Shapes are region data: they use a fixed seed (BASE_SEED + IslandData.seed), never the game
## seed, so the editor, the bake and the game all see the same island.

## Bump when a shape function changes; the region file stores the version it was baked with.
## 2 (#91): the marina's 40 m entrance, flat basin, quay above the highest tide; the atoll
## pass widening to 60 m at the reef edges; a clear practice area in the lagoon.
const VERSION: int = 2
## The default Game seed (1234) + Game.RNG_ISLANDS (303), as #50's editor preview used.
const BASE_SEED: int = 1537

const NO_HINT: int = -1

static var _cache: Dictionary = {}  # IslandData -> Shape
## The loaded region's highest astronomical tide above MSL (Σ tide amplitudes, #69): docks,
## quays and breakwaters stand above it (#91). RegionLoader and the bake set it.
static var high_water_m: float = 0.0


## Sets high_water_m (and forgets the cached shapes when it changes).
static func set_high_water(m: float) -> void:
	if not is_equal_approx(m, high_water_m):
		high_water_m = m
		_cache.clear()


static func seed_for(d: IslandData) -> int:
	return BASE_SEED + d.seed


## A fresh shape for d (not cached: the editor changes data on the fly).
static func make(d: IslandData) -> Shape:
	match d.type:
		IslandData.Type.ATOLL:
			return AtollShape.new(d)
		IslandData.Type.MARINA:
			return MarinaShape.new(d)
		IslandData.Type.ROCKY_FIR:
			return RockyFirShape.new(d)
		IslandData.Type.FJORD:
			return FjordShape.new(d)
	return HarborShape.new(d)


## The cached shape for d (bake and queries).
static func shape(d: IslandData) -> Shape:
	var s: Shape = _cache.get(d) as Shape
	if s == null or s.type != d.type:
		s = make(d)
		_cache[d] = s
	return s


static func clear_cache() -> void:
	_cache.clear()


## Height (m above mean sea level, negative under water) of island d at world point p.
## `type` must equal d.type (kept in the signature so callers state which function they want).
static func height(type: IslandData.Type, d: IslandData, p: Vector2) -> float:
	assert(type == d.type)
	return shape(d).height(p)


## Base: world transform and the queries every shape answers.
class Shape:
	extends RefCounted

	var data: IslandData
	var type: IslandData.Type
	var world: Transform3D = Transform3D.IDENTITY  # world from local
	var seg_mult: int = 1  # terrain ring segments multiplier (big shapes need finer rings)
	var _inv: Transform3D = Transform3D.IDENTITY

	func _init(d: IslandData) -> void:
		data = d
		type = d.type
		var rot: float = deg_to_rad(d.rotation_deg)
		world = Transform3D(Basis(Vector3.UP, -rot), Vector3(d.position.x, 0.0, d.position.y))
		_inv = world.affine_inverse()

	func to_local(p: Vector2) -> Vector2:
		var l: Vector3 = _inv * Vector3(p.x, 0.0, p.y)
		return Vector2(l.x, l.z)

	## Height at world point p.
	func height(p: Vector2) -> float:
		return height_local(to_local(p))

	func height_local(_p: Vector2) -> float:
		return -INF

	## Height for the terrain builder at ring fraction s (of radius_at) and local point p.
	func height_s(_s: float, p: Vector2) -> float:
		return height_local(p)

	## Shore (or ring) radius at local angle phi = atan2(z, x).
	func radius_at(_phi: float) -> float:
		return 0.0

	## World distance from the centre beyond which this shape no longer shapes the sea floor.
	func reach_m() -> float:
		return 0.0

	## The island's cargo dock (T-head, berths), or null.
	func dock_builder() -> DockBuilder:
		return null

	## Compass heading (degrees) the pier points from the shore out to sea.
	func dock_heading_deg() -> float:
		return fposmod(data.rotation_deg + data.dock_angle_deg, 360.0)

	## (height, bottom hint (Seabed.CODE_*, or NO_HINT), carved (1: the island's own depth
	## wins over the regional shelf here)) at world point p. Height −INF: no say here.
	func sample(p: Vector2) -> Vector3:
		var l: Vector2 = to_local(p)
		return Vector3(height_local(l), NO_HINT, 0.0)


## HARBOR, CAY and HIGH (#50), and MARINA's base island.
class HarborShape:
	extends Shape

	# Seabed shelf past the shoreline (s = distance / shore radius); held at the last value beyond.
	const SEA_S: Array[float] = [1.0, 1.06, 1.15, 1.3, 1.8]
	const SEA_H: Array[float] = [0.0, -0.8, -2.0, -6.0, -20.0]
	const DOCK_S0: float = 0.86  # pier starts here (fraction of the shore radius)
	const DOCK_S1: float = 1.30  # T-head starts at least here
	const HOUSE_S: float = 0.78
	const HOUSE_SIDE: float = 9.0  # house offset from the pier, along the shore
	const ROCK_BAND_M: float = 20.0  # rock bottom within this of a rocky shore
	const CORAL_S: Vector2 = Vector2(1.12, 1.75)  # fringing coral patches between these s
	const SHELF_END_S: float = 1.8  # past this the island leaves the sea floor to the region shelf
	const CORAL_NOISE: float = 0.3
	const CORAL_DOCK_CLEAR: float = 0.8  # rad either side of the dock without coral

	var radius: float = 70.0
	var peak: float = 14.0
	var dock: DockBuilder  # null: no dock
	var house_center := Vector3(1e5, 0, 1e5)
	var out_dir := Vector3.FORWARD  # local, toward the dock (or marina entrance)
	var side_dir := Vector3.RIGHT
	var hill_center := Vector2.ZERO
	var hill2_center := Vector2.ZERO
	var cliff_phi: float = 0.0
	var noise_shape := FastNoiseLite.new()
	var noise_detail := FastNoiseLite.new()

	func _init(d: IslandData) -> void:
		super(d)
		var rmax: float = 200.0
		if type == IslandData.Type.HIGH:
			rmax = 600.0
		elif type == IslandData.Type.MARINA:
			rmax = 400.0
		radius = clampf(d.radius_m, 15.0, rmax)
		match type:
			IslandData.Type.CAY:
				peak = clampf(d.peak_height_m, 2.0, 4.0)
			IslandData.Type.HIGH:
				peak = clampf(d.peak_height_m, 60.0, 120.0)
			_:
				peak = clampf(d.peak_height_m, 0.0, 40.0)
		if radius > 260.0:
			seg_mult = 2
		var rng := RandomNumberGenerator.new()
		rng.seed = IslandShapes.seed_for(d)
		noise_shape.seed = rng.seed
		noise_shape.frequency = 0.025
		noise_detail.seed = rng.seed + 101
		noise_detail.frequency = 0.05
		var a: float = deg_to_rad(d.dock_angle_deg)
		out_dir = Vector3(sin(a), 0.0, -cos(a))  # compass bearing in local space
		side_dir = out_dir.cross(Vector3.UP)
		var has_dock: bool = (
			type == IslandData.Type.HARBOR
			or (type == IslandData.Type.HIGH and not d.dock_ids.is_empty())
		)
		var behind: Vector2 = -Vector2(out_dir.x, out_dir.z) * radius * 0.25
		var sv := Vector2(side_dir.x, side_dir.z)
		hill_center = behind + sv * rng.randf_range(0.1, 0.3) * radius
		hill2_center = behind * 0.3 - sv * rng.randf_range(0.3, 0.45) * radius
		if type == IslandData.Type.HIGH:
			hill_center = behind * 0.5 + sv * rng.randf_range(-0.1, 0.1) * radius
		cliff_phi = atan2(-out_dir.z, -out_dir.x) + rng.randf_range(-0.8, 0.8)  # away from the dock
		if has_dock:
			var phi: float = atan2(out_dir.z, out_dir.x)
			var rd: float = radius_at(phi)
			dock = DockBuilder.new()
			dock.deck_y = DockBuilder.deck_for(IslandShapes.high_water_m)
			dock.setup(out_dir, rd * DOCK_S0, _head_distance(out_dir, rd))
			dock.head_depth = DockBuilder.HEAD_DEPTH + d.dredge_m
			house_center = out_dir * rd * HOUSE_S + side_dir * HOUSE_SIDE

	func dock_builder() -> DockBuilder:
		return dock

	func radius_at(phi: float) -> float:
		return radius * (1.0 + 0.22 * noise_shape.get_noise_2d(cos(phi) * 50.0, sin(phi) * 50.0))

	func reach_m() -> float:
		return radius * 1.25 * SHELF_END_S

	func height_local(p: Vector2) -> float:
		var s: float = p.length() / radius_at(atan2(p.y, p.x))
		return height_s(s, p)

	func height_s(s: float, p: Vector2) -> float:
		var h: float
		if s >= 1.0:
			h = (
				_interp(s)
				+ noise_detail.get_noise_2d(p.x, p.y) * 0.35 * clampf((s - 1.0) * 8.0, 0.0, 1.0)
			)
			if dock != null:
				h = minf(h, dock.head_cap(p))
			return h
		var beach: float = 1.1 * pow(clampf((1.0 - s) / 0.14, 0.0, 1.0), 0.8)
		var fine: float = (
			noise_detail.get_noise_2d(p.x * 2.0, p.y * 2.0)
			* 0.15
			* clampf((1.0 - s) * 8.0, 0.0, 1.0)
		)
		if type == IslandData.Type.HIGH:
			h = _high_land(s, p, beach) + fine
		else:
			var inland_w: float = smoothstep(0.86, 0.55, s)
			var d: Vector2 = p - hill_center
			var hill: float = peak * exp(-d.length_squared() / pow(radius * 0.36, 2.0))
			var d2: Vector2 = p - hill2_center
			hill += peak * 0.55 * exp(-d2.length_squared() / pow(radius * 0.26, 2.0))
			var roll: float = (noise_detail.get_noise_2d(p.x * 0.6, p.y * 0.6) * 0.5 + 0.5) * 3.0
			if type == IslandData.Type.CAY:
				roll *= 0.25
			h = beach + inland_w * (hill + roll) + fine
		if dock != null:  # keep the ground under the pier below the deck
			var dp: float = dock.dist_to_pier(p)
			h = minf(h, lerpf(0.75, h, smoothstep(2.5, 5.5, dp)))
		return h

	func sample(p: Vector2) -> Vector3:
		var l: Vector2 = to_local(p)
		var phi: float = atan2(l.y, l.x)
		var rs: float = radius_at(phi)
		var s: float = l.length() / rs
		if s >= SHELF_END_S:
			return Vector3(-INF, IslandShapes.NO_HINT, 0.0)
		var h: float = height_s(s, l)
		var hint: int = IslandShapes.NO_HINT
		var carved: float = 0.0
		if dock != null and dock.dist_to_head(l) < DockBuilder.HEAD_CLEAR_M:
			carved = 1.0
		if type == IslandData.Type.HIGH and _cliff_weight(phi) > 0.3:
			if s > 0.9 and l.length() < rs + ROCK_BAND_M:
				hint = Seabed.CODE_ROCK
		elif s > CORAL_S.x and s < CORAL_S.y and carved == 0.0:
			var dock_phi: float = atan2(out_dir.z, out_dir.x)
			if absf(angle_difference(phi, dock_phi)) > CORAL_DOCK_CLEAR:
				if noise_detail.get_noise_2d(l.x * 0.25 + 500.0, l.y * 0.25) > CORAL_NOISE:
					hint = Seabed.CODE_CORAL
		return Vector3(h, hint, carved)

	## How far out the T-head starts: at least DOCK_S1 × the shore radius, and far enough that
	## the deepened water around it (DockBuilder.HEAD_CLEAR_M) never reaches the shore.
	func _head_distance(out: Vector3, rd: float) -> float:
		var dist: float = rd * DOCK_S1
		var clear: float = DockBuilder.HEAD_CLEAR_M + 1.0
		for i: int in 200:
			var hc: Vector2 = Vector2(out.x, out.z) * (dist + DockBuilder.HEAD_D * 0.5)
			var ok: bool = true
			for k: int in 144:
				var phi: float = TAU * k / 144.0
				var shore: Vector2 = Vector2(cos(phi), sin(phi)) * radius_at(phi)
				if shore.distance_to(hc) < clear:
					ok = false
					break
			if ok:
				return dist
			dist += 1.0
		return dist

	func _cliff_weight(phi: float) -> float:
		return smoothstep(0.9, 0.35, absf(angle_difference(phi, cliff_phi)))

	## Volcanic high island: a cone with ridges, and sea cliffs on one side.
	func _high_land(s: float, p: Vector2, beach: float) -> float:
		var d: float = (p - hill_center).length()
		var cone: float = peak * pow(clampf(1.0 - d / (radius * 1.05), 0.0, 1.0), 1.6)
		var ridges: float = absf(noise_detail.get_noise_2d(p.x * 0.5, p.y * 0.5)) * peak * 0.12
		var inland_w: float = smoothstep(0.98, 0.78, s)
		var cw: float = _cliff_weight(atan2(p.y, p.x))
		var cliff: float = cw * minf(peak * 0.3, 28.0) * smoothstep(1.0, 0.95, s)
		var roll: float = (noise_detail.get_noise_2d(p.x * 0.6, p.y * 0.6) * 0.5 + 0.5) * 3.0
		return beach * (1.0 - cw) + inland_w * (cone + ridges * (1.0 - s) + roll) + cliff

	static func _interp(x: float) -> float:
		for i: int in range(1, SEA_S.size()):
			if x <= SEA_S[i]:
				var t: float = (x - SEA_S[i - 1]) / (SEA_S[i] - SEA_S[i - 1])
				return lerpf(SEA_H[i - 1], SEA_H[i], t)
		return SEA_H[SEA_H.size() - 1]


## The main town (PoC marina.gd): a big island whose waterfront faces dock_angle_deg, a basin
## dredged flat to 4 m below chart datum behind a rock breakwater with a 40 m entrance facing
## dock_angle_deg, a cargo quay, floating walkways with 20 slips and a fuel pontoon (#91).
## Layout in (a, b) metres from the town quay: +a out to sea, +b along side_dir. The quays and
## the breakwater crest stand above the region's highest tide (IslandShapes.high_water_m).
## MarinaBuilder draws it, MarkPlacer lights it and the bake writes its docks from this layout.
class MarinaShape:
	extends HarborShape

	const QUAY_Y: float = 1.7  # lowest quay top above MSL
	const QUAY_A: float = 8.0
	const BASIN_Y: float = -4.5  # 4.0 m below chart datum in the tropics (datum 0.47 m)
	const CREST_Y: float = 2.6  # lowest breakwater crest
	const CREST_FREEBOARD_M: float = 1.2  # crest above the highest tide
	const BREAKWATER_R2: float = 18.2  # rubble mound: dry within sqrt(18.2) = 4.27 m of its line
	# Breakwater centrelines in (a, b); the 40 m entrance is the gap in the outer (east) wall.
	const BREAKWATER: Array[Vector4] = [  # segment (a0, b0) -> (a1, b1)
		Vector4(0, -108, 165, -108),
		Vector4(165, -108, 165, -20.05),
		Vector4(0, 108, 165, 108),
		Vector4(165, 108, 165, 28.55),
	]
	const ENTRANCE := Vector2(165.0, 4.25)  # centre of the gap (a, b)
	const ENTRANCE_OUT_M: float = 60.0  # DockData.entrance_point this far outside the gap
	const CARGO_QUAY := Rect2(QUAY_A, -104.0, 87.0, 24.0)  # deck: a, b, size a, size b
	## The solid part of the quay; the outer 8 m of the deck stand on piles over the basin, so
	## the seabed images (5 m pixels) keep full depth at the berths alongside.
	const CARGO_LAND := Rect2(QUAY_A, -104.0, 79.0, 16.0)
	const BREAKWATER_ROCK_M: float = 8.0
	# Floating walkways: (b, a start, a end); fingers every SLIP_W along a from FIRST_FINGER_A.
	const WALKWAYS: Array[Vector3] = [
		Vector3(-35.0, 14.0, 44.0), Vector3(5.0, 14.0, 44.0), Vector3(45.0, 14.0, 33.0)
	]
	const WALKWAY_W: float = 3.0
	const FIRST_FINGER_A: float = 20.0
	const SLIP_W: float = 5.5  # finger centre to finger centre
	const FINGER_LEN: float = 8.0
	const FINGER_W: float = 0.9
	const SLIP_BOW_GAP_M: float = 0.6  # a berthed bow stops this far off the walkway
	const BOAT_HALF_LEN: float = 4.87  # design boat (the Sloop 32 type's bow_x)
	const FREE_SLIPS: int = 6  # visitor berths (#55)
	const FLOAT_TOP_M: float = 0.5  # pontoon deck above the water
	const FUEL_DOCK := Rect2(60.0, 94.5, 24.0, 3.0)  # floating fuel pontoon (a, b, size a, size b)
	const BERTH_OFF_M: float = 2.2  # an alongside berth's centreline off the face
	const CARGO_BERTHS_A: Array[float] = [62.0, 75.0]
	const FUEL_BERTHS_A: Array[float] = [66.25, 77.75]
	const FREIGHTER_A: float = 31.0  # centre; 34 m long, 8 m beam, alongside the cargo quay
	const FREIGHTER_HALF := Vector2(4.0, 17.0)
	const APPROACH_M: float = 30.0
	## Issue #8: the biggest boat a berth takes, Vector3(length overall, beam, draft): a slip
	## (the finger and walkway fit the 9.75 m design boat), an alongside quay or pontoon berth
	## (quay berths 13 m apart, fuel pontoon berths 11.5 m apart, so each its own limit). Draft:
	## the basin's depth less 1 m.
	const SLIP_MAX := Vector3(11.0, SLIP_W - 0.8, -BASIN_Y - 1.0)
	const ALONGSIDE_MAX := Vector3(13.0, 6.0, -BASIN_Y - 1.0)
	## The fuel pontoon (60..84 m along a): berth 0 (a = 66.25) takes up to 12.5 m, from the
	## pontoon's end, berth 1 (a = 77.75) up to 10.5 m; half of each limit adds up to the 11.5 m
	## between them, so two boats at their limits do not overlap.
	const FUEL_MAX_LONG := Vector3(12.5, 6.0, -BASIN_Y - 1.0)
	const FUEL_MAX_SHORT := Vector3(10.5, 6.0, -BASIN_Y - 1.0)

	var p0 := Vector2.ZERO  # town quay origin, local
	var quay_y: float = QUAY_Y
	var crest_y: float = CREST_Y

	func _init(d: IslandData) -> void:
		super(d)
		var phi: float = atan2(out_dir.z, out_dir.x)
		p0 = Vector2(out_dir.x, out_dir.z) * radius_at(phi) * 0.92
		quay_y = maxf(QUAY_Y, IslandShapes.high_water_m + DockBuilder.DECK_FREEBOARD_M)
		crest_y = maxf(CREST_Y, IslandShapes.high_water_m + CREST_FREEBOARD_M)

	func reach_m() -> float:
		return maxf(radius * 2.4, radius + 260.0)

	func ab(p: Vector2) -> Vector2:
		var d: Vector2 = p - p0
		return Vector2(d.dot(Vector2(out_dir.x, out_dir.z)), d.dot(Vector2(side_dir.x, side_dir.z)))

	## Local point of (a, b).
	func from_ab(a: float, b: float) -> Vector2:
		return p0 + Vector2(out_dir.x, out_dir.z) * a + Vector2(side_dir.x, side_dir.z) * b

	## Local 3D point of (a, b) at height y.
	func at(a: float, b: float, y: float = 0.0) -> Vector3:
		var l: Vector2 = from_ab(a, b)
		return Vector3(l.x, y, l.y)

	## World x, z of (a, b).
	func world_ab(a: float, b: float) -> Vector2:
		var w: Vector3 = world * at(a, b)
		return Vector2(w.x, w.z)

	## Local direction of (da, db).
	func dir_ab(da: float, db: float) -> Vector3:
		return (out_dir * da + side_dir * db).normalized()

	## A berth (y = 0) at (a, b) with the bow (−Z) along (da, db).
	func berth_ab(a: float, b: float, da: float, db: float) -> Transform3D:
		return Transform3D(Basis.looking_at(dir_ab(da, db), Vector3.UP), at(a, b))

	func breakwater_dist(q: Vector2) -> float:
		var best: float = 1e9
		for seg: Vector4 in BREAKWATER:
			var s0 := Vector2(seg.x, seg.y)
			var s1 := Vector2(seg.z, seg.w)
			var sv: Vector2 = s1 - s0
			var t: float = clampf((q - s0).dot(sv) / sv.length_squared(), 0.0, 1.0)
			best = minf(best, q.distance_to(s0 + sv * t))
		return best

	## The two breakwater heads either side of the entrance (a, b): [low b, high b].
	func heads() -> Array[Vector2]:
		return [
			Vector2(BREAKWATER[1].z, BREAKWATER[1].w), Vector2(BREAKWATER[3].z, BREAKWATER[3].w)
		]

	## Dry half width of the rubble mound at the water line.
	func mound_half_m() -> float:
		return sqrt(BREAKWATER_R2)

	func height_s(s: float, p: Vector2) -> float:
		var h: float = super.height_s(s, p)
		var q: Vector2 = ab(p)
		var a: float = q.x
		var b: float = absf(q.y)
		if a <= QUAY_A:
			var tw: float = smoothstep(-120.0, -80.0, a) * (1.0 - smoothstep(118.0, 150.0, b))
			h = lerpf(h, quay_y, tw)
		else:
			h = lerpf(h, BASIN_Y - data.dredge_m, _basin_weight(q))
			if CARGO_LAND.has_point(q):
				h = quay_y
		if a > -5.0:
			var d: float = breakwater_dist(q)
			h = maxf(h, crest_y * (1.0 - d * d / BREAKWATER_R2))
		return h

	func sample(p: Vector2) -> Vector3:
		var v: Vector3 = super.sample(p)
		var q: Vector2 = ab(to_local(p))
		if q.x > -5.0 and breakwater_dist(q) < BREAKWATER_ROCK_M:
			v.y = Seabed.CODE_ROCK
		elif q.x > QUAY_A and _basin_weight(q) > 0.5:
			v.y = Seabed.CODE_MUD
			v.z = 1.0
		elif v.y == Seabed.CODE_CORAL and q.x > -150.0 and q.x < 260.0 and absf(q.y) < 220.0:
			v.y = IslandShapes.NO_HINT  # no coral in the harbour approach
		return v

	func _basin_weight(q: Vector2) -> float:
		return (1.0 - smoothstep(112.0, 128.0, absf(q.y))) * (1.0 - smoothstep(172.0, 190.0, q.x))

	# ------------------------------------------------------------ layout (#91)

	## Finger centres (a, b) of every walkway, both sides.
	func fingers() -> Array[Vector2]:
		var out: Array[Vector2] = []
		for w: Vector3 in WALKWAYS:
			var a: float = FIRST_FINGER_A
			while a <= w.z - 1.0:
				for sgn: float in [-1.0, 1.0]:
					out.append(Vector2(a, w.x + sgn * (WALKWAY_W * 0.5 + FINGER_LEN * 0.5)))
				a += SLIP_W
		return out

	## Every slip (local, y = 0, bow −Z toward its walkway), walkway by walkway.
	func slips() -> Array[Transform3D]:
		var out: Array[Transform3D] = []
		var off: float = WALKWAY_W * 0.5 + SLIP_BOW_GAP_M + BOAT_HALF_LEN
		for w: Vector3 in WALKWAYS:
			var a: float = FIRST_FINGER_A
			while a + SLIP_W <= w.z - 1.0 + 0.01:
				for sgn: float in [-1.0, 1.0]:
					out.append(berth_ab(a + SLIP_W * 0.5, w.x + sgn * off, 0.0, -sgn))
				a += SLIP_W
		return out

	## Indices into slips() of the FREE_SLIPS visitor berths (seeded); the rest hold boats.
	func free_slips() -> PackedInt32Array:
		var n: int = slips().size()
		var order: Array[int] = []
		for i: int in n:
			order.append(i)
		var rng := RandomNumberGenerator.new()
		rng.seed = IslandShapes.seed_for(data) + 66
		for i: int in range(n - 1, 0, -1):  # Fisher-Yates with the island's own seed
			var j: int = rng.randi_range(0, i)
			var t: int = order[i]
			order[i] = order[j]
			order[j] = t
		var out := PackedInt32Array(order.slice(0, mini(FREE_SLIPS, n)))
		out.sort()
		return out

	## Cargo quay berths alongside its face (bow toward the town, −a).
	func cargo_berths() -> Array[Transform3D]:
		var out: Array[Transform3D] = []
		var b: float = CARGO_QUAY.end.y + BERTH_OFF_M
		for a: float in CARGO_BERTHS_A:
			out.append(berth_ab(a, b, -1.0, 0.0))
		return out

	## Fuel pontoon berths along its basin face (bow toward the town, −a).
	func fuel_berths() -> Array[Transform3D]:
		var out: Array[Transform3D] = []
		var b: float = FUEL_DOCK.position.y - BERTH_OFF_M
		for a: float in FUEL_BERTHS_A:
			out.append(berth_ab(a, b, -1.0, 0.0))
		return out

	## The freighter moored alongside the cargo quay (local, y = 0, bow −Z out to sea).
	func freighter_xf() -> Transform3D:
		return berth_ab(FREIGHTER_A, CARGO_QUAY.end.y + FREIGHTER_HALF.x + 0.3, 1.0, 0.0)

	## Local point APPROACH_M off a berth line, inside the basin: (a, b) of the line's centre
	## and the direction (da, db) away from the berth face.
	func approach_ab(a: float, b: float, da: float, db: float) -> Vector2:
		return from_ab(a + da * APPROACH_M, b + db * APPROACH_M)

	func entrance_local() -> Vector2:
		return from_ab(ENTRANCE.x + ENTRANCE_OUT_M, ENTRANCE.y)


## Ring reef around a lagoon (PoC atoll.gd): motus on the ring, a deep pass facing
## dock_angle_deg (compass), a guaranteed motu on the north side (the lighthouse, #91) and
## patch reefs in the lagoon.
class AtollShape:
	extends Shape

	const PASS_HALF: float = 14.0  # half width of the full-depth part of the pass (m) ...
	const PASS_EDGE_HALF: float = 30.0  # ... widening to this at the reef edges (#91)
	const PASS_TAPER_M: float = 12.0  # shoaling to the reef over this beyond the deep part
	const PASS_DEPTH: float = 6.5
	const REEF_IN: float = 26.0  # reef flat width on the lagoon side of the ring line
	const REEF_OUT: float = 10.0  # reef flat width on the ocean side
	const REEF_SLOPE_M: float = 25.0  # coral down the outer slope this far past the flat
	const LAGOON_DEPTH: float = 7.5  # 6-9 m with the noise
	const LIGHT_MOTU_W: float = 30.0
	const ANCHORAGE_M: float = 120.0  # anchorage offset from the centre toward the pass
	const PATCHES: int = 10
	const MOORING_FIELD_KEEP_M: float = 75.0
	const PRACTICE_KEEP_M: float = 140.0  # the 200 m practice triangle (#91) stays clear
	const LIGHTHOUSE_IN_M: float = 9.0  # the lighthouse stands this far inside the ring line

	var radius: float = 240.0
	var pass_dir := Vector2.RIGHT  # local, out to sea through the pass
	var pass_phi: float = 0.0
	var north_phi: float = -PI * 0.5
	var patches: Array[Vector3] = []  # x, radius, z
	var noise_shape := FastNoiseLite.new()
	var noise_detail := FastNoiseLite.new()
	var noise_motu := FastNoiseLite.new()

	func _init(d: IslandData) -> void:
		super(d)
		radius = clampf(d.radius_m, 120.0, 600.0)
		seg_mult = 4
		var sd: int = IslandShapes.seed_for(d)
		noise_shape.seed = sd
		noise_shape.frequency = 0.03
		noise_detail.seed = sd + 11
		noise_detail.frequency = 0.05
		noise_motu.seed = sd + 23
		noise_motu.frequency = 0.035
		var pa: float = deg_to_rad(d.dock_angle_deg)
		pass_dir = Vector2(sin(pa), -cos(pa))
		pass_phi = atan2(pass_dir.y, pass_dir.x)
		_place_patches(sd)

	func radius_at(phi: float) -> float:
		return radius * (1.0 + 0.05 * noise_shape.get_noise_2d(cos(phi) * 40.0, sin(phi) * 40.0))

	func reach_m() -> float:
		return radius + 80.0

	## Local point of the lagoon anchorage.
	func anchorage_local() -> Vector2:
		return pass_dir * ANCHORAGE_M

	func height_local(p: Vector2) -> float:
		var th: float = atan2(p.y, p.x)
		var rr: float = radius_at(th)
		var d: float = p.length() - rr
		var n: float = noise_detail.get_noise_2d(p.x * 0.15, p.y * 0.15)
		var h: float
		if d > REEF_OUT:
			h = maxf(-1.0 - (d - REEF_OUT) * 1.1, -40.0)
		elif d > -REEF_IN:
			h = -1.0 + n * 0.35 - maxf(d - 4.0, 0.0) * 0.05
		else:
			h = lerpf(-0.9, -LAGOON_DEPTH, smoothstep(-REEF_IN, -REEF_IN - 30.0, d)) + n * 0.6
		# Motus: sandy islets on the reef flat.
		var arc: float = _arc(th, pass_phi, rr)
		var m: float = smoothstep(
			-0.12, 0.18, noise_motu.get_noise_2d(cos(th) * 60.0, sin(th) * 60.0)
		)
		m *= smoothstep(40.0, 75.0, absf(arc))
		m = maxf(m, exp(-pow(_arc(th, north_phi, rr) / LIGHT_MOTU_W, 2.0)))
		var b: float = clampf(1.0 - absf(d + 9.0) / 13.0, 0.0, 1.0)
		b = b * b * (3.0 - 2.0 * b)
		h = lerpf(h, 1.9 + n * 0.5, b * m)
		# The pass: deep water through the reef.
		h = lerpf(h, minf(h, -PASS_DEPTH + n * 0.4), _pass_weight(arc, d))
		# Patch reefs in the lagoon.
		for pr: Vector3 in patches:
			var dist: float = Vector2(p.x - pr.x, p.y - pr.z).length() / pr.y
			if dist < 1.6:
				h = maxf(h, -0.9 - dist * dist * 3.0 + n * 0.3)
		return h

	func sample(p: Vector2) -> Vector3:
		var l: Vector2 = to_local(p)
		var h: float = height_local(l)
		var th: float = atan2(l.y, l.x)
		var rr: float = radius_at(th)
		var d: float = l.length() - rr
		var pw: float = _pass_weight(_arc(th, pass_phi, rr), d)
		var hint: int = Seabed.CODE_SAND if d < REEF_OUT else IslandShapes.NO_HINT
		if pw < 0.5 and d > -REEF_IN and d < REEF_OUT + REEF_SLOPE_M:
			hint = Seabed.CODE_CORAL
		for pr: Vector3 in patches:
			if Vector2(l.x - pr.x, l.y - pr.z).length() < pr.y * 1.3:
				hint = Seabed.CODE_CORAL
		var carved: float = 1.0 if d < REEF_OUT else 0.0  # outside the ring the shelf rules
		return Vector3(h, hint, carved)

	func _arc(th: float, phi: float, rr: float) -> float:
		return wrapf(th - phi, -PI, PI) * rr

	## 1 in the deep pass, 0 on the reef: PASS_HALF either side of the centreline in the middle of
	## the reef flat, PASS_EDGE_HALF at its edges (28 m wide, 60 m at the edges).
	func _pass_weight(arc: float, d: float) -> float:
		var half: float = pass_half_at(d)
		return (
			smoothstep(half + PASS_TAPER_M, half, absf(arc))
			* smoothstep(-REEF_IN - 40.0, -REEF_IN, d)
		)

	## Half width of the deep pass at d metres outside the ring line.
	func pass_half_at(d: float) -> float:
		var mid: float = (REEF_OUT - REEF_IN) * 0.5
		var t: float = clampf(absf(d - mid) / ((REEF_OUT + REEF_IN) * 0.5), 0.0, 1.0)
		return lerpf(PASS_HALF, PASS_EDGE_HALF, t * t)

	## The side of the pass that is to port entering from sea (local, unit): +side.
	func side_dir() -> Vector2:
		return Vector2(-pass_dir.y, pass_dir.x)

	## Lagoon radius used for the layout (inside the reef flat).
	func lagoon_r() -> float:
		return radius - REEF_IN - 30.0

	## Centre of the mooring field (local): the sand nearest the pass, beside the channel.
	func mooring_field_local() -> Vector2:
		return pass_dir * (lagoon_r() - 50.0) + side_dir() * 55.0

	## Centre of the practice area (local).
	func practice_local() -> Vector2:
		return pass_dir * lagoon_r() * 0.25 - side_dir() * lagoon_r() * 0.25

	## The lighthouse on the northern motu (local).
	func lighthouse_local() -> Vector2:
		var r: float = radius_at(north_phi) - LIGHTHOUSE_IN_M
		return Vector2(cos(north_phi), sin(north_phi)) * r

	## Local point on the ring line (d = 0) at local angle th, plus out metres outward.
	func ring_point(th: float, out: float) -> Vector2:
		return Vector2(cos(th), sin(th)) * (radius_at(th) + out)

	## Arc length (m) along the ring from the pass centreline at local angle th.
	func pass_arc(th: float) -> float:
		return _arc(th, pass_phi, radius_at(th))

	## Patch reefs clear of the mooring field, practice area, anchorages and the pass channel.
	func _place_patches(sd: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = sd
		var side: Vector2 = side_dir()
		var lr: float = lagoon_r()
		var mf: Vector2 = mooring_field_local()
		var pc: Vector2 = practice_local()
		var anch: Vector2 = -pass_dir * lr * 0.35 + side * lr * 0.35
		var keep: Array[Vector3] = [
			Vector3(mf.x, mf.y, MOORING_FIELD_KEEP_M),
			Vector3(pc.x, pc.y, PRACTICE_KEEP_M),
			Vector3(anch.x, anch.y, 70.0),
			Vector3(anchorage_local().x, anchorage_local().y, 110.0),
		]
		patches.clear()
		var tries: int = 0
		while patches.size() < PATCHES and tries < 400:
			tries += 1
			var a: float = rng.randf() * TAU
			var r: float = sqrt(rng.randf()) * (lr - 25.0)
			var q := Vector2(cos(a) * r, sin(a) * r)
			var ok: bool = true
			for k: Vector3 in keep:
				if q.distance_to(Vector2(k.x, k.y)) < k.z:
					ok = false
			if q.dot(pass_dir) > 0.0 and absf(q.dot(side)) < 40.0:
				ok = false  # the channel from the pass
			for pr: Vector3 in patches:
				if Vector2(q.x - pr.x, q.y - pr.z).length() < 45.0:
					ok = false
			if ok:
				patches.append(Vector3(q.x, rng.randf_range(9.0, 18.0), q.y))


## Cold-water island (#74, PoC northwest.gd SAN_JUANS): rounded granite domes and knolls,
## rocky ledges with pebble beaches between them, steep rocky shores under water with kelp, and
## an optional cargo dock (dock_ids) facing dock_angle_deg on a short pier. Big islands (up to
## 1000 m) are lobed and bayed; the region shelf (RegionData.shelf_*) shapes the water beyond.
class RockyFirShape:
	extends Shape

	const ROCK_SLOPE: float = 0.45  # under water, m down per m out (rocky shore)
	const BEACH_SLOPE: float = 0.12  # ... off a beach, for its first BEACH_RUN_M
	const BEACH_RUN_M: float = 40.0
	const ELONGATION: float = 0.25  # the outline stretched along a seeded axis
	const ROCK_BAND_M: float = 12.0  # rock bottom this far out from a rocky shore ...
	const KELP_BAND_M: float = 50.0  # ... then kelp (weed) to here, where the noise allows
	const BEACH_SAND_M: float = 25.0
	const LEDGE_M: float = 3.0  # a rocky shore rises this high within a few metres
	const BEACH_TOP_M: float = 1.2
	const PIER_IN_M: float = 8.0  # the pier starts this far inland
	const HEAD_OUT_M: float = 26.0  # the T-head starts at least this far out from the shore
	const YARD_M: float = 12.0  # a level yard by the pier for the dock cabin
	const YARD_Y: float = 2.4

	var radius: float = 300.0
	var peak: float = 40.0
	var dock: DockBuilder  # null: no dock
	var out_dir := Vector3.FORWARD  # local, toward the dock
	var side_dir := Vector3.RIGHT
	var house_center := Vector3(1e5, 0, 1e5)
	var axis_phi: float = 0.0  # the long axis of the outline (local angle)
	var noise_shape := FastNoiseLite.new()
	var noise_lobe := FastNoiseLite.new()
	var noise_hill := FastNoiseLite.new()
	var noise_detail := FastNoiseLite.new()
	var noise_beach := FastNoiseLite.new()
	var noise_kelp := FastNoiseLite.new()

	func _init(d: IslandData) -> void:
		super(d)
		radius = clampf(d.radius_m, 15.0, 1000.0)
		peak = clampf(d.peak_height_m, 0.0, 120.0)
		var sd: int = IslandShapes.seed_for(d)
		noise_shape.seed = sd
		noise_shape.frequency = 0.025
		noise_lobe.seed = sd + 7
		noise_lobe.frequency = 0.06
		noise_hill.seed = sd + 13
		noise_hill.fractal_octaves = 3
		noise_hill.frequency = 1.6 / maxf(radius, 30.0)
		noise_detail.seed = sd + 101
		noise_detail.frequency = 0.05
		noise_beach.seed = sd + 29
		noise_beach.frequency = 0.06
		noise_kelp.seed = sd + 37
		noise_kelp.frequency = 0.03
		var arng := RandomNumberGenerator.new()
		arng.seed = sd + 3
		axis_phi = arng.randf() * PI
		var a: float = deg_to_rad(d.dock_angle_deg)
		out_dir = Vector3(sin(a), 0.0, -cos(a))
		side_dir = out_dir.cross(Vector3.UP)
		if not d.dock_ids.is_empty():
			var phi: float = atan2(out_dir.z, out_dir.x)
			var rd: float = radius_at(phi)
			dock = DockBuilder.new()
			dock.deck_y = DockBuilder.deck_for(IslandShapes.high_water_m)
			dock.setup(out_dir, rd - PIER_IN_M, _head_distance(rd))
			dock.head_depth = DockBuilder.HEAD_DEPTH + d.dredge_m
			house_center = out_dir * (rd - PIER_IN_M - 6.0) + side_dir * (YARD_M * 0.9)

	func dock_builder() -> DockBuilder:
		return dock

	func radius_at(phi: float) -> float:
		var c := Vector2(cos(phi), sin(phi))
		var lobes: float = (
			0.3 * noise_shape.get_noise_2d(c.x * 50.0, c.y * 50.0)
			+ 0.14 * noise_lobe.get_noise_2d(c.x * 60.0, c.y * 60.0)
			+ ELONGATION * cos(2.0 * (phi - axis_phi))
		)
		return radius * maxf(1.0 + lobes, 0.3)

	func reach_m() -> float:
		return radius * 1.8 + 100.0

	## 0 rocky shore .. 1 pebble beach, by the angle round the island.
	func beach_weight(phi: float) -> float:
		var n: float = noise_beach.get_noise_2d(cos(phi) * 40.0, sin(phi) * 40.0)
		return smoothstep(0.12, 0.3, n)

	## True where the shape stands for the meadow look (a south-facing slope, #74).
	func meadow(p: Vector2) -> bool:
		return noise_detail.get_noise_2d(p.x * 0.35 + 900.0, p.y * 0.35) > 0.12

	func height_local(p: Vector2) -> float:
		var phi: float = atan2(p.y, p.x)
		var rs: float = radius_at(phi)
		var d: float = p.length() - rs  # metres outside the shore line
		var bw: float = beach_weight(phi)
		var fine: float = noise_detail.get_noise_2d(p.x, p.y)
		var h: float
		if d >= 0.0:
			var near: float = minf(d, BEACH_RUN_M)
			var beach: float = near * BEACH_SLOPE + (d - near) * ROCK_SLOPE
			h = -lerpf(d * ROCK_SLOPE, beach, bw) - 0.3
			h = maxf(h, -80.0) + fine * 0.4 * clampf(d / 10.0, 0.0, 1.0)
		else:
			var t: float = -d
			var rock: float = LEDGE_M * pow(clampf(t / 6.0, 0.0, 1.0), 0.6) + t * 0.05
			var beach: float = BEACH_TOP_M * pow(clampf(t / (rs * 0.06 + 10.0), 0.0, 1.0), 0.8)
			var shore: float = lerpf(rock, beach, bw)
			var w: float = smoothstep(0.0, maxf(rs * 0.55, 15.0), t)
			var hill: float = noise_hill.get_noise_2d(p.x, p.y) * 0.5 + 0.5
			var knob: float = absf(noise_detail.get_noise_2d(p.x * 0.4, p.y * 0.4))
			h = shore + peak * w * (0.35 + 0.75 * hill) + knob * minf(peak * 0.12, 6.0) * w
			h += fine * 0.3
		if dock != null:
			h = minf(h, dock.head_cap(p))
			var dp: float = dock.dist_to_pier(p)
			h = minf(h, lerpf(0.75, h, smoothstep(2.5, 5.5, dp)))
			var yd: float = p.distance_to(Vector2(house_center.x, house_center.z))
			if yd < YARD_M * 1.6:
				h = lerpf(YARD_Y, h, smoothstep(YARD_M, YARD_M * 1.6, yd))
		return h

	func sample(p: Vector2) -> Vector3:
		var l: Vector2 = to_local(p)
		var phi: float = atan2(l.y, l.x)
		var d: float = l.length() - radius_at(phi)
		if d > reach_m() - radius:
			return Vector3(-INF, IslandShapes.NO_HINT, 0.0)
		var h: float = height_local(l)
		var hint: int = IslandShapes.NO_HINT
		var carved: float = 0.0
		if dock != null and dock.dist_to_head(l) < DockBuilder.HEAD_CLEAR_M:
			carved = 1.0
		elif d >= 0.0:
			var bw: float = beach_weight(phi)
			if bw >= 0.5:
				if d < BEACH_SAND_M:
					hint = Seabed.CODE_SAND
			elif d < ROCK_BAND_M:
				hint = Seabed.CODE_ROCK
			elif d < KELP_BAND_M and noise_kelp.get_noise_2d(l.x, l.y) > -0.25:
				hint = Seabed.CODE_WEED
		return Vector3(h, hint, carved)

	## The T-head far enough out that the dredged water round it never reaches the shore.
	func _head_distance(rd: float) -> float:
		var dist: float = rd + HEAD_OUT_M
		var clear: float = DockBuilder.HEAD_CLEAR_M + 1.0
		for i: int in 300:
			var hc: Vector2 = Vector2(out_dir.x, out_dir.z) * (dist + DockBuilder.HEAD_D * 0.5)
			var ok: bool = true
			for k: int in 180:
				var phi: float = TAU * k / 180.0
				var shore: Vector2 = Vector2(cos(phi), sin(phi)) * radius_at(phi)
				if shore.distance_to(hc) < clear:
					ok = false
					break
			if ok:
				return dist
			dist += 1.0
		return dist


## A fjord (#74, PoC northwest.gd INSIDE_PASSAGE): a block of mountains 300-600 m high
## (peak_height_m) cut by a long inlet. position is the block's centre, rotation_deg the inlet's
## heading from its mouth to its head, radius_m half the inlet's length. Local frame: −Z runs
## up the inlet, +X is its right-hand side. A narrows at the mouth, a glacier tongue filling the
## valley at the head with an ice cliff at the water, and a village dock (Ice Bay) on the wall
## dock_angle_deg names (90 right, 270 left) near the head.
class FjordShape:
	extends Shape

	const MOUTH_HALF_W: float = 250.0  # the narrows: 500 m wide
	const INNER_HALF_W: float = 360.0
	const HEAD_TAPER: float = 0.72
	const WALL_SLOPE: float = 0.75  # up the walls, m per m
	const SEA_SLOPE: float = 1.1  # down the walls under water
	const INLET_DEPTH_M: float = 65.0
	const SILL_DEPTH_M: float = 30.0  # over the narrows' sill
	const MORAINE_DEPTH_M: float = 22.0  # off the glacier face
	const FACE_FROM_HEAD_M: float = 250.0  # the glacier face, this far short of the head
	const ICE_CLIFF_M: float = 24.0
	const ICE_RISE: float = 0.12  # the glacier surface climbs this per m up the valley
	const LAND_HALF_W: float = 1500.0  # the block's half width across the inlet
	const LAND_BEHIND_M: float = 150.0  # the block starts this far seaward of the mouth
	const OUTER_SLOPE: float = 0.5
	const RIDGE_MIN_M: float = 300.0
	const SNOWLINE_M: float = 450.0
	const TREELINE_M: float = 340.0
	const VILLAGE_FROM_HEAD_M: float = 650.0
	const VILLAGE_M: float = 120.0  # flat ground round the village, a shallow bay before it
	const BAY_SLOPE: float = 0.12  # the bay's floor, m down per m out from the beach
	const ROCK_BAND_M: float = 4.0  # rock bottom along the walls, then kelp to KELP_BAND_M
	const KELP_BAND_M: float = 14.0
	const ICE_FIELD_M: float = 600.0  # floating ice within this of the face
	const MOUTH_CHANNEL_M: float = 400.0  # the mouth's channel runs this far out to sea

	var half_len: float = 1500.0
	var peak: float = 600.0
	var dock: DockBuilder
	var village := Vector2.ZERO  # local shore point of the village
	var village_side: float = 1.0  # +1 right wall, −1 left wall
	var house_center := Vector3(1e5, 0, 1e5)
	var noise_ridge := FastNoiseLite.new()
	var noise_detail := FastNoiseLite.new()
	var noise_edge := FastNoiseLite.new()

	func _init(d: IslandData) -> void:
		super(d)
		half_len = clampf(d.radius_m, 600.0, 2500.0)
		peak = clampf(d.peak_height_m, RIDGE_MIN_M, 800.0)
		seg_mult = 1
		var sd: int = IslandShapes.seed_for(d)
		noise_ridge.seed = sd
		noise_ridge.fractal_type = FastNoiseLite.FRACTAL_FBM
		noise_ridge.fractal_octaves = 4
		noise_ridge.frequency = 0.0012
		noise_detail.seed = sd + 7
		noise_detail.frequency = 0.012
		noise_edge.seed = sd + 19
		noise_edge.frequency = 0.0025
		village_side = -1.0 if fposmod(d.dock_angle_deg, 360.0) > 180.0 else 1.0
		var tv: float = length() - VILLAGE_FROM_HEAD_M
		var cx: float = centre_x(tv) + village_side * half_width(tv)
		village = Vector2(cx, -(tv - half_len))
		if not d.dock_ids.is_empty():
			var out := Vector3(-village_side, 0.0, 0.0)
			var base := Vector3(village.x, 0.0, village.y)
			dock = DockBuilder.new()
			dock.deck_y = DockBuilder.deck_for(IslandShapes.high_water_m)
			dock.setup(out, -6.0, 32.0, base)
			dock.head_depth = DockBuilder.HEAD_DEPTH + d.dredge_m
			house_center = base + Vector3(village_side * 22.0, 0.0, 14.0)

	func dock_builder() -> DockBuilder:
		return dock

	func dock_heading_deg() -> float:
		var d: Vector3 = world.basis * dock.dir
		return fposmod(rad_to_deg(atan2(d.x, -d.z)), 360.0)

	func length() -> float:
		return half_len * 2.0

	## Metres up the inlet from its mouth at local p.
	func along(p: Vector2) -> float:
		return -p.y + half_len

	## The inlet's centreline offset (local x) and half width at t metres up from the mouth.
	func centre_x(t: float) -> float:
		return 70.0 * sin(t / 520.0 + 0.6) * smoothstep(0.0, 400.0, t)

	func half_width(t: float) -> float:
		var w: float = MOUTH_HALF_W + (INNER_HALF_W - MOUTH_HALF_W) * smoothstep(250.0, 800.0, t)
		w += 40.0 * noise_edge.get_noise_1d(t * 2.0) * smoothstep(250.0, 600.0, t)
		return w * lerpf(1.0, HEAD_TAPER, smoothstep(length() - 900.0, face_t(), t))

	func face_t() -> float:
		return length() - FACE_FROM_HEAD_M

	## Metres from local p to the inlet's wall: + on land, − in the inlet's water.
	func inlet_edge(p: Vector2) -> float:
		var t: float = along(p)
		return absf(p.x - centre_x(t)) - half_width(t)

	## Metres inside the block's outer coast (+ inside).
	func outer_edge(p: Vector2) -> float:
		var t: float = along(p)
		var hw: float = LAND_HALF_W + 160.0 * noise_edge.get_noise_1d(t + 3000.0)
		var behind: float = t + LAND_BEHIND_M + 90.0 * noise_edge.get_noise_1d(p.x - 5000.0)
		return minf(hw - absf(p.x), behind)

	func on_glacier(p: Vector2) -> bool:
		return along(p) > face_t() and inlet_edge(p) < 8.0

	func radius_at(_phi: float) -> float:
		return LAND_HALF_W

	func reach_m() -> float:
		return Vector2(half_len + 900.0, LAND_HALF_W + 400.0).length()

	func height_local(p: Vector2) -> float:
		var t: float = along(p)
		var e_out: float = outer_edge(p)
		var bumps: float = noise_detail.get_noise_2d(p.x * 3.0, p.y * 3.0) * 10.0
		var e_in: float = inlet_edge(p)
		if e_out <= 0.0:
			var sea: float = maxf(e_out * OUTER_SLOPE, -60.0) + bumps * 0.05
			if e_in < 0.0:  # the channel into the mouth runs on out to sea
				sea = minf(sea, maxf(e_in * SEA_SLOPE, -SILL_DEPTH_M))
			return sea
		if t > face_t() and e_in < 8.0:  # the glacier fills the valley at the head
			var ice: float = ICE_CLIFF_M + (t - face_t()) * ICE_RISE + bumps * 0.25
			return lerpf(
				ice, _land(p, minf(e_out, maxf(e_in, 0.0)), bumps), smoothstep(-4.0, 8.0, e_in)
			)
		if e_in < 0.0:  # the inlet's water (its channel runs out through the block's edge)
			var h: float = maxf(e_in * SEA_SLOPE, -INLET_DEPTH_M) + bumps * 0.15
			h = maxf(h, -lerpf(SILL_DEPTH_M, INLET_DEPTH_M, smoothstep(150.0, 450.0, t)))
			h = maxf(
				h, -lerpf(INLET_DEPTH_M, MORAINE_DEPTH_M, smoothstep(face_t() - 300.0, face_t(), t))
			)
			h = _village(p, h)
			return minf(h, dock.head_cap(p)) if dock != null else h
		var land: float = _land(p, minf(e_in, e_out), bumps)
		land = _village(p, land)
		if dock != null:
			var dp: float = dock.dist_to_pier(p)
			land = minf(land, lerpf(0.75, land, smoothstep(2.5, 5.5, dp)))
		return land

	## Mountain ground e metres in from the nearest water.
	func _land(p: Vector2, e: float, bumps: float) -> float:
		var m01: float = noise_ridge.get_noise_2d(p.x, p.y) * 0.5 + 0.5
		var ceiling: float = RIDGE_MIN_M + (peak - RIDGE_MIN_M) * m01
		return minf(e * WALL_SLOPE, ceiling) + bumps * minf(e / 40.0, 1.0) + 0.5

	## h with the village's level ground (gently rising inland) and the shallow bay before it
	## blended in near the village.
	func _village(p: Vector2, h: float) -> float:
		var dv: float = p.distance_to(village)
		if dv > VILLAGE_M * 1.6:
			return h
		var inland: float = (p.x - village.x) * village_side
		var flat: float = 1.8 + maxf(inland, 0.0) * 0.06
		if inland < 0.0:
			flat = 1.8 + inland * BAY_SLOPE  # the beach and the bay in front of the village
		return lerpf(flat, h, smoothstep(VILLAGE_M, VILLAGE_M * 1.6, dv))

	func sample(p: Vector2) -> Vector3:
		var l: Vector2 = to_local(p)
		var h: float = height_local(l)
		var hint: int = IslandShapes.NO_HINT
		var carved: float = 0.0
		var e_out: float = outer_edge(l)
		var e_in: float = -inlet_edge(l)
		if e_out > 0.0 and e_in > 0.0 and h <= 0.0:
			carved = 1.0  # steep walls: the inlet keeps its own depth, no regional shelf
			if dock != null and dock.dist_to_head(l) < DockBuilder.HEAD_CLEAR_M:
				pass
			elif e_in < ROCK_BAND_M:
				hint = Seabed.CODE_ROCK
			elif e_in < KELP_BAND_M:
				hint = Seabed.CODE_WEED
		elif e_out <= 0.0 and h <= 0.0:
			if e_in > 0.0 and e_out > -MOUTH_CHANNEL_M:
				carved = 1.0  # the channel off the mouth keeps its depth too
			if -e_out < ROCK_BAND_M * 2.0:
				hint = Seabed.CODE_ROCK
			elif -e_out < KELP_BAND_M * 2.0:
				hint = Seabed.CODE_WEED
		return Vector3(h, hint, carved)
