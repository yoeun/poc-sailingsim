extends QualityScript
## leg_cadence (#17, behaviour only): 45 sim minutes of auto-sail harbour legs in the
## Calder Islands at x1 with the leg planner on (as in the Cruise game) and natural wildlife
## rolls left as they are: Port Calder -> Isla Verde -> Port Calder -> Saltwind -> Port Calder
## -> Coral Bay, each leg to a point 150 m off the harbour's entrance on the leg's line. The
## result lists every encounter (kind, time, distance from the boat) from LegPlanner.history and
## the gate numbers: enc_count, enc_gap_min_s and enc_repeats (the planner's own starts, planned
## and route buoys; natural spawns are listed but never chosen, so they are left out),
## enc_in_quiet, enc_boat_cpa_min_m, enc_contacts (player and AI), ai_groundings and
## wildlife_ms_p999 and _max (MarineLife's step + fish + the bait balls' step, wall clock, headless;
## wildlife_parts_ms lists the largest of each and of the planner's whole frame).

const LEGS: Array[StringName] = [
	&"port_calder_cargo",
	&"isla_verde_dock",
	&"port_calder_cargo",
	&"saltwind_dock",
	&"port_calder_cargo",
	&"coral_bay_dock",
]
const OFF_ENTRANCE_M: float = 150.0
const DT: float = 1.0 / 60.0

var lp: LegPlanner
var _ml: MarineLife
var _traffic: Traffic
var _ent: Dictionary = {}
var _leg: int = 1
var _next: bool = false
var _seen: int = 0
var _list: Array = []
var _in_quiet: int = 0
var _boats: Dictionary = {}  # AiBoat -> min distance
var _contacts: int = 0
var _wildlife_usec := PackedInt32Array()  # one sample per frame
var _parts_max: Array[int] = [0, 0, 0, 0]  # marine step, fish, bait balls, planner frame


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	lp = world.get("leg_planner") as LegPlanner
	lp.active = true  # World.leg_encounters (the Cruise game's setting)
	_ml = world.get("marine_life") as MarineLife
	_traffic = world.get("traffic") as Traffic
	_ent = RouteMarks.dock_entrances(world.get("region"))
	var p: Vector2 = _point(0)
	teleport(p, bearing(p, _point(1)))
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	Events.boat_contact.connect(func(_id: StringName, _s: float) -> void: _contacts += 1)
	boat.autopilot.toggle()
	boat.autopilot.arrived.connect(_on_arrived)
	_go()


func tick(_t: float) -> void:
	if _next:
		_next = false
		_go()
	if runner.get("mode") == "telemetry":
		var cam: Vector3 = Vector3(boat.physics.pos.x, 10.0, boat.physics.pos.y)
		_ml.fish.update(DT, cam, _ml)
		var us: int = _ml.step_usec + _ml.fish.update_usec + lp.balls_usec
		_wildlife_usec.append(us)
		_parts_max[0] = maxi(_parts_max[0], _ml.step_usec)
		_parts_max[1] = maxi(_parts_max[1], _ml.fish.update_usec)
		_parts_max[2] = maxi(_parts_max[2], lp.balls_usec)
		_parts_max[3] = maxi(_parts_max[3], lp.frame_usec)
	_watch()


func result() -> Dictionary:
	var own: Array = []
	var repeats: int = 0
	var gap_min: float = INF
	for e: Dictionary in lp.history:
		if bool(e["natural"]):
			continue
		if not own.is_empty():
			var prev: Dictionary = own[own.size() - 1]
			gap_min = minf(gap_min, float(e["real_s"]) - float(prev["real_s"]))
			repeats += 1 if e["kind"] == prev["kind"] else 0
		own.append(e)
	var cpa: float = -1.0
	for b: Variant in _boats:
		cpa = float(_boats[b]) if cpa < 0.0 else minf(cpa, float(_boats[b]))
	return {
		"encounters": _list,
		"enc_count": lp.history.size(),
		"enc_gap_min_s": snappedf(gap_min, 0.1) if gap_min < INF else -1.0,
		"enc_repeats": repeats,
		"enc_in_quiet": _in_quiet,
		"enc_boat_cpa_min_m": snappedf(cpa, 0.1),
		"enc_boats": _boats.size(),
		"enc_contacts": _contacts + _traffic.ai_contacts,
		"ai_groundings": _traffic.ai_groundings,
		"wildlife_ms_p999": percentile_ms(_wildlife_usec, 0.999),
		"wildlife_ms_max": percentile_ms(_wildlife_usec, 1.0),
		"legs_done": _leg - 1,
		"wildlife_parts_ms": _parts_max.map(func(u: int) -> float: return u / 1000.0),
	}


func _point(i: int) -> Vector2:
	var here: Vector2 = _ent[LEGS[i]][0]
	var other: Vector2 = _ent[LEGS[i + 1 if i + 1 < LEGS.size() else i - 1]][0]
	if i > 0:
		other = _ent[LEGS[i - 1]][0]
	return here + (other - here).normalized() * OFF_ENTRANCE_M


func _go() -> void:
	boat.autopilot.set_destination(_point(_leg), &"point", &"leg")


func _on_arrived(_kind: StringName, _id: StringName) -> void:
	mark("arrived_%d" % _leg)
	_leg += 1
	if _leg >= LEGS.size():
		finish()
		return
	_next = true


## New history entries (listed; a planned one checked against the quiet zones) and the closest
## approach of every planned AI boat.
func _watch() -> void:
	while _seen < lp.history.size():
		var e: Dictionary = lp.history[_seen]
		_seen += 1
		var at: Vector2 = e["at"]
		var natural: bool = bool(e["natural"])
		(
			_list
			. append(
				{
					"kind": str(e["kind"]),
					"real_s": snappedf(float(e["real_s"]), 0.1),
					"distance_m": snappedf(at.distance_to(boat.physics.pos), 1.0),
					"natural": natural,
				}
			)
		)
		if not natural and not lp.clear_of_quiet(boat.physics.pos):
			_in_quiet += 1
		var b: Variant = lp.current.get("boat") if e["kind"] == &"boat" else null
		if b != null and is_instance_valid(b):
			_boats[b] = INF
	for b: Variant in _boats:
		if is_instance_valid(b):
			var d: float = (b as AiBoat).pos.distance_to(boat.physics.pos)
			_boats[b] = minf(float(_boats[b]), d)
