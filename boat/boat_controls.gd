class_name BoatControls
extends Node
## Player and programmatic control of the boat: helm, sheets, jib furl, the main state machine
## (hoist, reef, drop), backing and poling the jib, and the sailing events and messages (tack,
## jibe, crash jibe, irons, luffing, over-sheeting, heel). Moves the control targets at fixed
## rates from BoatConfig; BoatPhysics reads them. Ticked by PlayerBoat before physics.step.

signal player_used(task: StringName)  # &"helm", &"main", &"jib", &"reef", &"furl"
signal main_state_changed(state: MainState, reef: int)

enum MainState { DOWN, HOISTING, UP, REEFING, LOWERING }

const FURL_TAP_S: float = 0.3  # the router's tap limit (InputRouter.TAP_MAX_S)

var physics: BoatPhysics:
	set = _set_physics
var main_state: MainState = MainState.UP
var reef: int = 0
var reef_queue: int = 0  # -1, 0 or +1: one queued press
var main_hoist: float = 1.0
var input_enabled: bool = true  # false while an automated sequence or the chart owns the boat
var auto_helm: bool = false  # auto-sail steers: the stick only nudges its course (ticket 08)
## Ticket 58: lying secured to a dock or to a mooring pennant (head to wind on purpose): no
## "In irons" warning.
var lying_to: bool = false
var helm_lock: HelmLock = HelmLock.new()  # ticket 34: D-pad right / L holds the rudder

# helm
var _steer_in: float = 0.0
var _steer_kb: bool = false
# sheets: rates in sheet units per second (+ = easing)
var _main_rate: float = 0.0
var _jib_rate: float = 0.0
# reef change
var _reef_to: int = 0
var _reef_t: float = 0.0
var _sheet_eased: bool = false  # main sheet eased for a reef change
var _pre_reef_sheet: float = 0.0
var _sheet_return_rate: float = 0.0  # > 0 while returning to _pre_reef_sheet
# furl
var _furl_pressed: bool = false
var _furl_press_t: float = 0.0
var _furl_press_value: float = 1.0
var _furl_target: float = 1.0
# jib side
var _hold_backed: bool = false
var _hold_backed_t: float = 0.0
var _backed: bool = false
var _l1_full_t: float = 0.0
# who last drove each channel (player input only overrides what the player drives)
var _player_helm: bool = false
var _player_main: bool = false
var _player_jib: bool = false
var _player_furl: bool = false
var _player_was_active: bool = false
var _furl_key_prev: bool = false
# wind events
var _have_prev: bool = false
var _prev_twa: float = 0.0
var _prev_awa: float = 0.0
var _crash_armed: bool = false
var _cross_speed: float = 0.0
var _irons_t: float = 0.0
var _irons_shown: bool = false
var _main_luff_t: float = 0.0
var _jib_luff_t: float = 0.0
var _main_over_t: float = 0.0
var _jib_over_t: float = 0.0
var _lower_mps: float = 0.0  # > 0: cmd_lower_main's halyard speed for this lowering


func _ready() -> void:
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)


func _set_physics(p: BoatPhysics) -> void:
	if physics != null and physics.boom_crossed.is_connected(_on_boom_crossed):
		physics.boom_crossed.disconnect(_on_boom_crossed)
	physics = p
	if physics == null:
		return
	if not helm_lock.changed.is_connected(_on_helm_lock):
		helm_lock.changed.connect(_on_helm_lock)
	physics.boom_crossed.connect(_on_boom_crossed)
	_furl_target = physics.jib_furl
	_push_main()


# --- programmatic API (auto-sail, tests); the same rules and timings as the buttons ---


func cmd_steer(stick: float, keyboard: bool) -> void:
	_player_helm = false
	_steer(stick, keyboard)


func cmd_main_sheet(rate_sign: float, pressure: float) -> void:
	_player_main = false
	_main_sheet(rate_sign, pressure)


func cmd_jib_sheet(rate_sign: float, pressure: float) -> void:
	_player_jib = false
	_jib_sheet(rate_sign, pressure)


func cmd_furl_tap() -> void:
	_player_furl = false
	_furl_tap()


## Y pressed (true) or released (false); a release within 0.3 s of the press is a tap.
func cmd_furl_hold(active: bool) -> void:
	_player_furl = false
	_furl_hold(active)


func cmd_reef_in() -> void:
	if main_state == MainState.REEFING:
		_queue(1)
	elif main_state == MainState.UP and reef < 2:
		_start_reef(reef + 1)


func cmd_reef_out() -> void:
	if main_state == MainState.REEFING:
		_queue(-1)
	elif main_state == MainState.UP and reef > 0:
		_start_reef(reef - 1)


func cmd_hoist_or_drop() -> void:
	if main_state == MainState.DOWN:
		reef = 0
		physics.reef = 0
		_set_state(MainState.HOISTING)
	elif main_state == MainState.UP:
		if reef >= 2:
			_set_state(MainState.LOWERING)
		else:
			_msg("HINT_REEF_TWICE", &"info")


## Ticket 23 (automatic docking): roll the jib away completely.
func cmd_furl_all() -> void:
	_player_furl = false
	_furl_pressed = false
	_furl_target = 0.0


## Ticket 23: lower the main from any reef (a reef change in progress is dropped) at speed_mps
## of halyard (0 = the configured hoist speed).
func cmd_lower_main(speed_mps: float = 0.0) -> void:
	if main_state == MainState.DOWN or main_state == MainState.LOWERING:
		return
	if main_state == MainState.REEFING:
		reef_queue = 0
		_sheet_eased = false
		_sheet_return_rate = 0.0
	_lower_mps = speed_mps
	_set_state(MainState.LOWERING)


## Ticket 34: D-pad right / L. Locks the rudder where it is, or unlocks it.
func cmd_helm_lock() -> void:
	helm_lock.toggle(physics.rudder)


func cmd_jib_hold_backed(active: bool) -> void:
	_hold_backed = active


func cmd_pole_out() -> void:
	if absf(physics.awa) > deg_to_rad(physics.cfg.pole_awa_deg) and physics.jib_sheet >= 0.999:
		physics.jib_poled = true
		physics.jib_side_mode = 1 if physics.awa > 0.0 else -1
		_backed = false


# --- tick ---


func tick(dt: float) -> void:
	if physics == null or dt <= 0.0:
		return
	_read_player(dt)
	_tick_helm(dt)
	if physics.dismasted:  # ticket 61: no mast, no sails; the sail controls do nothing
		_dismasted()
		_tick_events(dt)
		return
	_tick_sheets(dt)
	_tick_furl(dt)
	_tick_main(dt)
	_tick_jib_side(dt)
	_tick_events(dt)


func _tick_helm(dt: float) -> void:
	var lim: float = deg_to_rad(physics.cfg.rudder_max_deg)
	if helm_lock.locked:
		if not input_enabled or auto_helm:
			helm_lock.release()  # an automated sequence or auto-sail takes the helm
		elif not helm_lock.feel(_steer_in, dt):
			physics.rudder_target = helm_lock.angle
			return
	if _steer_kb:
		var want: float = signf(_steer_in) * lim if absf(_steer_in) > 0.0 else 0.0
		var step: float = deg_to_rad(physics.cfg.helm_kb_rate_deg_s) * dt
		physics.rudder_target = move_toward(physics.rudder_target, want, step)
	else:
		physics.rudder_target = clampf(_steer_in, -1.0, 1.0) * lim


func _tick_sheets(dt: float) -> void:
	var cfg: BoatConfig = physics.cfg
	if _sheet_return_rate > 0.0:
		physics.main_sheet = move_toward(
			physics.main_sheet, _pre_reef_sheet, _sheet_return_rate * dt
		)
		if is_equal_approx(physics.main_sheet, _pre_reef_sheet):
			_sheet_return_rate = 0.0
			_sheet_eased = false
	physics.main_sheet = clampf(physics.main_sheet + _main_rate * cfg.main_sheet_rate * dt, 0, 1)
	physics.jib_sheet = clampf(physics.jib_sheet + _jib_rate * cfg.jib_sheet_rate * dt, 0, 1)


func _tick_furl(dt: float) -> void:
	var before: float = physics.jib_furl
	var step: float = physics.cfg.furl_rate * dt
	if _furl_pressed:
		_furl_press_t += dt
		physics.jib_furl = maxf(0.0, physics.jib_furl - step)
		_furl_target = physics.jib_furl
	else:
		physics.jib_furl = move_toward(physics.jib_furl, _furl_target, step)
	if before > 0.0 and physics.jib_furl <= 0.0:
		_msg("MSG_JIB_FURLED", &"info")
	elif before < 1.0 and physics.jib_furl >= 1.0:
		_msg("MSG_JIB_OUT", &"info")


func _tick_main(dt: float) -> void:
	var cfg: BoatConfig = physics.cfg
	var hoist_rate: float = cfg.hoist_speed_mps / cfg.main_luff_m
	match main_state:
		MainState.HOISTING:
			main_hoist = minf(1.0, main_hoist + hoist_rate * dt)
			if main_hoist >= 1.0:
				_set_state(MainState.UP)
				_msg("MSG_MAIN_UP", &"info")
		MainState.LOWERING:
			var rate: float = _lower_mps / cfg.main_luff_m if _lower_mps > 0.0 else hoist_rate
			main_hoist = maxf(0.0, main_hoist - rate * dt)
			if main_hoist <= 0.0:
				_lower_mps = 0.0
				_set_state(MainState.DOWN)
				_msg("MSG_MAIN_DOWN", &"info")
		MainState.REEFING:
			_reef_t += dt
			if _reef_t >= cfg.reef_change_s - 1e-6:
				_finish_reef()
	_push_main()


func _start_reef(to: int) -> void:
	var cfg: BoatConfig = physics.cfg
	_reef_to = to
	_reef_t = 0.0
	if not _sheet_eased:
		_pre_reef_sheet = physics.main_sheet
		_sheet_eased = true
	_sheet_return_rate = 0.0
	physics.main_sheet = minf(1.0, maxf(physics.main_sheet, _pre_reef_sheet + cfg.reef_sheet_ease))
	_set_state(MainState.REEFING)


func _finish_reef() -> void:
	var from: int = reef
	reef = _reef_to
	physics.reef = reef
	_reef_t = 0.0
	if reef > from:
		_msg("MSG_REEF1" if reef == 1 else "MSG_REEF2", &"info")
	else:
		_msg("MSG_REEF_OUT", &"info")
	_set_state(MainState.UP)
	var q: int = reef_queue
	reef_queue = 0
	var to: int = reef + q
	if q != 0 and to >= 0 and to <= 2:
		_start_reef(to)
		return
	_sheet_return_rate = (
		absf(physics.main_sheet - _pre_reef_sheet) / maxf(physics.cfg.reef_sheet_return_s, 1e-3)
	)
	if _sheet_return_rate <= 0.0:
		_sheet_eased = false


func _queue(dir: int) -> void:
	if reef_queue == 0:
		reef_queue = dir


func _set_state(s: MainState) -> void:
	main_state = s
	_push_main()
	main_state_changed.emit(main_state, reef)


func _push_main() -> void:
	if physics == null:
		return
	physics.main_hoist = main_hoist
	physics.main_lift_enabled = main_state != MainState.REEFING


## Ticket 61: the rig is gone: main down (no reef change), jib rolled away, nothing moves.
func _dismasted() -> void:
	_main_rate = 0.0
	_jib_rate = 0.0
	_furl_pressed = false
	_furl_target = 0.0
	physics.jib_furl = 0.0
	reef_queue = 0
	_sheet_eased = false
	_sheet_return_rate = 0.0
	main_hoist = 0.0
	if main_state != MainState.DOWN:
		_set_state(MainState.DOWN)
	_push_main()
	physics.main_lift_enabled = false


## Fraction (0..1) of the running reef change; 0 when none.
func reef_progress() -> float:
	if main_state != MainState.REEFING:
		return 0.0
	return clampf(_reef_t / maxf(physics.cfg.reef_change_s, 1e-3), 0.0, 1.0)


## The reef the running change goes to (the current reef when none).
func reef_target() -> int:
	return _reef_to if main_state == MainState.REEFING else reef


## True while the jib is held aback (for the HUD's Jib box).
## Ticket 25 (SaveRules): the main hoisting, lowering or changing reef, or the jib furling.
func is_handling_sails() -> bool:
	if main_state in [MainState.HOISTING, MainState.LOWERING, MainState.REEFING]:
		return true
	return _furl_pressed or not is_equal_approx(physics.jib_furl, _furl_target)


func is_backed() -> bool:
	return _backed


# --- internal control paths ---


func _steer(stick: float, keyboard: bool) -> void:
	_steer_in = clampf(stick, -1.0, 1.0)
	_steer_kb = keyboard


func _main_sheet(rate_sign: float, pressure: float) -> void:
	_main_rate = signf(rate_sign) * clampf(pressure, 0.0, 1.0)
	if _main_rate != 0.0:
		_sheet_return_rate = 0.0  # the player took the sheet back from the reef return
		if main_state != MainState.REEFING:
			_sheet_eased = false


func _jib_sheet(rate_sign: float, pressure: float) -> void:
	_jib_rate = signf(rate_sign) * clampf(pressure, 0.0, 1.0)


func _furl_hold(active: bool) -> void:
	if active:
		if not _furl_pressed:
			_furl_pressed = true
			_furl_press_t = 0.0
			_furl_press_value = physics.jib_furl
		return
	if not _furl_pressed:
		return
	if _furl_press_t < FURL_TAP_S:
		_furl_tap()
		return
	_furl_pressed = false
	_furl_target = physics.jib_furl


func _furl_tap() -> void:
	var start: float = _furl_press_value if _furl_pressed else physics.jib_furl
	_furl_pressed = false
	_furl_target = 0.0 if start >= physics.cfg.furl_full_out else 1.0


# --- player input ---


func _read_player(dt: float) -> void:
	var active: bool = input_enabled and InputRouter.boat_input_active()
	if not active:
		if _player_was_active:
			# Hold the last values: the rudder target stays, sheets and furl stop.
			if _player_helm:
				_steer_kb = false
				var held: float = physics.rudder_target / deg_to_rad(physics.cfg.rudder_max_deg)
				_steer_in = 0.0 if helm_lock.locked else held  # a held lock is no grab
			if _player_main:
				_main_rate = 0.0
			if _player_jib:
				_jib_rate = 0.0
				_hold_backed = false
			if _player_furl and _furl_pressed:
				_furl_hold(false)
		_player_was_active = false
		_furl_key_prev = false
		_l1_full_t = 0.0
		return
	_player_was_active = true

	var st: float = InputRouter.steer()
	if auto_helm:
		_player_helm = false
	else:
		if st != 0.0:
			_player_helm = true
			player_used.emit(&"helm")
		if _player_helm:
			_steer(st, InputRouter.steer_is_keyboard())

	var m: float = InputRouter.main_ease() - InputRouter.main_trim()
	if m != 0.0:
		_player_main = true
		player_used.emit(&"main")
	if _player_main:
		_main_sheet(m, absf(m))

	var trim_held: bool = InputRouter.held_time(&"jib_trim") > 0.0
	var ease_held: bool = InputRouter.held_time(&"jib_ease") > 0.0
	var j: float = InputRouter.jib_ease() - InputRouter.jib_trim()
	if j != 0.0 or trim_held or ease_held:
		_player_jib = true
		player_used.emit(&"jib")
	if _player_jib:
		_jib_sheet(j, absf(j))
		_hold_backed = trim_held
		if ease_held and physics.jib_sheet >= 0.999:
			_l1_full_t += dt
			if _l1_full_t >= physics.cfg.pole_hold_s and not physics.jib_poled:
				cmd_pole_out()
		else:
			_l1_full_t = 0.0

	var furl_key: bool = InputRouter.held_time(&"jib_furl") > 0.0
	if furl_key and not _furl_key_prev:
		_player_furl = true
		player_used.emit(&"furl")
		_furl_hold(true)
	elif not furl_key and _player_furl and _furl_pressed:
		_furl_hold(false)  # released without a routed command (context change)
	_furl_key_prev = furl_key


func _on_command(name: StringName) -> void:
	if not input_enabled or physics == null:
		return
	match name:
		&"reef_in":
			player_used.emit(&"reef")
			cmd_reef_in()
		&"reef_out":
			player_used.emit(&"reef")
			cmd_reef_out()
		&"main_hoist_drop":
			player_used.emit(&"reef")
			cmd_hoist_or_drop()
		&"furl_tap":
			_player_furl = true
			player_used.emit(&"furl")
			_furl_tap()
		&"furl_hold_start":
			_player_furl = true
			_furl_hold(true)
		&"furl_hold_end":
			_furl_hold(false)
		&"helm_lock":
			cmd_helm_lock()


# --- jib side: backing and wing-on-wing ---


func _tick_jib_side(dt: float) -> void:
	var cfg: BoatConfig = physics.cfg
	_hold_backed_t = _hold_backed_t + dt if _hold_backed else 0.0
	if physics.jib_poled:
		if absf(physics.awa) < deg_to_rad(cfg.unpole_awa_deg) or _hold_backed_t >= cfg.pole_hold_s:
			physics.jib_poled = false
			physics.jib_side_mode = 0
	elif _backed and not _hold_backed and physics.jib_sheet > cfg.backed_release_sheet:
		_backed = false
		physics.jib_side_mode = 0


func _on_boom_crossed(angular_speed: float) -> void:
	_crash_armed = true
	_cross_speed = angular_speed


# --- sailing events and messages ---


func _tick_events(dt: float) -> void:
	var p: BoatPhysics = physics
	var cfg: BoatConfig = p.cfg
	var half_pi: float = PI * 0.5
	# No "Tacking" / "Jibing" toast for a boat under bare poles (the events still fire).
	var sails: bool = main_hoist > 0.0 or p.jib_furl > 0.0
	if _have_prev:
		if signf(p.twa) != signf(_prev_twa) and absf(p.twa) < half_pi and absf(_prev_twa) < half_pi:
			Events.tacked.emit()
			if sails:
				_msg("MSG_TACKING", &"info")
		if signf(p.awa) != signf(_prev_awa):
			if absf(p.awa) < half_pi and absf(_prev_awa) < half_pi:
				# Apparent wind crossed the bow: L2 held keeps the jib on its old side.
				if _hold_backed and not p.jib_poled:
					p.jib_side_mode = 1 if _prev_awa < 0.0 else -1
					_backed = true
			elif absf(p.awa) > half_pi and absf(_prev_awa) > half_pi:
				Events.jibed.emit()
				if sails:
					_msg("MSG_JIBING", &"info")
	_have_prev = true
	_prev_twa = p.twa
	_prev_awa = p.awa

	if _crash_armed:
		var lim: float = deg_to_rad(
			cfg.main_sheet_min_deg + p.main_sheet * cfg.main_sheet_range_deg
		)
		if absf(p.boom) >= lim - 1e-4:
			_crash_armed = false
			# The physics boom eases onto its limit (a damped spring aimed at it), so the swing
			# speed is taken as the larger of the speed across the centreline and at the stop.
			if maxf(_cross_speed, p.last_boom_hit_speed) > cfg.crash_jibe_rate:
				Events.crash_jibe.emit()
				Events.camera_shake.emit(0.3, 0.15)
				_msg("MSG_CRASH_JIBE", &"alarm")

	var irons: bool = (
		absf(p.twa) < deg_to_rad(cfg.irons_twa_deg)
		and p.stw < cfg.irons_stw_mps
		and p.tws > 0.0
		and not lying_to
	)
	_irons_t = _irons_t + dt if irons else 0.0
	if not irons:
		_irons_shown = false
	elif _irons_t >= cfg.irons_s - 1e-6 and not _irons_shown:
		_irons_shown = true
		_msg("MSG_IRONS", &"warning")

	var main_set: bool = main_state == MainState.UP and main_hoist > 0.0
	var jib_set: bool = p.jib_furl > 0.0
	_main_luff_t = _timer(
		_main_luff_t, main_set and p.main_luffing, dt, cfg.luff_msg_s, "MSG_MAIN_LUFF"
	)
	_jib_luff_t = _timer(_jib_luff_t, jib_set and p.jib_luffing, dt, cfg.luff_msg_s, "MSG_JIB_LUFF")
	var over: float = deg_to_rad(cfg.oversheet_aoa_deg)
	_main_over_t = _timer(
		_main_over_t, main_set and p.main_aoa > over, dt, cfg.oversheet_s, "MSG_MAIN_OVERSHEET"
	)
	_jib_over_t = _timer(
		_jib_over_t, jib_set and p.jib_aoa > over, dt, cfg.oversheet_s, "MSG_JIB_OVERSHEET"
	)


## Accumulates while `on`; shows the message once when it reaches `limit`. Returns the timer.
func _timer(t: float, on: bool, dt: float, limit: float, key: String) -> float:
	if not on:
		return 0.0
	var nt: float = t + dt
	if t < limit and nt >= limit:
		_msg(key, &"info")
	return nt


func _on_helm_lock(locked: bool, angle_rad: float) -> void:
	if not locked:
		_msg("MSG_HELM_UNLOCKED", &"info")
		return
	var deg: int = roundi(absf(rad_to_deg(angle_rad)))
	if deg == 0:
		_msg("MSG_HELM_LOCKED_MID", &"info")
	else:
		var key: String = "MSG_HELM_LOCKED_STBD" if angle_rad > 0.0 else "MSG_HELM_LOCKED_PORT"
		Events.message.emit(tr(key) % deg, &"info")


func _msg(key: String, kind: StringName) -> void:
	Events.message.emit(tr(key), kind)


# --- save ---


func to_dict() -> Dictionary:
	return {
		"main_state": int(main_state),
		"reef": reef,
		"reef_to": _reef_to,
		"reef_t": _reef_t,
		"reef_queue": reef_queue,
		"main_hoist": main_hoist,
		"sheet_eased": _sheet_eased,
		"pre_reef_sheet": _pre_reef_sheet,
		"sheet_return_rate": _sheet_return_rate,
		"main_sheet": physics.main_sheet,
		"jib_sheet": physics.jib_sheet,
		"jib_furl": physics.jib_furl,
		"furl_target": _furl_target,
		"jib_poled": physics.jib_poled,
		"jib_side_mode": physics.jib_side_mode,
		"backed": _backed,
		"helm_locked": helm_lock.locked,
		"helm_lock_deg": rad_to_deg(helm_lock.angle),
	}


func from_dict(d: Dictionary) -> void:
	main_state = int(d.get("main_state", main_state)) as MainState
	reef = int(d.get("reef", reef))
	_reef_to = int(d.get("reef_to", reef))
	_reef_t = float(d.get("reef_t", 0.0))
	reef_queue = int(d.get("reef_queue", 0))
	main_hoist = float(d.get("main_hoist", main_hoist))
	_sheet_eased = bool(d.get("sheet_eased", false))
	_pre_reef_sheet = float(d.get("pre_reef_sheet", 0.0))
	_sheet_return_rate = float(d.get("sheet_return_rate", 0.0))
	physics.main_sheet = float(d.get("main_sheet", physics.main_sheet))
	physics.jib_sheet = float(d.get("jib_sheet", physics.jib_sheet))
	physics.jib_furl = float(d.get("jib_furl", physics.jib_furl))
	_furl_target = float(d.get("furl_target", physics.jib_furl))
	_furl_pressed = false
	physics.jib_poled = bool(d.get("jib_poled", physics.jib_poled))
	physics.jib_side_mode = int(d.get("jib_side_mode", physics.jib_side_mode))
	_backed = bool(d.get("backed", false))
	helm_lock.locked = bool(d.get("helm_locked", false))
	helm_lock.angle = deg_to_rad(float(d.get("helm_lock_deg", 0.0)))
	physics.reef = reef
	_main_rate = 0.0
	_jib_rate = 0.0
	_have_prev = false
	_push_main()
