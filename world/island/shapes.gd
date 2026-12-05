class_name IslandShapes
extends RefCounted
## Pure height functions for every island type (ticket 54): the single source of an island's
## shape, above and below the water. `Island` builds its terrain from these, the region bake
## (tools/bake_region.gd) samples them into the depth and bottom images, and ticket 66's builders
## call them too. HARBOR, CAY and HIGH come from ticket 18's island; ATOLL and MARINA are ported
## from the proof of concept (poc/scripts/island/atoll.gd, marina.gd).
##
## Shapes are region data: they use a fixed seed (BASE_SEED + IslandData.seed), never the game
## seed, so the editor, the bake and the game all see the same island.

## Bump when a shape function changes; the region file stores the version it was baked with.
const VERSION: int = 1
## The default Game seed (1234) + Game.RNG_ISLANDS (303), as ticket 18's editor preview used.
const BASE_SEED: int = 1537

const NO_HINT: int = -1

static var _cache: Dictionary = {}  # IslandData -> Shape


static func seed_for(d: IslandData) -> int:
	return BASE_SEED + d.seed


## A fresh shape for d (not cached: the editor changes data on the fly).
static func make(d: IslandData) -> Shape:
	match d.type:
		IslandData.Type.ATOLL:
			return AtollShape.new(d)
		IslandData.Type.MARINA:
			return MarinaShape.new(d)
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

	## (height, bottom hint (Seabed.CODE_*, or NO_HINT), carved (1: the island's own depth
	## wins over the regional shelf here)) at world point p. Height −INF: no say here.
	func sample(p: Vector2) -> Vector3:
		var l: Vector2 = to_local(p)
		return Vector3(height_local(l), NO_HINT, 0.0)


## HARBOR, CAY and HIGH (ticket 18), and MARINA's base island.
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
			dock.setup(out_dir, rd * DOCK_S0, _head_distance(out_dir, rd))
			house_center = out_dir * rd * HOUSE_S + side_dir * HOUSE_SIDE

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
## dredged to 4 m behind a rock breakwater, and a cargo quay. Layout in (a, b) metres from the
## town quay: +a out to sea, +b along side_dir.
class MarinaShape:
	extends HarborShape

	const QUAY_Y: float = 1.7
	const QUAY_A: float = 8.0
	const BASIN_Y: float = -4.5
	# Breakwater centrelines in (a, b); the entrance is between the north and east arm ends.
	const BREAKWATER: Array[Vector4] = [  # segment (a0, b0) -> (a1, b1)
		Vector4(0, -108, 165, -108),
		Vector4(165, -108, 165, 45),
		Vector4(0, 108, 115, 108),
	]
	const CARGO_QUAY := Rect2(QUAY_A, -104.0, 87.0, 24.0)  # a, b, size a, size b
	const BREAKWATER_ROCK_M: float = 8.0

	var p0 := Vector2.ZERO  # town quay origin, local

	func _init(d: IslandData) -> void:
		super(d)
		var phi: float = atan2(out_dir.z, out_dir.x)
		p0 = Vector2(out_dir.x, out_dir.z) * radius_at(phi) * 0.92

	func reach_m() -> float:
		return maxf(radius * 2.4, radius + 260.0)

	func ab(p: Vector2) -> Vector2:
		var d: Vector2 = p - p0
		return Vector2(d.dot(Vector2(out_dir.x, out_dir.z)), d.dot(Vector2(side_dir.x, side_dir.z)))

	## Local point of (a, b).
	func from_ab(a: float, b: float) -> Vector2:
		return p0 + Vector2(out_dir.x, out_dir.z) * a + Vector2(side_dir.x, side_dir.z) * b

	func breakwater_dist(q: Vector2) -> float:
		var best: float = 1e9
		for seg: Vector4 in BREAKWATER:
			var s0 := Vector2(seg.x, seg.y)
			var s1 := Vector2(seg.z, seg.w)
			var sv: Vector2 = s1 - s0
			var t: float = clampf((q - s0).dot(sv) / sv.length_squared(), 0.0, 1.0)
			best = minf(best, q.distance_to(s0 + sv * t))
		return best

	func height_s(s: float, p: Vector2) -> float:
		var h: float = super.height_s(s, p)
		var q: Vector2 = ab(p)
		var a: float = q.x
		var b: float = absf(q.y)
		if a <= QUAY_A:
			var tw: float = smoothstep(-120.0, -80.0, a) * (1.0 - smoothstep(118.0, 150.0, b))
			h = lerpf(h, QUAY_Y, tw)
		else:
			h = lerpf(h, minf(h, BASIN_Y), _basin_weight(q))
			if CARGO_QUAY.has_point(q):
				h = QUAY_Y
		if a > -5.0:
			var d: float = breakwater_dist(q)
			h = maxf(h, 2.6 - d * d / 7.0)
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


## Ring reef around a lagoon (PoC atoll.gd): motus on the ring, a deep pass facing
## dock_angle_deg (compass), a guaranteed motu on the north side (the lighthouse, ticket 66) and
## patch reefs in the lagoon.
class AtollShape:
	extends Shape

	const PASS_HALF: float = 14.0  # half width of the full-depth part of the pass (m)
	const PASS_DEPTH: float = 6.5
	const REEF_IN: float = 26.0  # reef flat width on the lagoon side of the ring line
	const REEF_OUT: float = 10.0  # reef flat width on the ocean side
	const REEF_SLOPE_M: float = 25.0  # coral down the outer slope this far past the flat
	const LAGOON_DEPTH: float = 7.5  # 6-9 m with the noise
	const LIGHT_MOTU_W: float = 30.0
	const ANCHORAGE_M: float = 120.0  # anchorage offset from the centre toward the pass
	const PATCHES: int = 10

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

	func _pass_weight(arc: float, d: float) -> float:
		return (
			smoothstep(PASS_HALF + 12.0, PASS_HALF, absf(arc))
			* smoothstep(-REEF_IN - 40.0, -REEF_IN, d)
		)

	## Patch reefs clear of the mooring field, practice area, anchorages and the pass channel.
	func _place_patches(sd: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = sd
		var side := Vector2(-pass_dir.y, pass_dir.x)
		var lagoon_r: float = radius - REEF_IN - 30.0
		var mf: Vector2 = pass_dir * (lagoon_r - 50.0) + side * 55.0
		var pc: Vector2 = pass_dir * lagoon_r * 0.25 - side * lagoon_r * 0.25
		var anch: Vector2 = -pass_dir * lagoon_r * 0.35 + side * lagoon_r * 0.35
		var keep: Array[Vector3] = [
			Vector3(mf.x, mf.y, 75.0),
			Vector3(pc.x, pc.y, 95.0),
			Vector3(anch.x, anch.y, 70.0),
			Vector3(anchorage_local().x, anchorage_local().y, 110.0),
		]
		patches.clear()
		var tries: int = 0
		while patches.size() < PATCHES and tries < 400:
			tries += 1
			var a: float = rng.randf() * TAU
			var r: float = sqrt(rng.randf()) * (lagoon_r - 25.0)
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
