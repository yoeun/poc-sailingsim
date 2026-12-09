class_name AutoTraffic
extends RefCounted
## Auto-sail and the rules of the road (ticket 36): with auto-sail steering, the player's boat
## acts on the most urgent encounter as the AI boats do. Give way (TCPA <= act_tcpa_s): under
## power 30 deg to starboard, under sail bear away 30 deg (head up for a boat abaft the beam);
## as stand-on it holds its course. The
## course is handed to Autopilot.avoid_override and refreshed while the action lasts, until the
## CPA is past and the other boat more than clear_m away. Kept out of autopilot.gd (at its lint
## size limit). Traffic ticks it with its rules.

const LUFF_MIN_TWA_DEG: float = 45.0

var cfg: TrafficConfig
var active: bool = false
var role: Colregs.Role = Colregs.Role.NONE
var heading: float = 0.0
var other_id: StringName = &""
## (own, other) -> Colregs.Role: Traffic.locked_role (the encounter's role); default Colregs.role.
var role_fn: Callable = Colregs.role


func _init(c: TrafficConfig) -> void:
	cfg = c


## own: the player's vessel dict (plus "twa"); others: the AI vessels (each with "id").
func tick(ap: Autopilot, own: Dictionary, others: Array[Dictionary]) -> void:
	if ap == null or not ap.enabled or ap.paused_by_sequence or own.is_empty():
		active = false
		return
	if active:
		var o: Dictionary = _find(others, other_id)
		if o.is_empty() or _clear(own, o):
			active = false
	if not active:
		_pick(own, others)
	if active:
		ap.avoid_override(heading, 1.0, Clock.sim_time + cfg.rules_every_s * 2.0 + 0.05)


func _pick(own: Dictionary, others: Array[Dictionary]) -> void:
	var best_t: float = INF
	var pick: Dictionary = {}
	var pick_role: Colregs.Role = Colregs.Role.NONE
	for o: Dictionary in others:
		if not bool(o.get("moving", true)):
			continue
		var r: Colregs.Role = role_fn.call(own, o)
		if r == Colregs.Role.NONE:
			continue
		var c: Vector2 = Colregs.cpa(own["pos"], own["vel"], o["pos"], o["vel"])
		if c.y <= cfg.act_tcpa_s and c.y < best_t:
			best_t = c.y
			pick = o
			pick_role = r
	if pick.is_empty():
		return
	active = true
	role = pick_role
	other_id = StringName(str(pick.get("id", "")))
	var h: float = float(own["heading"])
	if pick_role == Colregs.Role.STAND_ON:
		heading = h
	elif int(own.get("kind", Colregs.Kind.SAIL)) == Colregs.Kind.SAIL:
		var rel: float = Colregs.rel_bearing_deg(own["pos"], h, pick["pos"])
		heading = sail_give_way(h, float(own.get("twa", 0.0)), rel, cfg.bear_away_deg)
	else:
		heading = wrapf(h + deg_to_rad(cfg.give_way_turn_deg), 0.0, TAU)


## The CPA is past (opening) and the boats more than clear_m apart.
func _clear(own: Dictionary, o: Dictionary) -> bool:
	var p: Vector2 = own["pos"]
	var q: Vector2 = o["pos"]
	var c: Vector2 = Colregs.cpa(p, own["vel"], q, o["vel"])
	return (c.y < 0.0 and p.distance_to(q) > cfg.clear_m) or p.distance_to(q) > cfg.look_m


## A sailboat's give-way heading: bear away by deg to pass astern of a boat forward of the beam
## (rel_deg, relative bearing); for one abaft the beam (a leeward boat converging from abeam)
## head up by deg instead, never closer than LUFF_MIN_TWA_DEG to the wind.
static func sail_give_way(h: float, twa: float, rel_deg: float, deg: float) -> float:
	if rel_deg <= 90.0 or rel_deg >= 270.0:
		return bear_away(h, twa, deg)
	var s: float = 1.0 if twa >= 0.0 else -1.0
	var t: float = maxf(absf(twa) - deg_to_rad(deg), deg_to_rad(LUFF_MIN_TWA_DEG))
	return wrapf(h + twa - s * t, 0.0, TAU)


## Heading after bearing away by deg from heading h with true wind angle twa (+ starboard),
## the wind angle kept under AiBoat.BEAR_AWAY_MAX_DEG (no gybe).
static func bear_away(h: float, twa: float, deg: float) -> float:
	var s: float = 1.0 if twa >= 0.0 else -1.0
	var wf: float = h + twa
	var t: float = minf(absf(twa) + deg_to_rad(deg), deg_to_rad(AiBoat.BEAR_AWAY_MAX_DEG))
	return wrapf(wf - s * t, 0.0, TAU)


static func _find(list: Array[Dictionary], id: StringName) -> Dictionary:
	for o: Dictionary in list:
		if StringName(str(o.get("id", ""))) == id:
			return o
	return {}
