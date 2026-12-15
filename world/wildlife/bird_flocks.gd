class_name BirdFlocks
extends RefCounted
## Issue #17: the leg planner's flocks and the birds perched on route buoys, moved for Birds
## (which draws them with its other birds and fades them out at night and in storms).
## - `feed`: the flock circles 15-30 m up over a point; every few seconds one bird folds its wings
##   and plunges to the surface with a splash and climbs back (down and up within PLUNGE_S).
## - `pass`: the flock crosses the boat's bow 60-120 m ahead, low, then flies on toward the
##   nearest island.
## - `leave` (end_flock, or the flock's life ran out): every bird climbs away toward the nearest
##   island, fades out over FADE_S and is removed.
## - `perch`: a bird sits on a mark with folded wings, bobbing with the sea; when the boat comes
##   within flush_m it takes off, circles the mark for 15-25 s and lands again.

const FADE_S: float = 2.0
const LEAVE_S: float = 14.0
const LEAVE_MPS: float = 11.0
const LEAVE_CLIMB_MPS: float = 1.5
const FEED_MPS: float = 9.0
const PASS_MPS: float = 12.0
const PASS_ON_M: float = 250.0  # after the crossing point, then off to the island
const PLUNGE_DOWN_S: float = 0.9
const PLUNGE_UNDER_S: float = 0.4
const PLUNGE_UP_S: float = 1.4
const PLUNGE_S: float = PLUNGE_DOWN_S + PLUNGE_UNDER_S + PLUNGE_UP_S
const PLUNGE_SPLASH: int = 25
const PERCH_RADIUS_M := Vector2(8.0, 12.0)
const PERCH_ALT_M := Vector2(5.0, 9.0)
const PERCH_LAND_S: float = 3.0
const PERCH_REARM_M: float = 60.0  # the boat must go this far before a flushed bird is flushed again
const FORMATION_M: float = 4.0

var birds: Birds
var flush_m: float = 30.0
var circle_s := Vector2(15.0, 25.0)
var flocks: Dictionary = {}  # id -> Dictionary (see add)
var perches: Dictionary = {}  # id -> Array[Bird]
var _next_id: int = 1
var _rng := RandomNumberGenerator.new()


func _init(owner: Birds) -> void:
	birds = owner
	_rng.seed = Game.rng_seed(Game.RNG_WILDLIFE) + 10107


## A flock's state: {kind, mode, at (Vector2), t, life, birds: Array, plunge_at, alt, leaving,
## pass_from, pass_dir, pass_cross (m along the path to the crossing point)}.
func add(
	at: Vector2, kind: int, count: int, mode: StringName, life_s: float, cfg: Dictionary
) -> int:
	var id: int = _next_id
	_next_id += 1
	var f: Dictionary = {
		"kind": kind,
		"mode": mode,
		"at": at,
		"t": 0.0,
		"life": life_s,
		"birds": [],
		"plunge_at": _rng.randf_range(1.0, 3.0),
		"plunge_every": cfg.get("plunge_every_s", Vector2(3.0, 7.0)),
		"leaving": false,
	}
	if mode == &"pass":
		_plan_pass(f, at, cfg)
	var alt: Vector2 = cfg.get("alt_m", Vector2(15.0, 30.0))
	var radius: Vector2 = cfg.get("circle_m", Vector2(12.0, 25.0))
	for i: int in count:
		var b := Birds.Bird.new()
		b.kind = kind
		b.flock = id
		birds.init_bird(b, _rng)
		b.alt = _rng.randf_range(alt.x, alt.y)
		b.axes = Vector2.ONE * _rng.randf_range(radius.x, radius.y)
		b.ang0 = _rng.randf() * TAU
		b.dir = 1.0 if _rng.randf() < 0.5 else -1.0
		b.omega = FEED_MPS / b.axes.x
		b.lane = float(i)
		b.fade = 0.0
		b.mode = Birds.Mode.FLOCK
		(f["birds"] as Array).append(b)
		b.pos = _flock_target(f, b)
		birds.add_bird(b)
	flocks[id] = f
	return id


func move(id: int, at: Vector2) -> void:
	if flocks.has(id):
		flocks[id]["at"] = at


func end(id: int) -> void:
	if not flocks.has(id):
		return
	var f: Dictionary = flocks[id]
	if f["leaving"]:
		return
	f["leaving"] = true
	f["leave_t"] = 0.0
	for b: Birds.Bird in f["birds"]:
		var i: int = birds.nearest_island_index(Vector2(b.pos.x, b.pos.z))
		var to: Vector2 = birds.island_centre(i) if i >= 0 else Vector2(b.pos.x, b.pos.z) * 2.0
		var d: Vector2 = (to - Vector2(b.pos.x, b.pos.z)).normalized()
		b.vel = Vector3(d.x, 0.0, d.y) * LEAVE_MPS + Vector3.UP * LEAVE_CLIMB_MPS
		b.mode = Birds.Mode.FLOCK
		b.plunge_t = -1.0


func alive(id: int) -> bool:
	return flocks.has(id)


## Sitting birds on a mark: one per point (world), facing a seeded direction.
func add_perch(points: PackedVector3Array, kind: int) -> int:
	var id: int = _next_id
	_next_id += 1
	var list: Array = []
	for p: Vector3 in points:
		var b := Birds.Bird.new()
		b.kind = kind
		b.perch_id = id
		birds.init_bird(b, _rng)
		b.perch = p
		b.centre = Vector2(p.x, p.z)
		b.rot = _rng.randf() * TAU
		b.mode = Birds.Mode.PERCH
		b.pos = p
		list.append(b)
		birds.add_bird(b)
	perches[id] = list
	return id


## Moves a flock or perched bird for this step; false when the bird is to be removed.
func update(b: Birds.Bird, dt: float, boat_xz: Vector2) -> bool:
	if b.perch_id >= 0:
		_update_perch(b, dt, boat_xz)
		return true
	var f: Dictionary = flocks.get(b.flock, {})
	if f.is_empty():
		return false
	if f["leaving"]:
		b.pos += b.vel * dt
		b.fade = clampf(1.0 - (float(f["leave_t"]) - (LEAVE_S - FADE_S)) / FADE_S, 0.0, 1.0)
		b.folded = 0.0
		return float(f["leave_t"]) < LEAVE_S
	b.fade = minf(1.0, b.fade + dt / FADE_S)
	if b.plunge_t >= 0.0:
		_plunge(b, f, dt)
		return true
	var want: Vector3 = _flock_target(f, b)
	var v: Vector3 = (want - b.pos) / maxf(dt, 1e-3)
	var vmax: float = (PASS_MPS if f["mode"] == &"pass" else FEED_MPS) * 1.6
	b.vel = b.vel.lerp(v.limit_length(vmax), 1.0 - exp(-dt * 4.0))
	b.pos += b.vel * dt
	b.folded = 0.0
	return true


## Advances every flock's clock, plunges and ends (once per Birds.step, before the birds).
func tick(dt: float) -> void:
	for id: int in flocks.keys():
		var f: Dictionary = flocks[id]
		f["t"] = float(f["t"]) + dt
		if f["leaving"]:
			f["leave_t"] = float(f["leave_t"]) + dt
			if float(f["leave_t"]) >= LEAVE_S:
				_remove(id)
			continue
		if float(f["t"]) >= float(f["life"]) or _pass_done(f):
			end(id)
			continue
		if f["mode"] == &"feed" and float(f["t"]) >= float(f["plunge_at"]):
			var every: Vector2 = f["plunge_every"]
			f["plunge_at"] = float(f["t"]) + _rng.randf_range(every.x, every.y)
			var idle: Array = []
			for b: Birds.Bird in f["birds"]:
				if b.plunge_t < 0.0 and b.fade >= 1.0:
					idle.append(b)
			if not idle.is_empty():
				var b: Birds.Bird = idle[_rng.randi() % idle.size()]
				b.plunge_t = 0.0
				b.plunge_from = b.pos


func _remove(id: int) -> void:
	var f: Dictionary = flocks[id]
	flocks.erase(id)
	for b: Birds.Bird in f["birds"]:
		birds.remove_bird(b)


## Down to the surface (wings folded), a moment under, then back up to the circle.
func _plunge(b: Birds.Bird, f: Dictionary, dt: float) -> void:
	var t: float = b.plunge_t
	b.plunge_t += dt
	var surf: Vector2 = Vector2(b.plunge_from.x, b.plunge_from.z)
	var sea: float = Waves.height(surf)
	if t < PLUNGE_DOWN_S:
		var k: float = t / PLUNGE_DOWN_S
		b.pos = Vector3(surf.x, lerpf(b.plunge_from.y, sea, k * k), surf.y)
		b.vel = Vector3(0.0, -b.plunge_from.y / PLUNGE_DOWN_S, 0.0) + Vector3(0.1, 0.0, 0.0)
		b.folded = 1.0
		if b.plunge_t >= PLUNGE_DOWN_S:
			birds.splash(Vector3(surf.x, sea, surf.y), PLUNGE_SPLASH)
	elif t < PLUNGE_DOWN_S + PLUNGE_UNDER_S:
		b.pos = Vector3(surf.x, sea, surf.y)
		b.fade = 0.0  # under water
	else:
		var k: float = (t - PLUNGE_DOWN_S - PLUNGE_UNDER_S) / PLUNGE_UP_S
		var to: Vector3 = _flock_target(f, b)
		b.pos = Vector3(surf.x, sea, surf.y).lerp(to, smoothstep(0.0, 1.0, k))
		b.vel = (to - Vector3(surf.x, sea, surf.y)) / PLUNGE_UP_S
		b.folded = 0.0
		b.fade = 1.0
	if b.plunge_t >= PLUNGE_S:
		b.plunge_t = -1.0


func _flock_target(f: Dictionary, b: Birds.Bird) -> Vector3:
	var t: float = float(f["t"])
	if f["mode"] == &"pass":
		var s: float = t * PASS_MPS
		var from: Vector2 = f["pass_from"]
		var dir: Vector2 = f["pass_dir"]
		var lead: Vector2 = from + dir * s
		var cross_at: float = float(f["pass_cross"])
		if s > cross_at + PASS_ON_M * 0.5:
			var turn: Vector2 = from + dir * (cross_at + PASS_ON_M * 0.5)
			var home: Vector2 = f["pass_home"]
			var d2: Vector2 = (home - turn).normalized()
			lead = turn + d2 * (s - cross_at - PASS_ON_M * 0.5)
		var side := Vector2(-dir.y, dir.x)
		var row: float = floorf((b.lane + 1.0) / 2.0)
		var sgn: float = 1.0 if int(b.lane) % 2 == 0 else -1.0
		var off: Vector2 = -dir * row * FORMATION_M + side * sgn * row * FORMATION_M
		var y: float = float(f["pass_alt"]) + sin(t * 0.8 + b.ang0) * 0.6
		return Vector3(lead.x + off.x, y, lead.y + off.y)
	var c: Vector2 = f["at"]
	var th: float = b.ang0 + b.dir * b.omega * t
	var p: Vector2 = c + Vector2(cos(th), sin(th)) * b.axes.x
	return Vector3(p.x, b.alt + sin(t * 0.5 + b.ang0) * 1.5, p.y)


## The pass: from `at` across the bow ahead of the boat and on.
func _plan_pass(f: Dictionary, at: Vector2, cfg: Dictionary) -> void:
	var bp: Vector2 = birds.boat_xz()
	var fwd: Vector2 = birds.boat_forward()
	var ahead: Vector2 = cfg.get("pass_ahead_m", Vector2(60.0, 120.0))
	var cross: Vector2 = bp + fwd * _rng.randf_range(ahead.x, ahead.y)
	var dir: Vector2 = (cross - at).normalized()
	if dir.length_squared() < 0.5:
		dir = Vector2(-fwd.y, fwd.x)
	f["pass_from"] = at
	f["pass_dir"] = dir
	f["pass_cross"] = at.distance_to(cross)
	var alt: Vector2 = cfg.get("pass_alt_m", Vector2(6.0, 10.0))
	f["pass_alt"] = _rng.randf_range(alt.x, alt.y)
	var i: int = birds.nearest_island_index(cross)
	f["pass_home"] = birds.island_centre(i) if i >= 0 else cross + dir * 5000.0


func _pass_done(f: Dictionary) -> bool:
	if f["mode"] != &"pass":
		return false
	return float(f["t"]) * PASS_MPS > float(f["pass_cross"]) + PASS_ON_M * 1.5


func _update_perch(b: Birds.Bird, dt: float, boat_xz: Vector2) -> void:
	var home := Vector2(b.perch.x, b.perch.z)
	var d: float = boat_xz.distance_to(home)
	var sea: float = Waves.height(home)
	var sit := Vector3(b.perch.x, b.perch.y + sea, b.perch.z)
	match b.mode:
		Birds.Mode.PERCH:
			b.pos = sit
			b.vel = Vector3(cos(b.rot), 0.0, sin(b.rot)) * 0.2
			b.folded = 1.0
			if d < flush_m and b.plunge_t < 0.0:
				b.mode = Birds.Mode.PERCH_FLY
				b.omega = 0.0
				b.glide_off = _rng.randf_range(circle_s.x, circle_s.y)  # time aloft
				b.axes = Vector2.ONE * _rng.randf_range(PERCH_RADIUS_M.x, PERCH_RADIUS_M.y)
				b.alt = _rng.randf_range(PERCH_ALT_M.x, PERCH_ALT_M.y)
				b.plunge_t = 0.0  # time since take-off
				b.ang0 = atan2(b.pos.z - home.y, b.pos.x - home.x)
		Birds.Mode.PERCH_FLY:
			b.plunge_t += dt
			b.folded = 0.0
			var t: float = b.plunge_t
			var aloft: float = b.glide_off
			var th: float = b.ang0 + t * FEED_MPS / b.axes.x
			var ring: Vector2 = home + Vector2(cos(th), sin(th)) * b.axes.x
			var up := Vector3(ring.x, sit.y + b.alt, ring.y)
			var want: Vector3 = up
			if t < 1.5:
				want = sit.lerp(up, smoothstep(0.0, 1.0, t / 1.5))
			elif t > aloft:
				want = up.lerp(sit, smoothstep(0.0, 1.0, (t - aloft) / PERCH_LAND_S))
			b.vel = (want - b.pos) / maxf(dt, 1e-3)
			if b.vel.length_squared() < 0.04:
				b.vel = Vector3(cos(th + PI * 0.5), 0.0, sin(th + PI * 0.5)) * 0.2
			b.pos = want
			if t >= aloft + PERCH_LAND_S:
				b.mode = Birds.Mode.PERCH
		_:
			b.mode = Birds.Mode.PERCH
	if b.mode == Birds.Mode.PERCH and b.plunge_t >= 0.0 and d > PERCH_REARM_M:
		b.plunge_t = -1.0  # the boat has gone: a later pass flushes it again
