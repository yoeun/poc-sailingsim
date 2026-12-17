class_name LegPlanner
extends Node
## Issue #17: something to see on a harbour leg. While the boat is in open water on a leg (a
## destination set, under way), one encounter starts every gap_s real seconds (the first
## first_s after the leg's open water starts), never the same kind twice in a row: dolphins at
## the bow, a whale at a safe distance, a flock of seabirds, an AI boat crossing clear ahead, a
## bait ball (EncounterKinds), or passing a route buoy (the weather buoy, a float string).
## Quiet near harbours, channels and the destination, never in a storm, only lit things at night.
## A natural dolphin or whale spawn on a leg counts as an encounter of its kind.
##
## Runs from World.sim_step once per frame (frame(dt), real seconds, after the inner steps):
## held while paused, during a passage, in Learn (unless the lesson asks) and in any World that
## did not ask for it (`active`: World.leg_encounters or the Cruise game). Adds no simulation of
## its own and is not saved (after a load a leg starts fresh). force(kind) starts a kind now
## (debug F2, the quality scenarios), ignoring the cadence, quiet zones and night.

signal encounter(kind: StringName, at: Vector2)

const CONFIG_PATH: String = "res://data/encounter_config.tres"
const KINDS: Array[StringName] = [&"dolphins", &"whale", &"birds", &"boat", &"bait_ball"]
const KN: float = 0.514444
const NIGHT_ELEVATION_DEG: float = -4.0
const SEED_OFFSET: int = 10100
const NATURAL: Dictionary = {&"dolphin": &"dolphins", &"humpback": &"whale", &"orca": &"whale"}
const DEBUG_ITEMS: Array[Array] = [
	["Encounter: dolphins", &"dolphins"],
	["Encounter: whale", &"whale"],
	["Encounter: birds", &"birds"],
	["Encounter: boat", &"boat"],
	["Encounter: bait ball", &"bait_ball"],
	["Encounter: next route buoy", &"buoy"],
]

var config: EncounterConfig
# Sources (World sets them; tests inject their own):
var boat: BoatPhysics
var autopilot: Autopilot
var docking: DockingSequence
var anchor: Anchor
var marine: MarineLife
var birds: Birds
var traffic: Traffic
var ice: IceField  # #18: its zone is a quiet zone and no place for anything (null: none)
var passage: Passage
var lesson: LessonData
var marks_layer: MarksLayer  # the route buoys' perches (null: none)
## () -> float, sun elevation (rad); () -> bool, Stormy or worse.
var sun_elevation_source: Callable = Birds.default_sun_elevation
var stormy_source: Callable = func() -> bool: return false
## The planner runs (World.leg_encounters, the Cruise game, a lesson with leg_encounters).
var active: bool = false
var last_kind: StringName = &""
## {kind, real_s, at, natural: bool} per encounter, oldest first.
var history: Array[Dictionary] = []
var real_s: float = 0.0  # real seconds seen by frame() (not paused)
var frame_usec: int = 0  # wall-clock time of the last frame (F3, the quality loop)
var balls_usec: int = 0  # ... of which the bait balls' step (the quality loop's wildlife cost)
var kinds: EncounterKinds
## The planned encounter in play: {kind, at, t0, animals, flock, boat, ball}; {} = none.
var current: Dictionary = {}
var balls: Array[BaitBall] = []
var buoy_groups: Array[Dictionary] = []  # {id, points, lit, inside}
var perch_ids: Array[int] = []  # Birds.add_perch ids of the route buoys' birds

var _rng := RandomNumberGenerator.new()
var _leg_open: bool = false
var _due_in: float = INF
var _due_since: float = -1.0
var _retry_t: float = 0.0
var _unseen: Dictionary = {}  # kind -> encounters since it was last seen
var _quiet_points := PackedVector2Array()
var _lateral := PackedVector2Array()
var _quiet_cache: StringName = &"?"  # quiet_reason() within one frame (&"?": not yet)
var _in_frame: bool = false
var _boat_ai: AiBoat  # the last planned encounter boat (one at a time)
var _seals: Array[Dictionary] = []  # {mark: Mark, away_s: float}


func _init() -> void:
	name = "LegPlanner"
	config = load(CONFIG_PATH) as EncounterConfig
	if config == null:
		config = EncounterConfig.new()
	kinds = EncounterKinds.new(self)


## After the sources are set and the region loaded: the seeds, the quiet zones, the route buoy
## groups, the natural spawn hook and the debug items.
func setup() -> void:
	_rng.seed = Game.rng_seed(Game.RNG_WILDLIFE) + SEED_OFFSET
	kinds.rng.seed = _rng.seed + 1
	_build_zones(Seabed.region)
	if marine != null and not marine.spawned.is_connected(_on_natural):
		marine.spawned.connect(_on_natural)
	_setup_perches()
	if Game.debug_build and is_inside_tree():
		for it: Array in DEBUG_ITEMS:
			var k: StringName = it[1]
			DebugMenu.register(String(it[0]), func() -> void: force(k))


func _exit_tree() -> void:
	for it: Array in DEBUG_ITEMS:
		DebugMenu.unregister(String(it[0]))


## Once per World.sim_step frame, after the inner steps, with the frame's dt (real seconds).
func frame(dt: float) -> void:
	if Clock.paused:
		return
	var t0: int = Time.get_ticks_usec()  # timing for the quality loop only
	real_s += dt
	_quiet_cache = &"?"
	_in_frame = true
	if birds != null:
		birds.step_flocks(dt)
	_step_current(dt)
	_step_seals(dt)
	if _running():
		_cadence(dt)
	_in_frame = false
	frame_usec = Time.get_ticks_usec() - t0


func _cadence(dt: float) -> void:
	if not on_leg():
		_leg_open = false
		_due_in = INF
		_due_since = -1.0
		_track_buoys(false)
		return
	if not _leg_open:
		if quiet_reason() != &"":
			_track_buoys(false)
			return
		_leg_open = true
		_due_in = _rng.randf_range(config.first_s.x, config.first_s.y)
		if not history.is_empty():  # never closer than gap_s to the last one (a short stop)
			var since: float = real_s - float(history[history.size() - 1]["real_s"])
			_due_in = maxf(_due_in, config.gap_s.x - since)
		_due_since = -1.0
	_due_in -= dt
	_track_buoys(_due_in <= 0.0 and quiet_reason() == &"")
	if _due_in > 0.0 or quiet_reason() != &"" or _buoy_coming():
		return
	_due(dt)


## Due and nothing holds it: start a kind, or retry every retry_s up to give_up_s.
func _due(dt: float) -> void:
	if _due_since < 0.0:
		_due_since = real_s
		_retry_t = 0.0
	_retry_t -= dt
	if _retry_t > 0.0 or _try_start():
		return
	_retry_t = config.retry_s
	if real_s - _due_since >= config.give_up_s:
		_new_gap()


## A destination is set and the boat is under way: not docked, alongside, moored or anchored.
func on_leg() -> bool:
	if boat == null or autopilot == null or autopilot.destination_kind == &"":
		return false
	return not _tied_up() and sog_kn() >= config.min_sog_kn


## &"" when an encounter may start now; else why not: &"off", &"learn", &"passage", &"harbour",
## &"slow", &"weather", &"channel", &"ice" (within warn_m of the ice zone, any direction),
## &"eta" or &"busy".
func quiet_reason() -> StringName:
	if _in_frame and _quiet_cache != &"?":
		return _quiet_cache
	var why: StringName = _quiet_now()
	_quiet_cache = why if _in_frame else &"?"
	return why


func _quiet_now() -> StringName:
	var why: StringName = _hold_reason()
	if why != &"":
		return why
	var p: Vector2 = boat.pos
	if bool(stormy_source.call()):
		why = &"weather"
	elif _near(_quiet_points, p, config.quiet_m) or _in_zone():
		why = &"harbour"
	elif _near(_lateral, p, config.quiet_channel_m):
		why = &"channel"
	elif _ice_near(p, true):
		why = &"ice"
	elif eta_s() < config.quiet_eta_s:
		why = &"eta"
	elif not current.is_empty():
		why = &"busy"
	return why


## off, learn, passage (the countdown holds), then no leg: off, harbour (tied up), slow.
func _hold_reason() -> StringName:
	if not _running():
		if Game.mode == &"learn" and not (lesson != null and lesson.leg_encounters):
			return &"learn"
		return &"passage" if passage != null and passage.active and active else &"off"
	if boat == null or autopilot == null or autopilot.destination_kind == &"":
		return &"off"
	if _tied_up():
		return &"harbour"
	if sog_kn() < config.min_sog_kn:
		return &"slow"
	return &""


## The kinds that may start now (their own rules; not the last kind).
func eligible() -> Array[StringName]:
	var out: Array[StringName] = []
	if bool(stormy_source.call()):
		return out
	for k: StringName in KINDS:
		if k != last_kind and kinds.allowed(k):
			out.append(k)
	return out


## Debug and the quality scenarios: start `kind` now, ignoring the cadence, quiet zones and night
## (&"buoy": prints the nearest route buoy and sets it as the destination). True when started.
func force(kind: StringName) -> bool:
	if kind == &"buoy":
		return _force_buoy()
	if not kinds.allowed(kind, true):
		return false
	var rec: Dictionary = kinds.start(kind, true)
	if rec.is_empty():
		return false
	_begin(kind, rec)
	return true


## Seconds to the next encounter (INF when no leg is open), for the F3 line.
func next_in_s() -> float:
	return maxf(_due_in, 0.0) if _leg_open else INF


## The F3 overlay's line: "legs on · next 143 s · last birds" or "legs quiet: harbour".
func status_line() -> String:
	var q: StringName = quiet_reason()
	if q != &"" and q != &"busy":
		return "legs quiet: %s" % q
	var nxt: String = "%d s" % roundi(next_in_s()) if next_in_s() < INF else "-"
	return (
		"legs on · next %s · last %s%s"
		% [nxt, last_kind if last_kind != &"" else "-", " (busy)" if q == &"busy" else ""]
	)


func is_day() -> bool:
	return float(sun_elevation_source.call()) > deg_to_rad(NIGHT_ELEVATION_DEG)


func sog_kn() -> float:
	return boat.shown_world_velocity().length() / KN if boat != null else 0.0


func boat_pos() -> Vector2:
	return boat.pos if boat != null else Vector2.ZERO


func boat_fwd() -> Vector2:
	return boat.forward() if boat != null else Vector2(0.0, -1.0)


## The leg's end (the destination), Vector2.INF without one.
func leg_end() -> Vector2:
	if autopilot == null or autopilot.destination_kind == &"":
		return Vector2.INF
	return autopilot.destination


## Seconds to the destination at the speed over ground now.
func eta_s() -> float:
	var e: Vector2 = leg_end()
	if not e.is_finite():
		return INF
	return boat_pos().distance_to(e) / maxf(boat.shown_world_velocity().length(), 0.1)


## Issue #18: the contact ice's zone has a cell within warn_m of p (`warn`: the quiet reason) or
## zone_pad_m (placement), in any direction.
func _ice_near(p: Vector2, warn: bool) -> bool:
	if ice == null or not ice.contact_on:
		return false
	return ice.zone.within(p, ice.config.warn_m if warn else ice.config.zone_pad_m)


## p is in the region, in water, clear of docks, anchorages, entrances, moorings (quiet_m) and
## lateral marks (quiet_channel_m), and at least zone_pad_m outside the ice zone (#18).
func clear_of_quiet(p: Vector2) -> bool:
	var r: RegionData = Seabed.region
	if r != null and not r.rect().has_point(p):
		return false
	if Seabed.has_region() and (Seabed.is_land(p) or Seabed.depth(p) <= 0.5):
		return false
	return (
		not _near(_quiet_points, p, config.quiet_m)
		and not _near(_lateral, p, config.quiet_channel_m)
		and not _ice_near(p, false)
	)


## An AI boat of a planned encounter is still in play.
func boat_active() -> bool:
	return (
		_boat_ai != null and is_instance_valid(_boat_ai) and not _boat_ai.is_queued_for_deletion()
	)


# ---------------------------------------------------------------- cadence


func _running() -> bool:
	if not active or not config.enabled:
		return false
	if Game.mode == &"learn" and not (lesson != null and lesson.leg_encounters):
		return false
	return not (passage != null and passage.active)


func _new_gap() -> void:
	_due_in = _rng.randf_range(config.gap_s.x, config.gap_s.y)
	_due_since = -1.0
	_retry_t = 0.0


func _try_start() -> bool:
	var pool: Array[StringName] = eligible()
	while not pool.is_empty():
		var k: StringName = _pick(pool)
		var rec: Dictionary = kinds.start(k)
		if not rec.is_empty():
			_begin(k, rec)
			return true
		pool.erase(k)
	return false


## By weight, among the overdue kinds if there are any (config.overdue_after).
func _pick(all: Array[StringName]) -> StringName:
	var pool: Array[StringName] = all.filter(
		func(k: StringName) -> bool: return int(_unseen.get(k, 0)) >= config.overdue_after
	)
	if pool.is_empty():
		pool = all
	var total: float = 0.0
	for k: StringName in pool:
		total += float(config.weights.get(String(k), 1.0))
	var x: float = _rng.randf() * total
	for k: StringName in pool:
		x -= float(config.weights.get(String(k), 1.0))
		if x <= 0.0:
			return k
	return pool[pool.size() - 1]


func _begin(kind: StringName, rec: Dictionary) -> void:
	rec["t0"] = real_s
	current = rec
	_quiet_cache = &"?"
	if rec.get("ball") != null:
		balls.append(rec["ball"])
	if rec.get("boat") != null:
		_boat_ai = rec["boat"]
	_record(kind, rec.get("at", boat_pos()), false)


func _record(kind: StringName, at: Vector2, natural: bool) -> void:
	history.append({"kind": kind, "real_s": real_s, "at": at, "natural": natural})
	last_kind = kind
	for k: StringName in KINDS:
		_unseen[k] = 0 if k == kind else int(_unseen.get(k, 0)) + 1
	if _leg_open:
		_new_gap()
	encounter.emit(kind, at)


func _on_natural(species: StringName, _count: int) -> void:
	if not NATURAL.has(species) or not _running() or not on_leg():
		return
	var at: Vector2 = boat_pos()
	if marine != null:
		for a: Animal in marine.active():
			if a.species.id == species and marine.group_tag(a) == &"":
				at = a.xz()
	_record(NATURAL[species], at, true)


## Steps the bait balls; ends the current encounter when its things are gone, far, or old.
func _step_current(dt: float) -> void:
	var t0: int = Time.get_ticks_usec()  # timing for the quality loop only
	for b: BaitBall in balls.duplicate():
		b.step(dt)
		if b.done:
			balls.erase(b)
			b.queue_free()
	balls_usec = Time.get_ticks_usec() - t0
	if current.is_empty():
		return
	if real_s - float(current["t0"]) > config.active_max_s or _gone(current):
		current = {}


func _gone(rec: Dictionary) -> bool:
	var bp: Vector2 = boat_pos()
	var far: float = config.active_far_m
	var ball: Variant = rec.get("ball")
	if ball != null:
		return not is_instance_valid(ball) or (ball as BaitBall).done
	var b: Variant = rec.get("boat")
	if b != null:
		return not is_instance_valid(b) or (b as AiBoat).pos.distance_to(bp) > far
	if rec.has("flock"):
		return birds == null or not birds.flock_alive(int(rec["flock"]))
	for a: Variant in rec.get("animals", []):
		if (
			is_instance_valid(a)
			and not (a as Animal).done
			and (a as Animal).xz().distance_to(bp) <= far
		):
			return false
	return true


# ---------------------------------------------------------------- route buoys


## Passing a route buoy group within buoy_seen_m: an encounter of kind &"buoy" when one is due
## (`count`) and it is not the last kind (at night only lit buoys count).
func _track_buoys(count: bool) -> void:
	var p: Vector2 = boat_pos()
	for g: Dictionary in buoy_groups:
		var inside: bool = _group_distance(g, p) <= config.buoy_seen_m
		if inside and not g["inside"] and count and last_kind != &"buoy":
			if is_day() or g["lit"]:
				_record(&"buoy", g["centre"], false)
				count = false
		g["inside"] = inside


## Due, and a route buoy group will come within buoy_seen_m inside buoy_window_s: wait for it.
func _buoy_coming() -> bool:
	if boat == null or last_kind == &"buoy":
		return false
	var p: Vector2 = boat.pos
	var v: Vector2 = boat.shown_world_velocity()
	for g: Dictionary in buoy_groups:
		if g["inside"] or (not is_day() and not g["lit"]):
			continue
		for q: Vector2 in g["points"]:
			var c: Vector2 = Colregs.cpa(p, v, q, Vector2.ZERO)
			if c.x <= config.buoy_seen_m and c.y >= 0.0 and c.y <= config.buoy_window_s:
				return true
	return false


static func _group_distance(g: Dictionary, p: Vector2) -> float:
	var best: float = INF
	for q: Vector2 in g["points"]:
		best = minf(best, q.distance_to(p))
	return best


func _force_buoy() -> bool:
	var best: Dictionary = {}
	var best_d: float = INF
	for g: Dictionary in buoy_groups:
		var d: float = _group_distance(g, boat_pos())
		if d < best_d:
			best_d = d
			best = g
	if best.is_empty():
		print("leg planner: no route buoys in this region")
		return false
	print("leg planner: nearest route buoy %s, %.0f m" % [best["id"], best_d])
	if autopilot != null:
		autopilot.set_destination(best["centre"], &"mark", StringName(best["id"]))
	return true


# ---------------------------------------------------------------- perches


## Perched birds on the route buoys that carry them (Birds.add_perch) and the weather buoy's
## seal (Mark.set_seal_out, driven by _step_seals).
func _setup_perches() -> void:
	perch_ids.clear()
	_seals.clear()
	if birds != null:
		birds.flocks_external = true
		birds.flocks.flush_m = config.perch_flush_m
		birds.flocks.circle_s = config.perch_circle_s
		if marine != null:
			birds.splash_fn = func(p: Vector3, n: int) -> void: marine.splash(p, n)
	if marks_layer == null:
		return
	for m: Mark in marks_layer.marks:
		if m.has_seal():
			_seals.append({"mark": m, "away_s": 0.0})
		var pts: PackedVector3Array = m.perch_points()
		if pts.is_empty() or birds == null:
			continue
		var world := PackedVector3Array()
		for q: Vector3 in pts:
			world.append(Vector3(m.data.position.x, 0.0, m.data.position.y) + q)
		var kind: int = BirdMesh.Kind.BOOBY if m.data.perch == &"booby" else BirdMesh.Kind.GULL
		perch_ids.append(birds.add_perch(world, kind))


## A hauled-out seal slides in when the boat comes within seal_dive_m and hauls out again once
## the boat has been beyond seal_back_m for seal_back_s.
func _step_seals(dt: float) -> void:
	var p: Vector2 = boat_pos()
	for s: Dictionary in _seals:
		var m: Mark = s["mark"]
		var d: float = m.data.position.distance_to(p)
		if m.seal_out():
			if d < config.seal_dive_m:
				m.set_seal_out(false)
				s["away_s"] = 0.0
				if marine != null:
					marine.splash(Vector3(m.data.position.x, 0.0, m.data.position.y), 20)
		elif d > config.seal_back_m:
			s["away_s"] = float(s["away_s"]) + dt
			if float(s["away_s"]) >= config.seal_back_s:
				m.set_seal_out(true)
		else:
			s["away_s"] = 0.0


# ---------------------------------------------------------------- zones


func _build_zones(r: RegionData) -> void:
	_quiet_points = PackedVector2Array()
	_lateral = PackedVector2Array()
	buoy_groups.clear()
	if r == null:
		return
	for dd: DockData in r.docks:
		_quiet_points.append(dd.position)
	for e: Variant in RouteMarks.dock_entrances(r).values():
		_quiet_points.append(e[0])
	for an: AnchorageData in r.anchorages:
		_quiet_points.append(an.position)
	var floats: Dictionary = {}  # label -> group
	for m: MarkData in r.marks:
		if m.kind == MarkData.Kind.MOORING:
			_quiet_points.append(m.position)
		elif m.channel_id != &"":
			_lateral.append(m.position)
		elif m.kind == MarkData.Kind.SPECIAL:
			buoy_groups.append(_group(String(m.id), m.position, m.light != ""))
		elif m.kind == MarkData.Kind.FLOAT:
			if not floats.has(m.label):
				floats[m.label] = _group(String(m.id), m.position, false)
				buoy_groups.append(floats[m.label])
			else:
				(floats[m.label]["points"] as PackedVector2Array).append(m.position)
	for g: Dictionary in buoy_groups:
		var c := Vector2.ZERO
		for q: Vector2 in g["points"]:
			c += q / float((g["points"] as PackedVector2Array).size())
		g["centre"] = c


static func _group(id: String, p: Vector2, lit: bool) -> Dictionary:
	return {"id": id, "points": PackedVector2Array([p]), "lit": lit, "inside": false, "centre": p}


static func _near(points: PackedVector2Array, p: Vector2, r: float) -> bool:
	for q: Vector2 in points:
		if q.distance_squared_to(p) < r * r:
			return true
	return false


func _tied_up() -> bool:
	if docking != null and docking.state != DockingSequence.State.NONE:
		return true
	return anchor != null and anchor.state != Anchor.State.UP


func _in_zone() -> bool:
	if docking == null:
		return false
	for z: Node in docking.zones:
		if z is DockZone and (z as DockZone).inside:
			return true
		if z is MarinaGate and (z as MarinaGate).in_basin:
			return true
	return false
