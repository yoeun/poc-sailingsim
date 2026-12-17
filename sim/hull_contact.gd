class_name HullContact
extends RefCounted
## Hull contact (#90): the boat touching docks, pilings, pontoons, moored boats and other
## moving boats. A spring and damper with fender friction at each penetrating point, computed in
## the boat's own sub-step through BoatPhysics.external_forces (no physics engine). Contact
## episodes give the impact speed: a soft touch, a hard "Bump!" or, above a walking pace, hull
## damage. Always on: Cruise, Learn, auto-sail and docking alike. World creates it with the boat.

const K_SPRING: float = 60000.0  # N per metre of penetration
const C_DAMP: float = 8000.0  # N per m/s of closing speed
const FRICTION: float = 0.3  # fender rubbing, × the normal force
const SLIP_MPS: float = 0.05  # friction ramps up to full over this tangential speed
const QUERY_MARGIN_M: float = 1.0
## Fixed shapes test the outline's points and this many points along each edge (12 → 96), so a
## flat dock face meets several points of the side at once.
const SAMPLES_PER_EDGE: int = 8
const EPISODE_END_S: float = 0.5  # an episode ends this long after the last penetration
const IMPACT_WINDOW_S: float = 0.1  # impact speed = largest closing speed in this first window
const HARD_MPS: float = 0.3
const DAMAGE_MPS: float = 0.5
const DAMAGE_PCT_PER_MPS: float = 10.0
## Box faces (ContactShape local): +X, −X, +Z, −Z.
const _FACE_NORMALS: Array[Vector2] = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]

var outline: PackedVector2Array
## Issue #55: false inside a marina's breakwater in Cruise: contact still pushes, never damages.
var damage_enabled: bool = true
var in_contact: bool = false  # any point penetrating this sub-step
var penetration: float = 0.0  # deepest penetration this sub-step, metres
var episode_active: bool = false
var last_impact_mps: float = 0.0  # impact speed of the last reported episode
## World force on this boat from moving boats in the last sub-step (tests).
var last_boat_force: Vector2 = Vector2.ZERO
var last_force: Vector2 = Vector2.ZERO  # total contact force in the last sub-step, world

var _physics: BoatPhysics
var _force_fn: Callable
var _radius: float = 0.0
var _episode_t: float = 0.0
var _quiet_t: float = 0.0
var _impact: float = 0.0
var _reported: bool = false
var _samples: PackedVector2Array  # outline plus points along its edges, for fixed shapes
## Held contact directions: [shape or boat, tag, …] -> box face, polygon edge or direction,
## kept while the contact lasts (the next sub-step's dictionary is built as contacts are found).
var _held: Dictionary = {}
var _held_next: Dictionary = {}
# per sub-step sums, boat frame
var _f: Vector2 = Vector2.ZERO
var _s: Vector2 = Vector2.ZERO
var _fu: float = 0.0
var _fw: float = 0.0
var _n: float = 0.0
var _closing_max: float = 0.0
## Issue #66: the moving boat touched this sub-step, and the one the episode is with.
var _touch_boat: Object = null
var _episode_boat: Object = null


func _init(physics: BoatPhysics, hull: PackedVector2Array = PackedVector2Array()) -> void:
	_physics = physics
	outline = hull if not hull.is_empty() else BoatTypes.of_physics(physics).outline
	_radius = HullOutline.radius(outline)
	_samples = HullOutline.subdivided(outline, SAMPLES_PER_EDGE)
	_force_fn = _force
	physics.external_forces.append(_force_fn)


## Removes the force from the physics (a test that wants the boat without contact again).
func detach() -> void:
	_physics.external_forces.erase(_force_fn)


## Forgets the current episode (a tow placed the boat).
func reset() -> void:
	episode_active = false
	_held.clear()
	in_contact = false
	penetration = 0.0


## Issue #57: the contact episode (SaveGame keeps the other timers exactly; the held contact
## directions name shapes and are found again on the next contact).
func to_dict() -> Dictionary:
	return {"episode_active": episode_active, "last_impact_mps": last_impact_mps}


func from_dict(d: Dictionary) -> void:
	episode_active = bool(d.get("episode_active", false))
	last_impact_mps = float(d.get("last_impact_mps", 0.0))


## The outline in world x, z now.
func world_outline() -> PackedVector2Array:
	var f: Vector2 = _physics.forward()
	var s: Vector2 = _physics.starboard()
	var out := PackedVector2Array()
	for p: Vector2 in outline:
		out.append(_physics.pos + p.x * f + p.y * s)
	return out


## The external force: Vector4(F_u, F_w, N_yaw, M_roll) for this sub-step.
func _force(bp: BoatPhysics, _water_boat: Vector2) -> Vector4:
	_f = bp.forward()
	_s = bp.starboard()
	_fu = 0.0
	_fw = 0.0
	_n = 0.0
	_closing_max = 0.0
	in_contact = false
	penetration = 0.0
	last_boat_force = Vector2.ZERO
	_touch_boat = null
	_held_next = {}
	var r: float = _radius + QUERY_MARGIN_M
	var shapes: Array[ContactShape] = ContactWorld.query(
		Rect2(bp.pos - Vector2(r, r), Vector2(r, r) * 2.0)
	)
	var level: float = Waves.tide_m
	for sh: ContactShape in shapes:
		if not sh.reaches_water(level):
			continue
		if sh.kind == ContactShape.Kind.CIRCLE:
			_solid_point(bp, sh, 0, sh.center, sh.radius)
		else:
			_box(bp, sh)
	for other: Object in ContactWorld.moving:
		if other != null:
			_boat(bp, other)
	_held = _held_next
	last_force = _fu * _f + _fw * _s
	_episode(1.0 / bp.cfg.substep_hz)
	return Vector4(_fu, _fw, _n, 0.0)


## Velocity over ground of the hull point at r (world, from the CoG).
func _point_vel(bp: BoatPhysics, r: Vector2) -> Vector2:
	var x: float = r.dot(_f)
	var y: float = r.dot(_s)
	return bp.world_velocity() + bp.yaw_rate * (x * _s - y * _f)


## One contact: hull point at r (world, from the CoG) pushed along unit nrm by pen metres,
## v_rel its velocity relative to what it touches. Returns the world force on the boat.
func _contact(r: Vector2, nrm: Vector2, pen: float, v_rel: Vector2) -> Vector2:
	var closing: float = -v_rel.dot(nrm)
	var fn: float = K_SPRING * pen + C_DAMP * maxf(closing, 0.0)
	var force: Vector2 = nrm * fn
	var vt: Vector2 = v_rel - v_rel.dot(nrm) * nrm
	var vt_len: float = vt.length()
	if vt_len > 1e-9:
		force -= vt / vt_len * (FRICTION * fn * minf(vt_len / SLIP_MPS, 1.0))
	var fu: float = force.dot(_f)
	var fw: float = force.dot(_s)
	_fu += fu
	_fw += fw
	_n += r.dot(_f) * fw - r.dot(_s) * fu
	_closing_max = maxf(_closing_max, closing)
	in_contact = true
	penetration = maxf(penetration, pen)
	return force


## Hull sample points inside the box, each held to the face it entered by (a deep point never
## pops out of the far side), then the box corners inside the hull.
func _box(bp: BoatPhysics, sh: ContactShape) -> void:
	var hx: float = sh.half_extents.x
	var hz: float = sh.half_extents.y
	for i: int in _samples.size():
		var r: Vector2 = _samples[i].x * _f + _samples[i].y * _s
		var d: Vector2 = bp.pos + r - sh.center
		var lx: float = d.dot(sh.axis_x)
		var lz: float = d.dot(sh.axis_z)
		if absf(lx) >= hx or absf(lz) >= hz:
			continue
		var dist: Array[float] = [hx - lx, hx + lx, hz - lz, hz + lz]
		var key: Array = [sh, 0, i]
		var face: int = _held.get(key, -1)
		if face < 0:
			face = 0
			for k: int in range(1, 4):
				if dist[k] < dist[face]:
					face = k
		_held_next[key] = face
		var ln: Vector2 = _FACE_NORMALS[face]
		var nrm: Vector2 = sh.axis_x * ln.x + sh.axis_z * ln.y
		_contact(r, nrm, dist[face], _point_vel(bp, r))
	var corners: PackedVector2Array = sh.corners()
	for k: int in corners.size():
		_solid_point(bp, sh, k + 1, corners[k], 0.0)


## A fixed point q (world; a piling centre or a box corner) with radius rad against the hull
## polygon. The direction out of the hull is held from the first touch, so a piling deep in a
## narrow bow still pushes the boat straight back instead of sliding it past.
func _solid_point(bp: BoatPhysics, sh: ContactShape, tag: int, q: Vector2, rad: float) -> void:
	var dq: Vector2 = q - bp.pos
	if dq.length() > _radius + rad:
		return
	var local := Vector2(dq.dot(_f), dq.dot(_s))
	var c: Vector3 = HullOutline.closest_on_boundary(outline, local)
	var off: Vector2 = local - Vector2(c.x, c.y)  # boundary point to q, boat frame
	var dist: float = off.length()
	var inside: bool = c.z > 0.5
	if not inside and dist >= rad:
		return  # no overlap
	var key: Array = [sh, 1, tag]
	var dl: Vector2 = _held.get(key, Vector2.ZERO)  # hull to q, boat frame, unit
	if dl == Vector2.ZERO:
		if dist < 1e-9:
			return
		dl = -off / dist if inside else off / dist
	var sup: float = _support(outline, dl)
	var pen: float = rad + sup - local.dot(dl)
	if pen <= 0.0:
		return
	_held_next[key] = dl
	var cl: Vector2 = local + (sup - local.dot(dl)) * dl  # q on the hull's support line
	var r: Vector2 = cl.x * _f + cl.y * _s
	var nrm: Vector2 = -(dl.x * _f + dl.y * _s)
	_contact(r, nrm, pen, _point_vel(bp, r))


## A moving boat: each boat's outline points against the other's polygon, held to the edge
## they entered by; equal and opposite forces.
func _boat(bp: BoatPhysics, other: Object) -> void:
	var o_pos: Vector2 = other.get("pos")
	var o_out: PackedVector2Array = other.get("outline")
	if o_out.size() < 3:
		return
	if o_pos.distance_to(bp.pos) > _radius + HullOutline.radius(o_out) + QUERY_MARGIN_M:
		return
	var o_h: float = other.get("heading")
	var o_vel: Vector2 = other.get("vel")
	var yr: Variant = other.get("yaw_rate")
	var o_yaw: float = float(yr) if yr != null else 0.0
	var of := Vector2(sin(o_h), -cos(o_h))
	var os := Vector2(cos(o_h), sin(o_h))
	var push: bool = other.has_method("add_contact_force")
	var total := Vector2.ZERO
	# Our points inside the other hull (its frame).
	for i: int in outline.size():
		var p: Vector2 = outline[i]
		var r: Vector2 = p.x * _f + p.y * _s
		var w: Vector2 = bp.pos + r - o_pos
		var lo := Vector2(w.dot(of), w.dot(os))
		var hit: Vector3 = _in_polygon(o_out, lo, [other, 0, i])
		if hit.z <= 0.0:
			continue
		var nrm: Vector2 = hit.x * of + hit.y * os
		var v_o: Vector2 = o_vel + o_yaw * (lo.x * os - lo.y * of)
		var fo: Vector2 = _contact(r, nrm, hit.z, _point_vel(bp, r) - v_o)
		total += fo
		if push:
			other.call("add_contact_force", -fo, bp.pos + r)
	# The other's points inside our hull (our frame).
	for i: int in o_out.size():
		var p: Vector2 = o_out[i]
		var q: Vector2 = o_pos + p.x * of + p.y * os
		var dq: Vector2 = q - bp.pos
		var local := Vector2(dq.dot(_f), dq.dot(_s))
		var hit: Vector3 = _in_polygon(outline, local, [other, 1, i])
		if hit.z <= 0.0:
			continue
		# hit.xy is our edge's outward normal: we move against it.
		var nrm: Vector2 = -(hit.x * _f + hit.y * _s)
		var r: Vector2 = dq
		var v_o: Vector2 = o_vel + o_yaw * (p.x * os - p.y * of)
		var fo: Vector2 = _contact(r, nrm, hit.z, _point_vel(bp, r) - v_o)
		total += fo
		if push:
			other.call("add_contact_force", -fo, q)
	if total != Vector2.ZERO:
		_touch_boat = other
	last_boat_force += total


## Point q inside the convex polygon: Vector3(outward normal x, y, depth) of the edge it is
## held to (the nearest edge when it first entered); depth 0 when outside.
func _in_polygon(poly: PackedVector2Array, q: Vector2, key: Array) -> Vector3:
	var c: Vector3 = HullOutline.closest_on_boundary(poly, q)
	if c.z < 0.5:
		return Vector3.ZERO
	var n: int = poly.size()
	var e: int = _held.get(key, -1)
	if e < 0:
		var best: float = INF
		for k: int in n:
			var nk: Vector2 = _edge_normal(poly, k)
			var dk: float = (poly[k] - q).dot(nk)
			if dk < best:
				best = dk
				e = k
	var ne: Vector2 = _edge_normal(poly, e)
	var depth: float = (poly[e] - q).dot(ne)
	if depth <= 0.0:
		return Vector3.ZERO
	_held_next[key] = e
	return Vector3(ne.x, ne.y, depth)


## Outward unit normal of edge k (poly[k] to poly[k + 1]) of a convex polygon.
static func _edge_normal(poly: PackedVector2Array, k: int) -> Vector2:
	var a: Vector2 = poly[k]
	var b: Vector2 = poly[(k + 1) % poly.size()]
	var nrm := Vector2(b.y - a.y, a.x - b.x).normalized()
	var mid: Vector2 = Vector2.ZERO
	for p: Vector2 in poly:
		mid += p
	mid /= float(poly.size())
	return nrm if nrm.dot(a - mid) >= 0.0 else -nrm


## Largest extent of the polygon along unit direction d.
static func _support(poly: PackedVector2Array, d: Vector2) -> float:
	var best: float = -INF
	for p: Vector2 in poly:
		best = maxf(best, p.dot(d))
	return best


## Episode bookkeeping: the impact speed in the first IMPACT_WINDOW_S, then one report.
func _episode(h: float) -> void:
	if in_contact:
		if not episode_active:
			episode_active = true
			_episode_t = 0.0
			_impact = 0.0
			_reported = false
			_episode_boat = null
		_quiet_t = 0.0
		if _episode_boat == null:
			_episode_boat = _touch_boat
	elif episode_active:
		_quiet_t += h
	if not episode_active:
		return
	if _episode_t <= IMPACT_WINDOW_S + 1e-9:
		_impact = maxf(_impact, _closing_max)
	_episode_t += h
	if not _reported and _episode_t >= IMPACT_WINDOW_S - 1e-9:
		_reported = true
		_report(_impact)
	if _quiet_t >= EPISODE_END_S - 1e-9:
		episode_active = false


func _report(speed: float) -> void:
	last_impact_mps = speed
	var boat: Object = _episode_boat if is_instance_valid(_episode_boat) else null
	if boat != null and boat.get("ice_kind") != null:  # #18: ice, not a boat
		_report_ice(speed, boat)
		return
	if boat != null:  # #66: Learn fails any contact with an AI boat
		Events.boat_contact.emit(StringName(str(boat.get("id"))), speed)
	if speed <= HARD_MPS:
		Events.hull_contact.emit(speed, false, 0.0)
		return
	var dmg: float = 0.0
	if speed > DAMAGE_MPS and damage_enabled:
		var before: float = _physics.hull_damage
		_physics.hull_damage = clampf(
			before + (speed - DAMAGE_MPS) * DAMAGE_PCT_PER_MPS, 0.0, 100.0
		)
		dmg = _physics.hull_damage - before
	Events.hull_contact.emit(speed, true, dmg)
	if Game.mode == &"learn":
		return  # the lesson fails on the event (#82, #83)
	if boat != null:  # #66: a hard touch with another boat
		if dmg > 0.0:
			Events.message.emit(tr("MSG_COLLISION_DAMAGE") % roundi(_physics.hull_damage), &"alarm")
		else:
			Events.message.emit(tr("MSG_COLLISION"), &"alarm")
	elif dmg > 0.0:
		Events.message.emit(tr("MSG_BUMP_HARD") % roundi(_physics.hull_damage), &"alarm")
	else:
		Events.message.emit(tr("MSG_BUMP"), &"warning")


## Issue #18: an episode with a piece of ice. Under HARD_MPS a soft touch, as ever. Above it the
## piece's own numbers give the damage, (speed − damage_from_mps) × damage_pct_per_mps, and
## Events.ice_contact (never boat_contact, never a hard hull_contact: the director plays
## ground_crunch for it, not the bump).
func _report_ice(speed: float, ice: Object) -> void:
	if speed <= HARD_MPS:
		Events.hull_contact.emit(speed, false, 0.0)
		return
	var dmg: float = 0.0
	if damage_enabled:
		var over: float = maxf(speed - float(ice.get("damage_from_mps")), 0.0)
		var before: float = _physics.hull_damage
		_physics.hull_damage = clampf(
			before + over * float(ice.get("damage_pct_per_mps")), 0.0, 100.0
		)
		dmg = _physics.hull_damage - before
	Events.ice_contact.emit(StringName(ice.get("ice_kind")), speed, dmg)
	if Game.mode == &"learn":
		return
	if dmg > 0.0:
		Events.message.emit(tr("MSG_ICE_DAMAGE") % roundi(_physics.hull_damage), &"alarm")
	else:
		Events.message.emit(tr("MSG_ICE_BUMP"), &"warning")
