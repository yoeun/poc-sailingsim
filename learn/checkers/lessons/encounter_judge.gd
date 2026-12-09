class_name EncounterJudge
extends RefCounted
## One rules-of-the-road encounter in a lesson (ticket 64: K5, C12): spawns the other boat with
## Traffic.spawn_encounter on a collision course, then judges the player in the role Traffic
## locks for the encounter (Colregs.role):
##   - give way (or both give way, head-on): an alteration of 20 degrees of course or more, or a
##     speed cut to half or less, started (3 degrees or 10% of speed) while the time to the CPA
##     is still over 2 minutes, and a final CPA of 100 m or more. Nothing started by 2 minutes
##     fails at once.
##   - stand on: heading within 10 degrees and speed within 20% of what they were when the roles
##     began, until the boats are under 200 m apart; five short blasts first lets the player act.
## Any CPA under 50 m fails ("Too close: 42 m"). The spawn distance is set so the time to the CPA
## starts at spawn_tcpa_s (the ticket's 1.5 nm left no time for six encounters in a lesson).

signal resolved(ok: bool)

const ALTER_DEG: float = 20.0
const SPEED_CUT: float = 0.5
const ACT_BY_TCPA_S: float = 120.0
const PASS_CPA_M: float = 100.0
const TOO_CLOSE_M: float = 50.0
const START_DEG: float = 3.0  # an alteration has begun (heading) ...
const START_SPEED: float = 0.9  # ... or speed (fraction of the speed before)
const STAND_DEG: float = 10.0
const STAND_SPEED: float = 0.2
const STAND_UNTIL_M: float = 200.0
const SPEED_TAU_S: float = 5.0
const SPAWN_TCPA_S: float = 135.0

var traffic: Traffic
var kind: StringName
var other: AiBoat
var role: Colregs.Role = Colregs.Role.NONE  # locked once the roles begin
var force_give_way: bool = false  # restricted visibility (Rule 19): every boat acts
var base_heading: float = 0.0
var base_speed: float = 0.0
var acted: bool = false
var acted_early: bool = false
var started: bool = false
var started_early: bool = false
var five_short: bool = false
var min_m: float = INF
var tcpa_s: float = INF
var done: bool = false
var fail_key: String = ""
var fail_args: Array = []

var _speed_mean: float = -1.0


func _init(t: Traffic, k: StringName) -> void:
	traffic = t
	kind = k


## Spawns the other boat (relative: Traffic.spawn_encounter's dict); false when it could not.
func spawn(relative: Dictionary = {}) -> bool:
	var own: Dictionary = traffic.player_vessel()
	if own.is_empty():
		return false
	var b: AiBoat = traffic.spawn_encounter(kind, relative)
	if b == null:
		return false
	var closing: float = maxf(((own["vel"] as Vector2) - _vel_of(b)).length(), 0.5)
	var want: Dictionary = relative.duplicate()
	want["distance_m"] = maxf(
		closing * float(relative.get("tcpa_s", SPAWN_TCPA_S)), float(relative.get("min_m", 0.0))
	)
	traffic.remove_boat(b)
	other = traffic.spawn_encounter(kind, want)
	return other != null


static func _vel_of(b: AiBoat) -> Vector2:
	return Vector2(sin(b.heading), -cos(b.heading)) * b.data.speed_kn * Traffic.KN


func is_give_way() -> bool:
	return force_give_way or role == Colregs.Role.GIVE_WAY or role == Colregs.Role.BOTH_GIVE_WAY


func is_stand_on() -> bool:
	return not force_give_way and role == Colregs.Role.STAND_ON


func distance(p: BoatPhysics) -> float:
	return p.pos.distance_to(other.pos) if other != null and is_instance_valid(other) else INF


## Every sim step while the encounter runs; returns false once it failed.
func tick(dt: float, p: BoatPhysics) -> bool:
	if done or other == null or not is_instance_valid(other):
		return fail_key == ""
	var spd: float = absf(p.stw)
	if _speed_mean < 0.0:
		_speed_mean = spd
	_speed_mean += (spd - _speed_mean) * clampf(dt / SPEED_TAU_S, 0.0, 1.0)
	var own: Dictionary = traffic.player_vessel()
	if own.is_empty():
		return true
	var ov: Dictionary = other.vessel()
	var c: Vector2 = Colregs.cpa(own["pos"], own["vel"], ov["pos"], ov["vel"])
	tcpa_s = c.y
	var d: float = distance(p)
	min_m = minf(min_m, d)
	if role == Colregs.Role.NONE:
		role = traffic.locked_role(own, ov)
		if role == Colregs.Role.NONE and not force_give_way:
			return true
		base_heading = p.heading
		base_speed = _speed_mean
	if is_give_way():
		var off: float = absf(rad_to_deg(angle_difference(base_heading, p.heading)))
		var turned: bool = off >= ALTER_DEG
		var slowed: bool = _speed_mean <= base_speed * SPEED_CUT
		if not started and (off >= START_DEG or _speed_mean <= base_speed * START_SPEED):
			started = true  # the alteration began: it counts from here when it goes far enough
			started_early = tcpa_s > ACT_BY_TCPA_S or tcpa_s < 0.0
		if (turned or slowed) and not acted:
			acted = true
			acted_early = started_early
		if not started and tcpa_s >= 0.0 and tcpa_s <= ACT_BY_TCPA_S:
			return _fail("LESSON_ROAD_FAIL_GIVE_WAY")
	elif is_stand_on() and not five_short and d >= STAND_UNTIL_M:
		var off: float = absf(rad_to_deg(angle_difference(base_heading, p.heading)))
		var ratio: float = _speed_mean / maxf(base_speed, 0.1)
		if off > STAND_DEG or absf(ratio - 1.0) > STAND_SPEED:
			return _fail("LESSON_ROAD_FAIL_STAND_ON")
	return true


func on_sound(k: StringName) -> void:
	if k == &"five_short":
		five_short = true


## Traffic.encounter_resolved for this boat: judges the pass; returns whether it passed.
func on_resolved(other_id: StringName, r: Colregs.Role, cpa_m: float) -> bool:
	if done or other == null or not is_instance_valid(other) or other_id != other.id:
		return false
	if role == Colregs.Role.NONE:
		role = r
	min_m = minf(min_m, cpa_m)
	if min_m < TOO_CLOSE_M:
		_fail("LESSON_ROAD_FAIL_TOO_CLOSE", [roundi(min_m)])
		return false
	if is_give_way() and (not acted_early or min_m < PASS_CPA_M):
		_fail("LESSON_ROAD_FAIL_GIVE_WAY")
		return false
	done = true
	resolved.emit(true)
	return true


func _fail(key: String, args: Array = []) -> bool:
	if fail_key == "":
		fail_key = key
		fail_args = args
	done = true
	resolved.emit(false)
	return false
