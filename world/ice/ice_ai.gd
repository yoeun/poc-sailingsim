class_name IceAi
extends RefCounted
## AI boats in the ice (#18), kept simple: no contact physics and no damage between an AI boat
## and the ice, and no change of route.
## - cap_mps: an AI boat whose position, or the point ai_ahead_m ahead of it, is in the zone is
##   held to ai_ice_kn (Traffic takes the lower of that and fog's cap).
## - shove: the contact pieces round its hull are moved out radially, kinematically, and given
##   half the boat's sideways speed. Traffic ticks before the ice step, so the shove is done
##   before the pieces step and the field never reads an AI boat.
## IceAi works on an IceField's own state (its hash, pockets and seabed rules) and keeps the
## field's file short.

const KN: float = 0.514444
## The directions tried, in degrees off the radial, when the radial spot is not allowed.
const TURNS: Array[float] = [
	0.0, 30.0, -30.0, 60.0, -60.0, 90.0, -90.0, 120.0, -120.0, 150.0, -150.0, 180.0
]
const SIDE_SHARE: float = 0.5  # of the boat's speed, given sideways to a shoved piece
const CLEAR_MARGIN_M: float = 0.5  # a newborn is put this far beyond the player's hull


## The speed cap (m/s) for an AI boat at p heading `heading` (compass rad): ai_ice_kn in or just
## ahead of the zone, INF otherwise (and always with contact ice off).
static func cap_mps(f: IceField, p: Vector2, heading: float) -> float:
	if not f.contact_on:
		return INF
	var z: IceZone = f.zone
	var ahead_m: float = f.config.ai_ahead_m
	if not z.reaches(p, ahead_m):  # most boats, most of the time: nowhere near the ice
		return INF
	if z.contains(p):
		return f.config.ai_ice_kn * KN
	if z.contains(p + Vector2(sin(heading), -cos(heading)) * ahead_m):
		return f.config.ai_ice_kn * KN
	return INF


## Pushes the contact pieces out of an AI boat's reach: a boat at `at` with velocity `vel` and a
## bounding hull radius of hull_r_m. A piece within hull_r_m + its own radius + ai_shove_m of the
## centre is moved radially out to that distance and, if it is slower, its sideways velocity
## (across the boat's course, to its own side) is raised to half the boat's speed (set, never
## stacked, so a piece in reach for many steps does not accelerate). A spot is only used when it
## is water at least as deep as the piece's draft, not land, clear of the player's hull and not
## deeper into a harbour pocket; the radial spot first, then turned 30 degrees at a time. A piece
## with no allowed spot stays where it is. Returns how many pieces moved. Costs nothing unless
## the boat is in the zone.
static func shove(f: IceField, at: Vector2, vel: Vector2, hull_r_m: float) -> int:
	if not f.contact_on or not f.zone.contains(at):
		return 0
	f._c.shoves += 1
	var cfg: IceConfig = f.config
	var reach: float = hull_r_m + cfg.bergy_diam_m.y * 0.5 + cfg.ai_shove_m
	var near: Array[IcePiece] = f.pieces_within(at, reach)
	for k: int in range(1, near.size()):  # the contact set's canonical order: a handful of pieces
		var p: IcePiece = near[k]
		var j: int = k
		while j > 0 and IceContact.before(p, near[j - 1]):
			near[j] = near[j - 1]
			j -= 1
		near[j] = p
	var speed: float = vel.length()
	var across := Vector2(-vel.y, vel.x) / speed if speed > 0.05 else Vector2.ZERO
	var moved: int = 0
	for p: IcePiece in near:
		var clear: float = hull_r_m + p.diam_m * 0.5 + cfg.ai_shove_m
		var off: Vector2 = p.pos - at
		if off.length_squared() >= clear * clear:
			continue
		var radial: Vector2 = off.normalized() if off.length_squared() > 1e-6 else across
		if radial == Vector2.ZERO:
			radial = Vector2.RIGHT
		for deg: float in TURNS:
			var q: Vector2 = at + radial.rotated(deg_to_rad(deg)) * clear
			if not _allowed(f, p, q):
				continue
			p.pos = q
			p.grounded = false
			f._hash.moved(p)
			if speed > 0.05:
				var lat: Vector2 = across if across.dot(q - at) >= 0.0 else -across
				var have: float = p.vel.dot(lat)
				var want: float = SIDE_SHARE * speed
				if have < want:
					p.vel += lat * (want - have)
			moved += 1
			break
	return moved


## Water enough for p at q, not land, clear of the player's hull and not deeper into a pocket.
static func _allowed(f: IceField, p: IcePiece, q: Vector2) -> bool:
	if Seabed.is_land(q) or Seabed.depth(q) < p.draft_m:
		return false
	if f.boat != null:
		var r: float = HullOutline.radius(BoatTypes.of_physics(f.boat).outline) + p.diam_m * 0.5
		if q.distance_squared_to(f.boat.pos) < r * r:
			return false
	var pocket: float = f.config.harbour_clear_m
	for dock: Vector2 in f._docks:
		var dq: float = q.distance_to(dock)
		if dq < pocket and dq < p.pos.distance_to(dock):
			return false
	return true


## A newborn contact piece that would lie on the player's hull (a boat at the glacier face) is
## moved out radially to just clear of it, the way the shove moves a piece off an AI boat (the same
## turns, the same allowed spots); no generator draw is taken, so the calving and the save are
## unchanged. A piece with no allowed spot stays where it is.
static func clear_of_boat(f: IceField, p: IcePiece) -> void:
	if f.boat == null:
		return
	var reach: float = HullOutline.radius(BoatTypes.of_physics(f.boat).outline) + p.diam_m * 0.5
	var off: Vector2 = p.pos - f.boat.pos
	if off.length_squared() >= reach * reach:
		return
	var radial: Vector2 = off.normalized() if off.length_squared() > 1e-6 else Vector2.RIGHT
	for deg: float in TURNS:
		var q: Vector2 = f.boat.pos + radial.rotated(deg_to_rad(deg)) * (reach + CLEAR_MARGIN_M)
		if _allowed(f, p, q):
			p.pos = q
			return
