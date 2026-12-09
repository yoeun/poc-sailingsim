class_name FogSignalChecker
extends SkillChecker
## Sound signals in restricted visibility (ticket 62, COLREGs Rule 35; spec 34.1 C12's fog
## part). Timing starts when the World's FogOverlay reaches full density (at the exercise start
## when the lesson starts in fog) and stops while the fog is out. The first signal is due within
## FIRST_DUE_S, then one every INTERVAL_S from the last correct one: the `sound` event's kind
## must be ColregsSignals.fog_signal_for(motor, physics) at that moment.
##   - 105-135 s after the last (or within the first 30 s): on time.
##   - 135-150 s: accepted, hint "a little late". Under 105 s: ignored, hint "too soon".
##   - A wrong fog pattern fails; no correct signal by LATE_FAIL_S after it was due fails.
##   - STW over SPEED_LIMIT_KN for SPEED_FAIL_S in a row fails.
## Steps: "Keep under 4 kn" (ticked while within the limit) and the signal countdown ("Fog
## signal 1 of 3: due in 1:20"); passes after params "signals" (default 3) correct signals.
## Not used by the Cruise logbook (no fog in Cruise).

const INTERVAL_S := 120.0
const ON_TIME_S := 15.0  # on time between 105 and 135 s after the last
const LATE_FAIL_S := 30.0  # not given by 150 s → fail
const SPEED_LIMIT_KN := 4.0
const SPEED_FAIL_S := 30.0  # over 4 kn for 30 s continuously → fail
const FIRST_DUE_S := 30.0
const DEFAULT_SIGNALS: int = 3
const KN: float = 0.514444
const WRONG_KEYS: Dictionary = {
	&"one_prolonged_two_short": "LEARN_FOG_FAIL_WRONG_SAIL",
	&"prolonged": "LEARN_FOG_FAIL_WRONG_POWER",
	&"two_prolonged": "LEARN_FOG_FAIL_WRONG_STOPPED",
}

var signals_given: int = 0
var signals_on_time: int = 0
var needed: int = DEFAULT_SIGNALS
var timing: bool = false  # in full fog, the signals are being timed
var start_t: float = 0.0  # elapsed when the timing started
var last_t: float = -1.0  # elapsed of the last correct signal; -1 = none yet
var fast_s: float = 0.0  # seconds over the speed limit in a row
var speed_step: int = -1
var signal_step: int = -1

var _shown_s: int = -1


func _setup() -> void:
	needed = maxi(1, int(params.get("signals", DEFAULT_SIGNALS)))
	any_order = true
	speed_step = add_step("LEARN_FOG_STEP_SPEED")
	signal_step = add_step("LEARN_FOG_STEP_DUE", [1, needed, "0:30"])


## Seconds until the next signal is due (negative once overdue; INF while not timing).
func due_in() -> float:
	if not timing:
		return INF
	return _due_t() - elapsed


func _due_t() -> float:
	return start_t + FIRST_DUE_S if last_t < 0.0 else last_t + INTERVAL_S


func _tick(dt: float) -> void:
	if not _in_fog():
		timing = false
		fast_s = 0.0
		return
	if not timing:
		timing = true
		start_t = elapsed - dt
		last_t = -1.0
	var p: BoatPhysics = _physics()
	var stw_kn: float = absf(p.stw) / KN if p != null else 0.0
	fast_s = fast_s + dt if stw_kn > SPEED_LIMIT_KN else 0.0
	_set_speed_ok(fast_s <= 0.0)
	if fast_s >= SPEED_FAIL_S - 1e-6:
		fail_now("LEARN_FOG_FAIL_FAST")
		return
	if elapsed > _due_t() + LATE_FAIL_S + 1e-6:
		fail_now("LEARN_FOG_FAIL_LATE")
		return
	_show_countdown()


func _on_event(name: StringName, data: Dictionary) -> void:
	if name != &"sound" or not timing:
		return
	var kind := StringName(str(data.get("kind", "")))
	if not ColregsSignals.is_fog_signal(kind):
		return  # Rule 34's signals are another checker's
	var want: StringName = ColregsSignals.fog_signal_for(_motor(), _physics())
	if kind != want:
		fail_now(WRONG_KEYS[want])
		return
	if last_t < 0.0:
		if elapsed - start_t <= FIRST_DUE_S + 1e-6:
			signals_on_time += 1
		else:
			hint.emit("LEARN_FOG_HINT_LATE")
	else:
		var since: float = elapsed - last_t
		if since < INTERVAL_S - ON_TIME_S - 1e-6:
			hint.emit("LEARN_FOG_HINT_SOON")
			return
		if since <= INTERVAL_S + ON_TIME_S + 1e-6:
			signals_on_time += 1
		else:
			hint.emit("LEARN_FOG_HINT_LATE")
	signals_given += 1
	last_t = elapsed
	if signals_given >= needed:
		steps[speed_step]["done"] = true
		complete_step(signal_step)
		return
	_show_countdown()


## "Keep under 4 kn" stays ticked while the boat is within the limit.
func _set_speed_ok(ok: bool) -> void:
	if bool(steps[speed_step]["done"]) == ok:
		return
	steps[speed_step]["done"] = ok
	step_changed.emit(speed_step)


## The countdown row ("Fog signal 2 of 3: due in 1:20", then "due now"), refreshed each second.
func _show_countdown() -> void:
	var left: int = maxi(0, ceili(due_in() - 1e-6))
	if left == _shown_s:
		return
	_shown_s = left
	var n: int = mini(signals_given + 1, needed)
	if left <= 0:
		steps[signal_step]["key"] = "LEARN_FOG_STEP_NOW"
		steps[signal_step]["args"] = [n, needed]
	else:
		steps[signal_step]["key"] = "LEARN_FOG_STEP_DUE"
		steps[signal_step]["args"] = [n, needed, "%d:%02d" % [floori(left / 60.0), left % 60]]
	step_changed.emit(signal_step)


func _in_fog() -> bool:
	if params.has("in_fog"):  # tests and lessons without a World fog
		return bool(params["in_fog"])
	var fog: FogOverlay = world.get(&"fog") as FogOverlay if world != null else null
	return fog != null and fog.is_full()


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
