class_name EncounterKinds
extends RefCounted
## Issue #17: what each encounter kind needs (allowed) and how it is placed and started (start)
## for the LegPlanner. Every point is in water, inside the region, clear of the quiet zones
## (LegPlanner.clear_of_quiet, which also keeps zone_pad_m off the ice zone, #18). The planner
## adds no simulation: these ask MarineLife, Birds and Traffic to show something.
## - dolphins: a pod 150-300 m abeam where dolphins live (at least 3 kn for a bow wave).
## - whale: a humpback or an orca 350-700 m off within 100 deg of the heading, in its depth, at
##   least min(its land distance, whale_land_m) from land, preferably near the leg's line ahead.
## - birds: a flock of boobies (gulls where there are none) 120-250 m off the bow, feeding or
##   passing.
## - boat: an AI boat crossing ahead at a clear distance (Traffic crossing_clear), its whole run
##   in clear water (run_clear, and zone_pad_m outside the ice zone), either side.
## - bait_ball: a BaitBall 200-350 m off the bow in 15-60 m of water, 300 m from land.

const TRIES: int = 32
const WHALE_TRIES: int = 64
const AI_DRAFT_M: float = 1.8
const BOAT_TRIES: int = 4  # distances and angles, each on both sides
const KN: float = 0.514444
const BOOBY: StringName = &"booby"
const GULL: StringName = &"gull"

var planner: LegPlanner
var rng := RandomNumberGenerator.new()


func _init(p: LegPlanner) -> void:
	planner = p


## May `kind` start now (force: ignore the time, weather and speed rules)?
func allowed(kind: StringName, force: bool = false) -> bool:
	if not force and not planner.is_day() and kind != &"boat":
		return false
	var ok: bool = false
	match kind:
		&"dolphins":
			ok = planner.marine != null and _species_ok(&"dolphin", force)
			ok = ok and (force or planner.sog_kn() >= planner.config.dolphins_min_sog_kn)
		&"whale":
			ok = planner.marine != null and whale_species(force) != &""
		&"birds":
			ok = planner.birds != null and bird_kind() >= 0
		&"boat":
			ok = planner.traffic != null and not planner.boat_active()
		&"bait_ball":
			ok = planner.birds != null and bird_kind() >= 0 and hunter(force) != &""
	return ok


## Starts `kind` now: {kind, at, animals, flock, boat, ball}, or {} when no place fits.
func start(kind: StringName, force: bool = false) -> Dictionary:
	match kind:
		&"dolphins":
			return _dolphins()
		&"whale":
			return _whale(force)
		&"birds":
			return _birds()
		&"boat":
			return _boat()
		&"bait_ball":
			return _bait_ball(force)
	return {}


## The first of EncounterConfig.whales allowed here now (force: in the region at all).
func whale_species(force: bool = false) -> StringName:
	for id: String in planner.config.whales:
		if _species_ok(StringName(id), force):
			return StringName(id)
	return &""


## The bait ball's hunter: the first of EncounterConfig.hunters allowed here now.
func hunter(force: bool = false) -> StringName:
	for id: Variant in planner.config.hunters:
		var sid := StringName(String(planner.config.hunters[id]))
		if _species_ok(sid, force):
			return sid
	return &""


## Boobies where the region lists them, else gulls; -1 for no seabirds.
func bird_kind() -> int:
	if MarineLife.region_allows(BOOBY):
		return BirdMesh.Kind.BOOBY
	if MarineLife.region_allows(GULL):
		return BirdMesh.Kind.GULL
	return -1


func _species_ok(id: StringName, force: bool) -> bool:
	if not MarineLife.region_allows(id) or planner.marine == null:
		return false
	var sp: SpeciesData = planner.marine.species(id)
	return sp != null and (force or planner.marine.allowed_now(sp))


# ---------------------------------------------------------------- the kinds


func _dolphins() -> Dictionary:
	var ml: MarineLife = planner.marine
	var sp: SpeciesData = ml.species(&"dolphin")
	var test := func(p: Vector2) -> bool: return ml.suitable(sp, p)
	var p: Vector2 = _ring_point(planner.config.dolphins_ring_m, 60.0, 120.0, test)
	if not p.is_finite():
		return {}
	var animals: Array[Animal] = ml.spawn_planned(&"dolphin", p, &"leg")
	if animals.is_empty():
		return {}
	return {"kind": &"dolphins", "at": p, "animals": animals}


func _whale(force: bool) -> Dictionary:
	var ml: MarineLife = planner.marine
	var id: StringName = whale_species(force)
	var sp: SpeciesData = ml.species(id)
	if sp == null:
		return {}
	var c: EncounterConfig = planner.config
	var land: float = minf(sp.land_distance_m.x, c.whale_land_m)
	var bp: Vector2 = planner.boat_pos()
	var fwd: Vector2 = planner.boat_fwd()
	var line_end: Vector2 = planner.leg_end()
	var fallback := Vector2.INF
	for k: int in WHALE_TRIES:
		var off: float = deg_to_rad(rng.randf_range(-c.whale_side_deg, c.whale_side_deg))
		var p: Vector2 = bp + fwd.rotated(off) * rng.randf_range(c.whale_ring_m.x, c.whale_ring_m.y)
		if Seabed.depth(p) < sp.depth_range_m.x or ml.habitat.land_distance(p) < land:
			continue
		if not planner.clear_of_quiet(p):
			continue
		var near_line: bool = (
			line_end.is_finite()
			and (
				Geometry2D.get_closest_point_to_segment(p, bp, line_end).distance_to(p)
				<= c.whale_line_m
			)
		)
		if near_line and (p - bp).dot(fwd) > 0.0:
			return _whale_at(id, p)
		if not fallback.is_finite():
			fallback = p
	if fallback.is_finite():
		return _whale_at(id, fallback)
	return {}


func _whale_at(id: StringName, p: Vector2) -> Dictionary:
	var animals: Array[Animal] = planner.marine.spawn_planned(id, p, &"leg")
	if animals.is_empty():
		return {}
	return {"kind": &"whale", "at": p, "animals": animals, "species": id}


func _birds() -> Dictionary:
	var c: EncounterConfig = planner.config
	var p: Vector2 = _ring_point(c.birds_ring_m, -c.bow_cone_deg, c.bow_cone_deg, Callable(), false)
	if not p.is_finite():
		return {}
	var mode: StringName = &"feed" if rng.randf() < 0.5 else &"pass"
	var n: int = rng.randi_range(c.flock_size.x, c.flock_size.y)
	var life: float = rng.randf_range(c.flock_life_s.x, c.flock_life_s.y)
	var cfg: Dictionary = {
		"plunge_every_s": c.plunge_every_s,
		"alt_m": c.flock_alt_m,
		"circle_m": c.flock_circle_m,
		"pass_ahead_m": c.pass_ahead_m,
		"pass_alt_m": c.pass_alt_m,
	}
	var id: int = planner.birds.add_flock(p, bird_kind(), n, mode, life, cfg)
	return {"kind": &"birds", "at": p, "flock": id, "mode": mode}


func _boat() -> Dictionary:
	var c: EncounterConfig = planner.config
	var traffic: Traffic = planner.traffic
	var wind_kn: float = 0.0
	if Wind.main != null:
		wind_kn = Wind.main.speed_from_at(planner.boat_pos()).x / KN
	var type: int = AiBoat.Type.SLOOP if wind_kn >= c.boat_sloop_min_kn else AiBoat.Type.MOTORBOAT
	for k: int in BOAT_TRIES:
		var side: float = 1.0 if rng.randf() < 0.5 else -1.0
		var rel: Dictionary = {
			"distance_m": rng.randf_range(c.boat_spawn_m.x, c.boat_spawn_m.y),
			"angle_deg": rng.randf_range(c.boat_angle_deg.x, c.boat_angle_deg.y),
			"speed_kn": rng.randf_range(c.boat_motor_kn.x, c.boat_motor_kn.y),
			"miss_m": rng.randf_range(c.boat_miss_m.x, c.boat_miss_m.y),
			"type": type,
		}
		for s: float in [side, -side]:
			var r: Dictionary = rel.duplicate()
			r["angle_deg"] = float(rel["angle_deg"]) * s
			var plan: Dictionary = traffic.plan_clear(r)
			if plan.is_empty():
				continue
			var start: Vector2 = plan["start"]
			if not planner.clear_of_quiet(start):
				continue
			var h: float = float(plan["heading"])
			if not traffic.run_clear(start, h, float(plan["length_m"]), AI_DRAFT_M, planner.ice):
				continue
			var b: AiBoat = traffic.spawn_encounter(&"crossing_clear", r)
			if b == null:
				continue
			return {"kind": &"boat", "at": start, "boat": b, "miss_m": float(r["miss_m"])}
	return {}


func _bait_ball(force: bool) -> Dictionary:
	var c: EncounterConfig = planner.config
	var ml: MarineLife = planner.marine
	var test := func(p: Vector2) -> bool:
		var d: float = Seabed.depth(p)
		if d < c.bait_ball_depth_m.x or d > c.bait_ball_depth_m.y:
			return false
		return ml == null or ml.habitat.land_distance(p) >= c.bait_ball_land_m
	var p: Vector2 = _ring_point(c.bait_ball_ring_m, -c.bow_cone_deg, c.bow_cone_deg, test, false)
	if not p.is_finite():
		return {}
	var ball := BaitBall.new()
	ball.cfg = c
	ball.marine = ml
	ball.birds = planner.birds
	planner.add_child(ball)
	ball.start(p, hunter(force), bird_kind(), rng.randi())
	return {"kind": &"bait_ball", "at": p, "ball": ball, "animals": ball.hunters}


## A point `ring` metres from the boat, between a0 and a1 degrees off the bow (both sides when
## `mirror`), that passes `test` (optional) and the planner's quiet-zone check; Vector2.INF.
func _ring_point(
	ring: Vector2, a0: float, a1: float, test: Callable, mirror: bool = true
) -> Vector2:
	var bp: Vector2 = planner.boat_pos()
	var fwd: Vector2 = planner.boat_fwd()
	for k: int in TRIES:
		var a: float = rng.randf_range(a0, a1)
		if mirror and rng.randf() < 0.5:
			a = -a
		var p: Vector2 = bp + fwd.rotated(deg_to_rad(a)) * rng.randf_range(ring.x, ring.y)
		if not planner.clear_of_quiet(p):
			continue
		if test.is_valid() and not bool(test.call(p)):
			continue
		return p
	return Vector2.INF
