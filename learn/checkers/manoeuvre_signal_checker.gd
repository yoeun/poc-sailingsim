class_name ManoeuvreSignalChecker
extends SkillChecker
## Manoeuvring signals (ticket 62, COLREGs Rule 34(a); used by the lessons that ask for them,
## ticket 64). While the player is power-driven (engine RUNNING and in gear), not in fog, and
## another vessel is within IN_SIGHT_M: an alteration of course (a heading change of TURN_DEG
## or more within TURN_WITHIN_S) to starboard needs `short`, to port `two_short`; engaging
## astern while making way ahead needs `three_short`; each within WINDOW_S before or after the
## manoeuvre starts (the turn starts when the heading was last steady). A missing signal fails;
## a turning signal with no manoeuvre gets a hint. `five_short` (doubt, Rule 34(d)) is always
## allowed. Passes after params "count" (default 1) signalled manoeuvres.

const IN_SIGHT_M := 1852.0  # another vessel within 1 nm, and no fog
const TURN_DEG := 20.0  # a course change of 20° or more within 30 s counts as an alteration
const WINDOW_S := 10.0  # the signal within 10 s before or after the alteration starts
const TURN_WITHIN_S := 30.0
const STEADY_DEG_S := 1.0  # turning slower than this: the heading is steady
const MAKING_WAY_KN := 0.5
const KN: float = 0.514444
const DEFAULT_COUNT: int = 1
const FAIL_KEYS: Dictionary = {
	&"short": "LEARN_MANOEUVRE_FAIL_SHORT",
	&"two_short": "LEARN_MANOEUVRE_FAIL_TWO_SHORT",
	&"three_short": "LEARN_MANOEUVRE_FAIL_THREE_SHORT",
}

var checked: int = 0  # manoeuvres signalled correctly
var needed: int = DEFAULT_COUNT
var step: int = -1
var manoeuvres: Array[Dictionary] = []  # waiting for their signal: { "t", "kind" }
var signals: Array[Dictionary] = []  # turning signals heard: { "t", "kind" }

var _last_h: float = NAN
var _steady_t: float = 0.0
var _steady_h: float = 0.0
var _altering: bool = false
var _astern: bool = false


func _setup() -> void:
	needed = maxi(1, int(params.get("count", DEFAULT_COUNT)))
	step = add_step("LEARN_MANOEUVRE_STEP", [0, needed])


func _tick(dt: float) -> void:
	var p: BoatPhysics = _physics()
	if p == null:
		return
	_track_turn(p.heading, dt)
	_track_astern(p)
	_match()
	_expire()


func _on_event(name: StringName, data: Dictionary) -> void:
	if name != &"sound":
		return
	var kind := StringName(str(data.get("kind", "")))
	if FAIL_KEYS.has(kind):  # five_short and the fog signals are not about turning
		signals.append({"t": elapsed, "kind": kind})
		_match()


## An alteration: the heading TURN_DEG or more away from where it was last steady, within
## TURN_WITHIN_S of that.
func _track_turn(h: float, dt: float) -> void:
	if is_nan(_last_h):
		_last_h = h
		_steady_t = elapsed
		_steady_h = h
		return
	var rate: float = absf(angle_difference(_last_h, h)) / maxf(dt, 1e-6)
	_last_h = h
	var steady: bool = rate < deg_to_rad(STEADY_DEG_S)
	if _altering:
		if steady:
			_altering = false
			_steady_t = elapsed
			_steady_h = h
		return
	if steady or elapsed - _steady_t > TURN_WITHIN_S:
		_steady_t = elapsed
		_steady_h = h
		return
	var turn: float = rad_to_deg(angle_difference(_steady_h, h))
	if absf(turn) >= TURN_DEG:
		_altering = true
		_manoeuvre(_steady_t, ColregsSignals.manoeuvre_signal_for(turn, false))


## Engaging astern while making way ahead.
func _track_astern(p: BoatPhysics) -> void:
	var m: Motor = _motor()
	var astern: bool = m != null and m.state == Motor.State.RUNNING and m.lever() < 0.0
	if astern and not _astern and p.u > MAKING_WAY_KN * KN:
		_manoeuvre(elapsed, ColregsSignals.manoeuvre_signal_for(0.0, true))
	_astern = astern


func _manoeuvre(t: float, kind: StringName) -> void:
	if applies():
		manoeuvres.append({"t": t, "kind": kind})


## Rule 34(a) applies now: power-driven, in sight (no fog) of another vessel within 1 nm.
func applies() -> bool:
	if not ColregsSignals.power_driven(_motor()):
		return false
	if params.has("in_sight"):  # tests and lessons without traffic
		return bool(params["in_sight"])
	var fog: FogOverlay = world.get(&"fog") as FogOverlay if world != null else null
	if fog != null and fog.weight >= 0.5:
		return false
	var traffic: Traffic = world.get(&"traffic") as Traffic if world != null else null
	var p: BoatPhysics = _physics()
	if traffic == null or p == null:
		return false
	for b: AiBoat in traffic.boats():
		if b.state != AiBoat.State.DOCKED and b.pos.distance_to(p.pos) <= IN_SIGHT_M:
			return true
	return false


## Pairs each manoeuvre with a signal of its kind within WINDOW_S of its start.
func _match() -> void:
	var i: int = 0
	while i < manoeuvres.size():
		var mv: Dictionary = manoeuvres[i]
		var hit: int = -1
		for j: int in signals.size():
			var s: Dictionary = signals[j]
			if s["kind"] == mv["kind"] and absf(float(s["t"]) - float(mv["t"])) <= WINDOW_S + 1e-6:
				hit = j
				break
		if hit < 0:
			i += 1
			continue
		signals.remove_at(hit)
		manoeuvres.remove_at(i)
		checked += 1
		steps[step]["args"] = [mini(checked, needed), needed]
		step_changed.emit(step)
		if checked >= needed:
			complete_step(step)
			return


## A manoeuvre WINDOW_S past its start with no signal fails; a turning signal that no
## manoeuvre can still claim gets a hint.
func _expire() -> void:
	for mv: Dictionary in manoeuvres:
		if elapsed > float(mv["t"]) + WINDOW_S + 1e-6:
			fail_now(FAIL_KEYS[mv["kind"]])
			return
	var i: int = 0
	while i < signals.size():
		if elapsed > float(signals[i]["t"]) + WINDOW_S + TURN_WITHIN_S:
			signals.remove_at(i)
			hint.emit("LEARN_MANOEUVRE_HINT_EXTRA")
		else:
			i += 1


func _boat() -> PlayerBoat:
	if world == null or not world.has_method(&"boat"):
		return null
	return world.call(&"boat") as PlayerBoat


func _physics() -> BoatPhysics:
	var b: PlayerBoat = _boat()
	return b.physics if b != null else null


func _motor() -> Motor:
	var b: PlayerBoat = _boat()
	return b.motor if b != null else null
