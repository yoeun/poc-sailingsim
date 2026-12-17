class_name Traffic
extends Node
## AI traffic (#66, spec section 26): the region's fleet (RegionData.traffic, a
## TrafficFleet) lies in its home berths and leaves on the game clock; Traffic keeps the
## timetables, steps the boats (World.sim_step, before the player's boat, so the contact layer
## sees them where they are), applies the rules of the road between every pair of vessels
## (Colregs; the player counts as POWER with the engine running, else SAIL), keeps the record of
## encounters (encounter_resolved), runs the player's collision warning and auto-sail's
## give-way (AutoTraffic), moves boats far from the player on rails during a passage, spawns
## the Learn encounters, and saves (SaveGame "ai_boats"). AI boats replace the static boats in
## their home slips (and the freighter at the cargo quay), so the visitor berths stay free.

signal encounter_resolved(other_id: StringName, role: Colregs.Role, cpa_m: float)
## #11: a boat left its berth (a ferry's horn, tests).
signal departed(boat_id: StringName)

const CONFIG_PATH := "res://data/traffic_config.tres"
const KN: float = 0.514444
const PLAYER_ID: StringName = &"player"
const HOME_MATCH_M: float = 1.0
const STOPPED_MPS: float = 0.3
const HARBOUR_CENTRE_AB := Vector2(95.0, 0.0)  # MarinaShape (a, b) of the slow zone's centre
const LANE_ZONE_M: float = 100.0  # a single lane runs to this far outside the slow zone
const TIMETABLE_PRIORITY_S: float = 900.0  # game seconds
const ICE_LOOK_S: float = 0.06  # #18: an AI boat looks at the ice every 4th step of 1/60 s
const ENCOUNTER_GAP_S: float = 60.0  # a pair's next encounter starts at least this long after
## Learn encounter kinds (#89 K5/C12).
const KINDS: Array[StringName] = [
	&"head_on_power",
	&"crossing_power_starboard",
	&"overtaking",
	&"sail_port_starboard",
	&"sail_windward_leeward",
	&"ship_in_channel",
]

var cfg: TrafficConfig
var fleet: TrafficFleet
var player: PlayerBoat  # null in tests that drive player_fn
## () -> Dictionary: the player's vessel ({} for none). Default: from `player`.
var player_fn: Callable = Callable()
var passage: Passage = null
var docking: DockingSequence = null
var warning: CollisionWarning
var auto: AutoTraffic
var harbours := PackedVector2Array()  # marina basin centres (the slow zone)
var ground_boost: GroundBoost = null  # #135: the boats' ground boost (null: 1.0)
## Every finished encounter: { a, b, role_a, role_b, min_m, ok, t } (quality report).
var encounter_log: Array[Dictionary] = []
## The last encounter the player was in: { other, role, min_m, by_hand } (GiveWayChecker).
var last_resolved: Dictionary = {}
var ai_contacts: int = 0  # AI boats overlapping each other (should stay 0)
var ai_groundings: int = 0  # AI boats in water shallower than their draft (should stay 0)
var fleet_spawned: bool = false
var play_sounds: bool = true  # #11: the ferry's horn; tests turn the audio off
## Issue #87: safe speed in Learn's fog (AiFogSignals sets 5 kn; INF = no cap): every boat's
## speed_cap, and spawned encounters run no faster.
var speed_cap_mps: float = INF
## Issue #18: the world's ice field (null: none). With contact ice, an AI boat in or just ahead
## of the zone is capped at ai_ice_kn (under fog's cap when that is lower) and pushes the
## contact pieces round its hull aside (IceAi). Traffic ticks before the ice step.
var ice: IceField = null

var _boats: Array[AiBoat] = []
var _encounters: Dictionary = {}  # "a|b" -> { a, b, role_a, role_b, min_m, by_hand, t }
var _ended: Dictionary = {}  # "a|b" -> Clock.sim_time the pair's last encounter ended
var _rules_t: float = 0.0
var _rng := RandomNumberGenerator.new()
var _islands: Array[Island] = []
var _spawned: int = 0
var _touching: Dictionary = {}  # "a|b" -> true while two AI hulls overlap
var _aground: Dictionary = {}  # id -> true while aground


func _init() -> void:
	cfg = load(CONFIG_PATH) as TrafficConfig
	if cfg == null:
		cfg = TrafficConfig.new()
	warning = CollisionWarning.new(cfg)
	auto = AutoTraffic.new(cfg)
	warning.role_fn = locked_role
	auto.role_fn = locked_role


func _exit_tree() -> void:
	for b: AiBoat in _boats:
		ContactWorld.moving.erase(b)


## The region's fleet file (null = no fleet) and its islands (for the home berths).
func setup(region_fleet: TrafficFleet, islands: Array[Island]) -> void:
	fleet = region_fleet
	_islands = islands
	_rng.seed = Game.rng_seed(Game.RNG_TRAFFIC)
	for isl: Island in islands:
		var ms := IslandShapes.shape(isl.data) as IslandShapes.MarinaShape if isl.data else null
		if ms != null:  # the basin centre: between the slips and the gap
			harbours.append(ms.world_ab(HARBOUR_CENTRE_AB.x, HARBOUR_CENTRE_AB.y))


## Puts the fleet in its home berths (Cruise, the attract scene, Learn lessons with
## ai_traffic, the traffic quality scenarios).
func spawn_fleet() -> void:
	if fleet == null or fleet_spawned:
		return
	fleet_spawned = true
	var i: int = 0
	for d: AiBoatData in fleet.boats:
		var b := AiBoat.new()
		add_child(b)
		b.setup(d, cfg, Game.rng_seed(Game.RNG_TRAFFIC) + 31 * (i + 1))
		b.next_depart = _first_departure(d)
		_add(b)
		_claim_home(d)
		_place_working(b)
		i += 1


func boats() -> Array[AiBoat]:
	return _boats.duplicate()


func boat_by_id(id: StringName) -> AiBoat:
	for b: AiBoat in _boats:
		if b.id == id:
			return b
	return null


## One simulation step (before the player's boat).
func tick(dt: float) -> void:
	if _boats.is_empty() and not warning.active:
		return
	var p_pos: Vector2 = _player_pos()
	var rails: bool = passage != null and passage.active
	var in_ice: bool = ice != null and ice.contact_on
	for b: AiBoat in _boats:
		b.speed_cap = speed_cap_mps
		var look: bool = false
		if in_ice:
			# Issue #18: the ice cap and the shove are looked at every ICE_LOOK_S, not every step (the
			# ice step's budget); a boat moves 0.4 m in that time and the shove keeps 4 m clear.
			b.ice_t += dt
			look = b.ice_t >= ICE_LOOK_S
			if look:
				b.ice_slow = is_finite(ice.ai_cap_mps(b.pos, b.heading))
			if b.ice_slow:
				b.speed_cap = minf(speed_cap_mps, ice.config.ai_ice_kn * AiBoat.KN)
		elif b.ice_slow:
			b.ice_slow = false
		b.harbour_hold = _must_hold(b)
		if ground_boost != null:  # #135: 1.0 in the harbour slow zones, fading out from them
			b.boost = ground_boost.factor_at(b.pos, harbours, cfg.harbour_m)
		_timetable(b)
		b.on_rails = rails and b.pos.distance_to(p_pos) > cfg.rails_m
		if b.on_rails:
			b.step_rails(dt)
		else:
			b.step(dt, harbours)
			if look:
				ice.shove_aside(b.pos, b.vel, b.hull_radius())
		if look:
			b.ice_t = 0.0
	_rules_t += dt
	if _rules_t >= cfg.rules_every_s:
		var h: float = _rules_t
		_rules_t = 0.0
		_rules(h)
	_despawn_encounters(p_pos)


## Skip time (World.skip_to): boats under way move on along their routes on rails.
func on_skip(game_s: float) -> void:
	var real_s: float = game_s / maxf(Clock.day_rate, 1e-6)
	for b: AiBoat in _boats:
		var left: float = real_s
		while left > 0.0 and b.is_moving():
			b.step_rails(minf(left, 10.0))
			left -= 10.0
		b.on_rails = false


# --- timetable ---


func _first_departure(d: AiBoatData) -> float:
	var now: float = Clock.game_time
	if AiSchedule.is_daily(d):
		return AiSchedule.first_departure(d, now, _rng)
	var day0: float = now - Clock.time_of_day() * 3600.0
	var t: float = day0 + d.first_depart_h * 3600.0
	if d.round_h > 0.0:
		while t < now:
			t += d.round_h * 3600.0
		return t
	if t < now:
		t = now + _rng.randf_range(0.1, maxf(d.wait_h_max, 0.2)) * 3600.0
	return t


## A fishing boat that left at dawn is already on its ground when the game starts mid-morning
## (#11): placed working until its afternoon return, else it waits for tomorrow's dawn.
func _place_working(b: AiBoat) -> void:
	var d: AiBoatData = b.data
	if not d.daily or d.work_route.size() < 2 or d.routes.is_empty():
		return
	var now: float = Clock.game_time
	var slot: float = AiSchedule.dawn_slot(d, AiSchedule.day_of(now))
	var until: float = AiSchedule.stop_end(d, slot, _rng)
	if now >= slot and now < until - 900.0:
		b.place_working(_rng.randi_range(0, d.routes.size() - 1), until)


func _timetable(b: AiBoat) -> void:
	if b.encounter:
		return
	var now: float = Clock.game_time
	# Issue #18: a ferry held up by the ice sails late, but not past the day's last departure
	# hour: it keeps to the next slot (never a night crossing). Only with contact ice.
	if (
		ice != null
		and ice.contact_on
		and b.state == AiBoat.State.DOCKED
		and now >= b.next_depart
		and AiSchedule.past_last_slot(b.data, b.next_depart, now)
	):
		b.next_depart = AiSchedule.next_departure(b.data, now, _rng)
		return
	if (
		b.state == AiBoat.State.DOCKED
		and now >= b.next_depart
		and not b.data.routes.is_empty()
		and _lane_clear(b)
		and not _timetable_boat_due(b)
	):
		var n: int = b.data.routes.size()
		var i: int = b.trips % n if b.data.alternate else _rng.randi_range(0, n - 1)
		b.late_s = maxf(0.0, now - b.next_depart)
		b.depart(i)
		if AiSchedule.is_daily(b.data):
			b.next_depart = AiSchedule.next_departure(b.data, b.next_depart, _rng)
		elif b.data.round_h > 0.0:
			b.next_depart += b.data.round_h * 3600.0
		if b.data.horn_on_depart and play_sounds and b.is_inside_tree():
			Cues.play(AiBoat.HORN_CUE, Vector3(b.pos.x, AiBoat.HORN_Y_M, b.pos.y))
		departed.emit(b.id)
	elif (
		(b.state == AiBoat.State.STOPPED or b.state == AiBoat.State.FISHING) and now >= b.stop_until
	):
		b.go_home()


## A boat on a timetable (the ferry) is due to leave within TIMETABLE_PRIORITY_S: the others in
## the harbour wait for it (#11: the ferry keeps its slot within 15 minutes).
func _timetable_boat_due(b: AiBoat) -> bool:
	if AiSchedule.is_windowed(b.data):
		return false
	var now: float = Clock.game_time
	for o: AiBoat in _boats:
		if o != b and AiSchedule.is_windowed(o.data) and o.state == AiBoat.State.DOCKED:
			if absf(o.next_depart - now) < TIMETABLE_PRIORITY_S:
				return true
	return false


## No other boat under way within lane_clear_m of this boat's berth or its first waypoint (a
## boat waits in its berth until the fairway is clear).
func _lane_clear(b: AiBoat) -> bool:
	var r0: PackedVector2Array = b.data.routes[0]
	var lane: Vector2 = r0[mini(1, r0.size() - 1)]
	var line: PackedVector2Array = _lane_line(r0) if b.data.single_lane else PackedVector2Array()
	for o: AiBoat in _boats:
		if o == b or not o.is_moving():
			continue
		if not line.is_empty() and _in_lane(o, line, b.data.length_m):
			return false
		if (
			o.pos.distance_to(lane) < cfg.lane_clear_m
			or o.pos.distance_to(b.pos) < cfg.lane_clear_m
		):
			return false
	return true


## The single-lane fairway (#11): a route's line from the berth to the first point outside the
## harbour zone (harbour_m + LANE_ZONE_M of a basin centre).
func _lane_line(route: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in route:
		out.append(p)
		var inside: bool = false
		for h: Vector2 in harbours:
			inside = inside or p.distance_to(h) < cfg.harbour_m + LANE_ZONE_M
		if not inside:
			break
	return out


func _in_lane(o: AiBoat, line: PackedVector2Array, own_len: float) -> bool:
	var best: float = INF
	for i: int in line.size() - 1:
		var q: Vector2 = Geometry2D.get_closest_point_to_segment(o.pos, line[i], line[i + 1])
		best = minf(best, o.pos.distance_to(q))
	return best < cfg.hold_lane_m + (own_len + o.data.length_m) * 0.5


## A boat coming home waits outside the harbour while another leaves through its single lane.
func _must_hold(b: AiBoat) -> bool:
	if not b.data.single_lane or b.outbound or b.encounter or b.state != AiBoat.State.UNDERWAY:
		return false
	if b.route.is_empty():
		return false
	var d: float = INF
	for h: Vector2 in harbours:
		d = minf(d, b.pos.distance_to(h))
	var edge: float = cfg.harbour_m + LANE_ZONE_M
	if d <= edge or d > edge + cfg.lane_watch_m:
		return false  # already in the harbour, or still far off
	var line: PackedVector2Array = _lane_line(b.route)
	for o: AiBoat in _boats:
		if o != b and o.outbound and o.is_moving() and _in_lane(o, line, b.data.length_m):
			return true
	return false


# --- rules of the road ---


func _rules(dt: float) -> void:
	var own: Dictionary = player_vessel()
	var vs: Array[Dictionary] = []
	for b: AiBoat in _boats:
		b.in_channel = in_channel(b.pos)
	for b: AiBoat in _boats:
		if b.state != AiBoat.State.DOCKED and not b.on_rails:
			vs.append(b.vessel())
	if not own.is_empty():
		var all: Array[Dictionary] = vs.duplicate()
		warning.tick(dt, own, all)
		auto.tick(player.autopilot if player != null else null, own, all)
	else:
		warning.tick(dt, {}, [] as Array[Dictionary])
	var everyone: Array[Dictionary] = vs.duplicate()
	if not own.is_empty():
		everyone.append(own)
	_track_encounters(everyone)
	for b: AiBoat in _boats:
		if b.state == AiBoat.State.DOCKED or b.on_rails:
			continue
		_act(b, b.vessel(), everyone)
	_check_hulls()


## The AI boat's own action: give way, stand on (Rule 17 at the last moment) or carry on. In a
## harbour only a close pass counts (harbour_cpa_m within harbour_tcpa_s) and the give-way boat
## stops; of two boats stopped for each other the one with the smaller id goes on (yielded_to).
func _act(b: AiBoat, me: Dictionary, everyone: Array[Dictionary]) -> void:
	if not b.is_moving():
		return
	if b.yielded_to != &"":
		var y: Dictionary = _find(everyone, b.yielded_to)
		if y.is_empty() or _clear_of(b, me, y):
			b.yielded_to = &""
	if b.avoiding:
		var o: Dictionary = _find(everyone, b.avoid_other)
		if o.is_empty() or _clear_of(b, me, o):
			b.avoiding = false
			b.avoid_rule17 = false
		elif b.avoid_t > cfg.avoid_max_s * 3.0:  # far too long: back to the route, done with it
			b.avoiding = false
			b.avoid_rule17 = false
			b.yielded_to = b.avoid_other
		elif b.avoid_t > cfg.avoid_max_s or b.off_route() > cfg.avoid_max_off_m:
			b.avoid_heading = b.leg_bearing()  # far enough off: run parallel to the route
		elif _gives_precedence(b, o):
			b.avoiding = false
			b.avoid_rule17 = false
			b.yielded_to = b.avoid_other
		elif not b.avoid_rule17 and _last_moment(me, o, b):
			_start_rule17(b, me, o)
		return
	var best_t: float = INF
	var pick: Dictionary = {}
	for o: Dictionary in everyone:
		var op: Vector2 = o["pos"]
		if o["id"] == b.id or o["id"] == b.yielded_to or b.pos.distance_to(op) > cfg.look_m:
			continue
		var r: Colregs.Role = locked_role(me, o)
		var c: Vector2 = Colregs.cpa(me["pos"], me["vel"], o["pos"], o["vel"])
		if b.in_harbour and (c.x >= cfg.harbour_cpa_m or c.y > cfg.harbour_tcpa_s):
			continue
		if r == Colregs.Role.GIVE_WAY or r == Colregs.Role.BOTH_GIVE_WAY:
			if c.y <= cfg.act_tcpa_s and c.y < best_t:
				best_t = c.y
				pick = o
		elif r == Colregs.Role.STAND_ON and _last_moment(me, o, b):
			_start_rule17(b, me, o)
			return
	if not pick.is_empty():
		_start_give_way(b, me, pick)


## own's role in its encounter with other: the role it had when the encounter began (a
## crossing stays a crossing when the give-way boat's turn puts it abaft the other's beam);
## role_of when there is no encounter yet.
func locked_role(own: Dictionary, other: Dictionary) -> Colregs.Role:
	var e: Dictionary = _encounters.get(_key(own.get("id", ""), other.get("id", "")), {})
	if e.is_empty():
		return role_of(own, other)
	if e["a"] == own.get("id", ""):
		return e["role_a"] as Colregs.Role
	return e["role_b"] as Colregs.Role


## Colregs.role, and a vessel lying stopped (at anchor, off a dock) is kept clear of by whoever
## moves when it would pass within stopped_clear_m: the mover gives way, the stopped one stands
## on.
func role_of(me: Dictionary, o: Dictionary) -> Colregs.Role:
	var me_moving: bool = bool(me.get("moving", true))
	var o_moving: bool = bool(o.get("moving", true))
	if me_moving and o_moving:
		return Colregs.role(me, o)
	if not me_moving and not o_moving:
		return Colregs.Role.NONE
	var c: Vector2 = Colregs.cpa(me["pos"], me["vel"], o["pos"], o["vel"])
	if c.x >= cfg.stopped_clear_m or c.y < 0.0 or c.y > Colregs.ROLE_TCPA_S:
		return Colregs.Role.NONE
	return Colregs.Role.GIVE_WAY if me_moving else Colregs.Role.STAND_ON


func _start_give_way(b: AiBoat, me: Dictionary, o: Dictionary) -> void:
	b.avoiding = true
	b.avoid_t = 0.0
	b.avoid_rule17 = false
	b.avoid_other = StringName(str(o["id"]))
	b.avoid_speed = 1.0
	if b.data.keep_route and int(me["kind"]) != Colregs.Kind.SAIL:
		b.avoid_heading = AiBoat.ON_ROUTE  # it steers on its route, only slower
		b.avoid_speed = 0.0 if b.in_harbour else cfg.keep_route_factor
		return
	if int(me["kind"]) == Colregs.Kind.SAIL:
		var rel: float = Colregs.rel_bearing_deg(b.pos, b.heading, o["pos"])
		b.avoid_heading = AutoTraffic.sail_give_way(b.heading, b.twa, rel, cfg.bear_away_deg)
		return
	var h: float = wrapf(b.heading + deg_to_rad(cfg.give_way_turn_deg), 0.0, TAU)
	if b.in_harbour:  # no room to turn between the pontoons: stop and let the other pass
		b.avoid_heading = AiBoat.ON_ROUTE
		b.avoid_speed = 0.0
	elif _near_harbour(b.pos) or not _clear_water(b, h):
		# A turn would run into the shallows or out of the harbour approach: slow down instead.
		b.avoid_heading = AiBoat.ON_ROUTE
		b.avoid_speed = cfg.slow_factor
	else:
		b.avoid_heading = h


## Rule 17: the stand-on vessel's own action when the give-way vessel has not acted: hard to
## starboard (sail: bear away hard), never to port for a vessel on its own port side.
func _start_rule17(b: AiBoat, me: Dictionary, o: Dictionary) -> void:
	b.avoiding = true
	b.avoid_t = 0.0
	b.avoid_rule17 = true
	b.avoid_other = StringName(str(o["id"]))
	b.avoid_speed = 1.0
	var starboard: float = wrapf(b.heading + deg_to_rad(cfg.last_turn_deg), 0.0, TAU)
	if b.data.keep_route and int(me["kind"]) != Colregs.Kind.SAIL:
		b.avoid_heading = AiBoat.ON_ROUTE
		b.avoid_speed = 0.0 if b.in_harbour else cfg.keep_route_factor
		return
	if b.in_harbour:
		b.avoid_heading = AiBoat.ON_ROUTE
		b.avoid_speed = 0.0
		return
	if int(me["kind"]) != Colregs.Kind.SAIL and not _clear_water(b, starboard):
		# #11: a hard turn would run into shallows or a breakwater (the harbour mouth): slow down.
		b.avoid_heading = AiBoat.ON_ROUTE
		b.avoid_speed = cfg.slow_factor
		return
	b.avoid_heading = starboard
	if int(me["kind"]) == Colregs.Kind.SAIL:
		var away: float = AutoTraffic.bear_away(b.heading, b.twa, cfg.last_turn_deg)
		var to_port: bool = angle_difference(b.heading, away) < 0.0
		var rel: float = Colregs.rel_bearing_deg(b.pos, b.heading, o["pos"])
		var other_port: bool = rel > 180.0
		if not (to_port and other_port):  # Rule 17(c)
			b.avoid_heading = away


func _last_moment(me: Dictionary, o: Dictionary, b: AiBoat) -> bool:
	if b.avoid_rule17:
		return false
	var c: Vector2 = Colregs.cpa(me["pos"], me["vel"], o["pos"], o["vel"])
	return c.x < cfg.last_cpa_m and c.y >= 0.0 and c.y <= cfg.last_tcpa_s


## Two boats stopped for each other in a harbour: the one with the smaller id goes on.
func _gives_precedence(b: AiBoat, o: Dictionary) -> bool:
	if b.avoid_speed > 0.0:
		return false
	var ov: Vector2 = o["vel"]
	return ov.length() < STOPPED_MPS and String(b.id) < str(o["id"])


## The CPA is past (the range opening) and the boats more than clear_m apart; in a harbour,
## once the other no longer comes within harbour_cpa_m.
func _clear_of(b: AiBoat, me: Dictionary, o: Dictionary) -> bool:
	var p: Vector2 = me["pos"]
	var q: Vector2 = o["pos"]
	var c: Vector2 = Colregs.cpa(p, me["vel"], q, o["vel"])
	var d: float = p.distance_to(q)
	if b.in_harbour and (c.x >= cfg.harbour_cpa_m or (c.y < 0.0 and d > cfg.harbour_cpa_m)):
		return true
	return (c.y < 0.0 and d > cfg.clear_m) or d > cfg.look_m


## In a harbour's approach (within approach_m of its centre).
func _near_harbour(p: Vector2) -> bool:
	for h: Vector2 in harbours:
		if p.distance_to(h) < cfg.approach_m:
			return true
	return false


## Water deep enough along heading h for turn_probe_m.
func _clear_water(b: AiBoat, h: float) -> bool:
	var dir := Vector2(sin(h), -cos(h))
	for k: int in range(1, 5):
		var q: Vector2 = b.pos + dir * cfg.turn_probe_m * float(k) / 4.0
		if Seabed.depth_below_lat(q) < b.data.draft_m + cfg.probe_clear_m:
			return false
	return true


# --- encounters ---


func _track_encounters(everyone: Array[Dictionary]) -> void:
	var seen: Dictionary = {}
	for i: int in everyone.size():
		for j: int in range(i + 1, everyone.size()):
			var a: Dictionary = everyone[i]
			var c: Dictionary = everyone[j]
			if not bool(a.get("moving", true)) and not bool(c.get("moving", true)):
				continue
			var d: float = (a["pos"] as Vector2).distance_to(c["pos"])
			if d > cfg.look_m:
				continue
			var key: String = _key(a["id"], c["id"])
			var e: Dictionary = _encounters.get(key, {})
			var ra: Colregs.Role = role_of(a, c)
			var rc: Colregs.Role = role_of(c, a)
			if e.is_empty():
				if ra == Colregs.Role.NONE and rc == Colregs.Role.NONE:
					continue
				if Clock.sim_time - float(_ended.get(key, -INF)) < ENCOUNTER_GAP_S:
					continue
				e = {
					"a": a["id"],
					"b": c["id"],
					"role_a": ra,
					"role_b": rc,
					"min_m": d,
					"by_hand": true,
					"t": Clock.sim_time,
				}
				_encounters[key] = e
			seen[key] = true
			e["min_m"] = minf(float(e["min_m"]), d)
			if int(e["role_a"]) == Colregs.Role.NONE:
				e["role_a"] = ra
			if int(e["role_b"]) == Colregs.Role.NONE:
				e["role_b"] = rc
			if player != null and player.autopilot.enabled:
				e["by_hand"] = false
			var cc: Vector2 = Colregs.cpa(a["pos"], a["vel"], c["pos"], c["vel"])
			if cc.y < 0.0 and d > cfg.encounter_end_m:
				_end_encounter(key)
	for key: String in _encounters.keys():
		if not seen.has(key):
			_end_encounter(key)


func _end_encounter(key: String) -> void:
	var e: Dictionary = _encounters.get(key, {})
	_encounters.erase(key)
	if e.is_empty():
		return
	_ended[key] = Clock.sim_time
	var ra: int = int(e["role_a"])
	var rb: int = int(e["role_b"])
	e["ok"] = roles_agree(ra as Colregs.Role, rb as Colregs.Role)
	encounter_log.append(e)
	var other: StringName = &""
	var role: int = -1
	if e["a"] == PLAYER_ID:
		other = e["b"]
		role = ra
	elif e["b"] == PLAYER_ID:
		other = e["a"]
		role = rb
	if role < 0:
		return
	last_resolved = {
		"other": other,
		"role": role,
		"min_m": float(e["min_m"]),
		"by_hand": bool(e["by_hand"]),
	}
	encounter_resolved.emit(other, role as Colregs.Role, float(e["min_m"]))


## The two roles of an encounter fit together: one gives way and the other stands on, or both
## give way (head-on).
static func roles_agree(a: Colregs.Role, b: Colregs.Role) -> bool:
	if a == Colregs.Role.BOTH_GIVE_WAY or b == Colregs.Role.BOTH_GIVE_WAY:
		return a == b
	if a == Colregs.Role.GIVE_WAY:
		return b == Colregs.Role.STAND_ON or b == Colregs.Role.GIVE_WAY
	if a == Colregs.Role.STAND_ON:
		return b == Colregs.Role.GIVE_WAY
	return b != Colregs.Role.STAND_ON


static func _key(a: Variant, b: Variant) -> String:
	var x: String = str(a)
	var y: String = str(b)
	return x + "|" + y if x < y else y + "|" + x


## AI hulls overlapping each other, and AI boats aground (counted once per episode).
func _check_hulls() -> void:
	for i: int in _boats.size():
		var a: AiBoat = _boats[i]
		if a.state == AiBoat.State.DOCKED:
			continue
		var low: bool = Seabed.has_region() and Seabed.depth(a.pos) < a.data.draft_m
		if low and not _aground.has(a.id):
			ai_groundings += 1
			push_warning("AI boat %s aground at %s" % [a.id, a.pos])
		if low:
			_aground[a.id] = true
		else:
			_aground.erase(a.id)
		for j: int in range(i + 1, _boats.size()):
			var b: AiBoat = _boats[j]
			var key: String = _key(a.id, b.id)
			var touch: bool = hulls_overlap(a, b)
			if touch and not _touching.has(key):
				ai_contacts += 1
				push_warning("AI boats %s and %s touch at %s" % [a.id, b.id, a.pos])
			if touch:
				_touching[key] = true
			else:
				_touching.erase(key)


static func hulls_overlap(a: AiBoat, b: AiBoat) -> bool:
	var ra: float = HullOutline.radius(a.outline)
	var rb: float = HullOutline.radius(b.outline)
	if a.pos.distance_to(b.pos) > ra + rb:
		return false
	var pa: PackedVector2Array = world_outline(a)
	var pb: PackedVector2Array = world_outline(b)
	return Geometry2D.intersect_polygons(pa, pb).size() > 0


static func world_outline(b: AiBoat) -> PackedVector2Array:
	var f := Vector2(sin(b.heading), -cos(b.heading))
	var s := Vector2(cos(b.heading), sin(b.heading))
	var out := PackedVector2Array()
	for p: Vector2 in b.outline:
		out.append(b.pos + p.x * f + p.y * s)
	return out


# --- the player ---


## Inside one of the fleet's channel polygons (Rule 9: the freighter is a ship in a channel).
func in_channel(p: Vector2) -> bool:
	if fleet == null:
		return false
	for poly: PackedVector2Array in fleet.channels:
		if Geometry2D.is_point_in_polygon(p, poly):
			return true
	return false


## The player's vessel dict ({} when docked or when there is no player).
func player_vessel() -> Dictionary:
	if player_fn.is_valid():
		return player_fn.call()
	if player == null or player.physics == null:
		return {}
	if docking != null and (docking.is_docked() or docking.is_busy()):
		return {}
	var p: BoatPhysics = player.physics
	var power: bool = player.motor != null and player.motor.state == Motor.State.RUNNING
	var wf: float = Wind.main.speed_from_at(p.pos).y if Wind.main != null else 0.0
	return {
		"pos": p.pos,
		"vel": p.shown_world_velocity(),
		"heading": p.heading,
		"kind": Colregs.Kind.POWER if power else Colregs.Kind.SAIL,
		"tack": 0 if power else (1 if p.twa >= 0.0 else -1),
		"in_channel": false,
		"length": p.cfg.loa_m,
		"wind_from": wf,
		"twa": p.twa,
		"id": PLAYER_ID,
		"moving": p.sog > 0.2 or power,
	}


func _player_pos() -> Vector2:
	var v: Dictionary = player_vessel()
	if not v.is_empty():
		return v["pos"]
	if player != null and player.physics != null:
		return player.physics.pos
	return Vector2.ZERO


## Passage mode's alarm (#80): the warning's text, or "".
func alarm_text() -> String:
	return warning.text if warning.active else ""


# --- Learn encounters (K5, C12) ---


## A boat on a collision course with the player (CPA 0 at the player's course and speed),
## relative = { "distance_m" (default 1.5 nm), "angle_deg" (turns the other's heading from the
## kind's default), "speed_kn" }. Kinds: KINDS. #17's &"crossing_clear" (the leg
## planner): relative = {distance_m, angle_deg (where it starts, off the bow, + to starboard),
## speed_kn, miss_m, type}: like crossing_power_starboard, but it crosses miss_m ahead (the CPA
## about miss_m, not 0); see ClearCrossing.
func spawn_encounter(kind: StringName, relative: Dictionary) -> AiBoat:
	var own: Dictionary = player_vessel()
	if own.is_empty() or fleet_full():
		return null
	if kind == &"crossing_clear":
		return _spawn_clear(own, relative)
	var h: float = float(own["heading"])
	var twa: float = float(own.get("twa", 0.0))
	var wf: float = float(own.get("wind_from", 0.0))
	var ang: float = deg_to_rad(float(relative.get("angle_deg", 0.0)))
	var d := AiBoatData.new()
	_spawned += 1
	d.id = StringName("encounter_%d" % _spawned)
	d.type = AiBoat.Type.MOTORBOAT
	d.length_m = 10.0
	d.mass_kg = 4000.0
	d.reverse_out = false
	var kn: float = 8.0
	var oh: float = h
	match kind:
		&"head_on_power":
			oh = h + PI + ang
		&"crossing_power_starboard":
			oh = h - PI * 0.5 + ang
		&"overtaking":
			oh = h + ang
			kn = maxf(1.0, (own["vel"] as Vector2).length() / KN * 0.4)
		&"sail_port_starboard":
			d.type = AiBoat.Type.SLOOP
			d.mass_kg = 5000.0
			oh = wf - deg_to_rad(70.0) + ang  # starboard tack, a close reach
		&"sail_windward_leeward":
			d.type = AiBoat.Type.SLOOP
			d.mass_kg = 5000.0
			oh = h + (1.0 if twa >= 0.0 else -1.0) * deg_to_rad(20.0) + ang
		&"ship_in_channel":
			d.type = AiBoat.Type.FREIGHTER
			d.length_m = 34.0
			d.beam_m = 8.0
			d.draft_m = 2.5
			d.mass_kg = 0.0
			d.hull_color = Color(0.62, 0.16, 0.13)
			oh = h - PI * 0.5 + ang
		_:
			push_error("unknown encounter kind %s" % kind)
			return null
	oh = wrapf(oh, 0.0, TAU)
	if d.type == AiBoat.Type.SLOOP:
		var tws_kn: float = Wind.main.speed_from_at(own["pos"]).x / KN if Wind.main else 10.0
		kn = Polars.speed_kn(tws_kn, absf(rad_to_deg(angle_difference(oh, wf))))
	kn = minf(float(relative.get("speed_kn", kn)), speed_cap_mps / KN)
	d.speed_kn = kn
	var dist: float = float(relative.get("distance_m", cfg.encounter_spawn_m))
	var vo := Vector2(sin(oh), -cos(oh)) * kn * KN
	var vp: Vector2 = own["vel"]
	var closing: float = maxf((vp - vo).length(), 0.5)
	var t: float = dist / closing
	var meet: Vector2 = (own["pos"] as Vector2) + vp * t
	var start: Vector2 = meet - vo * t
	var b := AiBoat.new()
	add_child(b)
	b.setup(d, cfg, Game.rng_seed(Game.RNG_TRAFFIC) + 977 * _spawned)
	b.force_channel = kind == &"ship_in_channel"
	b.start_run(start, oh, kn, kn * KN * t * 2.0 + 500.0)
	_add(b)
	return b


## Issue #17: the run a crossing_clear encounter would make now ({} when none fits).
func plan_clear(relative: Dictionary) -> Dictionary:
	var own: Dictionary = player_vessel()
	if own.is_empty():
		return {}
	var wind := Vector2(10.0, 0.0)
	if Wind.main != null:
		var sf: Vector2 = Wind.main.speed_from_at(own["pos"])
		wind = Vector2(sf.x / KN, sf.y)
	return ClearCrossing.plan(own, relative, wind)


## Issue #17: a straight run in clear water (ClearCrossing.run_clear). Issue #18: and outside the
## ice zone by zone_pad_m, by `field` (the leg planner's) or else this world's own.
func run_clear(
	start: Vector2, heading: float, length_m: float, draft_m: float, field: IceField = null
) -> bool:
	return ClearCrossing.run_clear(
		start, heading, length_m, draft_m, field if field != null else ice
	)


## The region's cap on AI boats at once (TrafficFleet.max_boats) is reached (#11).
func fleet_full() -> bool:
	return fleet != null and fleet.max_boats > 0 and _boats.size() >= fleet.max_boats


func _spawn_clear(_own: Dictionary, relative: Dictionary) -> AiBoat:
	var plan: Dictionary = plan_clear(relative)
	if plan.is_empty():
		return null
	var d := AiBoatData.new()
	_spawned += 1
	d.id = StringName("encounter_%d" % _spawned)
	d.type = int(plan["type"])
	d.length_m = 10.0
	d.mass_kg = 5000.0 if d.type == AiBoat.Type.SLOOP else 4000.0
	d.reverse_out = false
	var kn: float = minf(float(plan["kn"]), speed_cap_mps / KN)
	d.speed_kn = kn
	var b := AiBoat.new()
	add_child(b)
	b.setup(d, cfg, Game.rng_seed(Game.RNG_TRAFFIC) + 977 * _spawned)
	b.start_run(plan["start"], float(plan["heading"]), kn, float(plan["length_m"]))
	_add(b)
	return b


func _despawn_encounters(p_pos: Vector2) -> void:
	for b: AiBoat in _boats.duplicate():
		if not b.encounter:
			continue
		var away: bool = b.pos.distance_to(p_pos) > cfg.encounter_despawn_m
		if b.state == AiBoat.State.STOPPED or (away and (b.pos - p_pos).dot(b.vel) > 0.0):
			remove_boat(b)


func remove_boat(b: AiBoat) -> void:
	_boats.erase(b)
	ContactWorld.moving.erase(b)
	b.queue_free()


func _add(b: AiBoat) -> void:
	_boats.append(b)
	if not ContactWorld.moving.has(b):
		ContactWorld.moving.append(b)


# --- home berths ---


## Hides the static boat (a slip boat instance and its contact box, or the cargo quay's
## freighter) lying where this AI boat's home is.
func _claim_home(d: AiBoatData) -> void:
	for isl: Island in _islands:
		if isl.data == null or isl.data.id != d.home_island:
			continue
		var root: Node = isl.find_child("Floating", true, false)
		if root == null:
			return
		for n: Node in root.get_children():
			var mmi := n as MultiMeshInstance3D
			if mmi != null:
				_hide_instance(mmi, d.home_pos)
			var mesh := n as MeshInstance3D
			if mesh != null and n.name == &"Freighter" and d.home_slip < 0:
				mesh.visible = false
			var cs := n as ContactShape
			if cs != null and cs.center.distance_to(d.home_pos) < HOME_MATCH_M:
				root.remove_child(cs)
				cs.queue_free()


static func _hide_instance(mmi: MultiMeshInstance3D, p: Vector2) -> void:
	var mm: MultiMesh = mmi.multimesh
	for i: int in mm.instance_count:
		var lx: Transform3D = mm.get_instance_transform(i)
		var xf: Transform3D = mmi.global_transform * lx
		if Vector2(xf.origin.x, xf.origin.z).distance_to(p) < HOME_MATCH_M:
			mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), lx.origin))


static func _find(list: Array[Dictionary], id: StringName) -> Dictionary:
	for o: Dictionary in list:
		if StringName(str(o.get("id", ""))) == id:
			return o
	return {}


# --- save (#57: "ai_boats") ---


func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for b: AiBoat in _boats:
		if not b.encounter:
			out[String(b.id)] = b.to_dict()
	var enc: Array = []
	for e: Dictionary in _encounters.values():
		var c: Dictionary = e.duplicate()
		c["a"] = str(e["a"])
		c["b"] = str(e["b"])
		enc.append(c)
	return {
		"boats": out,
		"rng": str(_rng.state),
		"rules_t": _rules_t,
		"encounters": enc,  # the roles each pair locked in; a reload must not re-pick them
		"ended": _ended.duplicate(),
	}


func from_dict(d: Dictionary) -> void:
	if bool(d.get("stale_layout", false)):  # #114: saved in an older layout of the region
		for b: AiBoat in _boats:  # the fleet stands as for a new game at this game time
			if not b.encounter:
				b.next_depart = _first_departure(b.data)
		_rules_t = 0.0
		return
	var bd: Dictionary = d.get("boats", {})
	for b: AiBoat in _boats:
		if bd.has(String(b.id)):
			b.from_dict(bd[String(b.id)])
	if d.has("rng"):
		_rng.state = int(str(d["rng"]))
	_rules_t = float(d.get("rules_t", 0.0))
	_encounters.clear()
	for e: Dictionary in d.get("encounters", []):
		var c: Dictionary = e.duplicate()
		c["a"] = StringName(str(e["a"]))
		c["b"] = StringName(str(e["b"]))
		c["role_a"] = int(e["role_a"])
		c["role_b"] = int(e["role_b"])
		c["min_m"] = float(e["min_m"])
		c["by_hand"] = bool(e["by_hand"])
		c["t"] = float(e["t"])
		_encounters[_key(c["a"], c["b"])] = c
	_ended.clear()
	var ended: Dictionary = d.get("ended", {})
	for key: Variant in ended:
		_ended[str(key)] = float(ended[key])
	warning.active = false
	auto.active = false
