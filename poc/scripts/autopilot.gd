## Auto mode: a crew that sails the boat for you. You pick the course with the
## helm (left stick nudges it round); auto mode steers, trims both sheets to a
## good angle of attack, beats to windward in tacks, jibes downwind instead of
## running dead, reefs and furls as the wind builds, raises the anchor and uses
## the engine to get out of irons. Use it to test wind, water and gameplay
## without sailing by hand.
extends RefCounted

const CLOSE_HAULED := 0.77  # 44 deg off the true wind
const DEAD_RUN := 2.88  # beyond 165 deg, sail broad instead
const BROAD_REACH := 2.62  # 150 deg
const LEG_TIME := 90.0  # seconds on each tack or jibe when the course is dead up or down wind
const MAIN_AOA := 0.26  # target angle of attack, rad (about 15 deg)
const JIB_AOA := 0.24
const COURSE_RATE := 0.6  # rad/s at full stick
const RUDDER_MAX := 0.61
# boat.gd enums and steps, as numbers so they read the same through an untyped reference
const ANCHOR_UP := 0
const ANCHOR_RAISING := 3
const NEUTRAL_STEP := 2

var boat  # boat.gd
var active := false
var course := 0.0  # compass rad the player wants to make good
var mode := "off"  # what the crew is doing, for the HUD

var _side := 0.0  # +1 wind on starboard, -1 on port, for beats and runs
var _leg := 0.0
var _heel_avg := 0.0
var _reef_timer := 0.0
var _irons_timer := 0.0
var _motoring_out := false


func _init(b) -> void:
	boat = b


func toggle() -> void:
	active = not active
	if active:
		course = boat.heading
		_side = signf(boat.twa) if boat.twa != 0.0 else 1.0
		_leg = 0.0
		_motoring_out = false
		boat.event_message.emit("Auto mode ON. Steer to set the course.")
	else:
		mode = "off"
		boat.event_message.emit("Auto mode OFF. You have the helm.")


func drive(delta: float) -> void:
	course = wrapf(course + Input.get_axis("steer_left", "steer_right") * COURSE_RATE * delta, 0.0, TAU)

	# Get the anchor up before anything else.
	if boat.anchor_state != ANCHOR_UP:
		if boat.anchor_state != ANCHOR_RAISING and boat.vel.length() <= 0.8:
			boat._toggle_anchor()
		mode = "raising anchor"
		_trim(delta, true)
		_steer(boat.heading, delta)
		return

	var wind_from := deg_to_rad(boat.wind.from_deg)
	var twa_course := wrapf(wind_from - course, -PI, PI)
	var target := course
	_leg += delta
	if absf(twa_course) < CLOSE_HAULED:
		if _leg > LEG_TIME:
			_side = -_side
			_leg = 0.0
			boat.event_message.emit("Auto: ready about!")
		target = wind_from - _side * CLOSE_HAULED
		mode = "beating, %s tack" % _tack_name(_side)
	elif absf(twa_course) > DEAD_RUN:
		if _leg > LEG_TIME:
			_side = -_side
			_leg = 0.0
			boat.event_message.emit("Auto: stand by to jibe!")
		target = wind_from - _side * BROAD_REACH
		mode = "downwind, broad reach on %s" % _tack_name(_side)
	else:
		_side = signf(twa_course)
		_leg = 0.0
		mode = "on course, %s tack" % _tack_name(_side)

	_get_out_of_irons(delta)
	_steer(target, delta)
	_trim(delta, false)
	_reef(delta)


static func _tack_name(side: float) -> String:
	return "starboard" if side > 0.0 else "port"


## PD helm: rudder toward the target heading, damped by the turn rate.
func _steer(target: float, delta: float) -> void:
	var err := wrapf(target - boat.heading, -PI, PI)
	var cmd := clampf(1.3 * err - 1.6 * boat.yaw_rate, -RUDDER_MAX, RUDDER_MAX)
	if boat.stw < -0.2:
		cmd = -cmd  # going astern the rudder works backwards
	boat.rudder = move_toward(boat.rudder, cmd, 1.0 * delta)


## Sheet each sail so it meets the apparent wind at a good angle of attack.
func _trim(delta: float, ease_all: bool) -> void:
	var free := absf(boat.main_free)
	var want_main := 1.0 if ease_all else clampf((clampf(free - MAIN_AOA, 0.07, 1.48) - 0.07) / 1.41, 0.0, 1.0)
	var want_jib := 1.0 if ease_all else clampf((clampf(free - JIB_AOA, 0.14, 1.31) - 0.14) / 1.17, 0.0, 1.0)
	boat.main_sheet = move_toward(boat.main_sheet, want_main, 0.4 * delta)
	boat.jib_sheet = move_toward(boat.jib_sheet, want_jib, 0.45 * delta)


## Reef by true wind with hysteresis, and early if she keeps heeling hard.
func _reef(delta: float) -> void:
	_heel_avg = lerpf(_heel_avg, absf(boat.heel), clampf(delta / 3.0, 0.0, 1.0))
	var tws: float = boat.tws
	var want: int = boat.reef_level
	if tws > 23.0 or (_heel_avg > 0.45 and boat.reef_level == 1):
		want = 2
	elif tws > 17.0 or _heel_avg > 0.45:
		want = maxi(want, 1)
	if want == 2 and tws < 19.0 and _heel_avg < 0.3:
		want = 1
	if want >= 1 and tws < 14.0 and _heel_avg < 0.25:
		want = 0
	if want != boat.reef_level:
		_reef_timer += delta
		if _reef_timer > 5.0:
			_reef_timer = 0.0
			boat.reef_level = want
			boat.event_message.emit("Auto: %s" % ("full main" if want == 0 else "reef %d" % want))
	else:
		_reef_timer = 0.0
	if tws > 28.0 and boat.jib_target > 0.5:
		boat.jib_target = 0.0
		boat.event_message.emit("Auto: furling the jib, it's blowing hard")
	elif tws < 24.0 and boat.jib_target < 0.5:
		boat.jib_target = 1.0
		boat.event_message.emit("Auto: unfurling the jib")


## Stuck head to wind? Motor ahead slowly until she bears away and sails again.
func _get_out_of_irons(delta: float) -> void:
	var stuck: bool = absf(boat.twa) < 0.6 and boat.stw < 0.4
	_irons_timer = _irons_timer + delta if stuck else 0.0
	if _irons_timer > 5.0 and not _motoring_out:
		_motoring_out = true
		boat.engine_on = true
		boat.throttle_step = NEUTRAL_STEP + 2
		boat.event_message.emit("Auto: in irons, motoring out")
	if _motoring_out and boat.stw > 1.5 and absf(boat.twa) > 0.9:
		_motoring_out = false
		boat.engine_on = false
		boat.throttle_step = NEUTRAL_STEP
		boat.event_message.emit("Auto: sailing again, engine off")
	if _motoring_out:
		mode = "motoring out of irons"
