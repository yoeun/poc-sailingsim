class_name Autopilot
extends Node
## Auto-sail: an invisible crew that steers, trims, tacks and jibes toward a destination, hoists
## and reefs the main, furls the jib, uses the engine out of irons or through a calm, raises the
## anchor and anchors. It drives the boat only through the BoatControls, Motor and Anchor command
## APIs. The player takes a single task by using its control (BoatControls.player_used) and gets
## it back with toggle() twice. Child of PlayerBoat, ticked before BoatControls.tick.

signal status_changed(text: String)
signal request_docking(dock_id: StringName)  # ticket 23 implements the docking sequence
signal arrived(kind: StringName, id: StringName)

enum Phase { SAIL, HOIST, NO_WIND, IRONS, RAISE, ANCHORING, ANCHORED, STOPPED }
enum Mode { REACH, BEAT, RUN }
enum Turn { NONE, TACK, JIBE }
enum AnchorStep { PREP, TRANSIT, APPROACH, PAYOUT, CHECK, RAISE }

const CONFIG_PATH := "res://data/auto_config.tres"
const KN: float = 0.514444
const SAMPLE_S: float = 0.5  # averages sample period
const PROBE_S: float = 0.5  # hazard probe period
const WIND_TAU_S: float = 3.0  # wind direction and leeway smoothing
const FURL_IN_TOL: float = 0.02
const FURL_OUT_TOL: float = 0.12  # larger than one minimum hold (0.3 s x furl rate)
const PHASE_STATUS: Dictionary = {
	Phase.HOIST: "AUTO_HOISTING",
	Phase.NO_WIND: "AUTO_NO_WIND",
	Phase.IRONS: "AUTO_IRONS",
	Phase.RAISE: "AUTO_RAISING",
	Phase.ANCHORING: "AUTO_ANCHORING",
	Phase.ANCHORED: "AUTO_ANCHORED",
	Phase.STOPPED: "AUTO_STOPPED",
}

var cfg: AutoConfig
var polar: PolarTable = Polars.table()  # ticket 86: its boat type's (AutoTuning.apply)
var physics: BoatPhysics
var controls: BoatControls
var motor: Motor
var anchor: Anchor

var enabled: bool = false  # L3 / P
var paused_by_sequence: bool = false  # ticket 23: automatic docking owns the boat; no tick
var assist_helm: bool = true
var assist_trim: bool = true
var assist_reef: bool = true  # reefing, furling, hoisting
var auto_anchor: bool = true  # Cruise default ON; switch in the pause menu
var hand_tasks: Dictionary = {}  # &"main", &"jib", &"reef", &"furl", &"anchor" -> true
var course: float = 0.0  # desired course over ground, radians
var destination_kind: StringName = &""  # &"", &"point", &"mark", &"dock", &"anchorage"
var destination: Vector2 = Vector2.ZERO
var destination_id: StringName = &""
var route: Array[Vector2] = []  # marks to round in order (ticket 12 triangle)
var route_loop: bool = false
var route_index: int = 0
var via := AutoChannel.new()  # ticket 37: waypoints through a marked channel on the way
var status_text: String = ""
var phase: Phase = Phase.SAIL
var mode: Mode = Mode.REACH

var _side: int = 1  # beat tack / run gybe: +1 wind from starboard
var _leg_t: float = 0.0  # s on this tack or gybe
var _turn: Turn = Turn.NONE
var _bear_away_err: float = 0.0  # rad the helm still has to bear away (same side)
var _target_side: int = 1  # side (as a TWA sign) of the last steering target
var _helm_i: float = 0.0  # integral of the heading error (rad s), trims out weather helm
var _dt: float = 0.0  # this tick's dt
var _wind_from: float = 0.0  # smoothed true wind direction (from), rad
var _wind_vec: Vector2 = Vector2.ZERO
var _leeway: float = 0.0  # smoothed
var _have_wind: bool = false
var _sample_t: float = 0.0
var _tws_buf: PackedFloat32Array = PackedFloat32Array()  # kn, every SAMPLE_S
var _heel_buf: PackedFloat32Array = PackedFloat32Array()  # |deg|, every SAMPLE_S
# reefing
var _since_reef: float = 1e9
var _below_t: float = 0.0
var _jib_storm: bool = false  # fully furled above jib_furl_kn until below jib_unfurl_kn
var _gust: AutoGust = AutoGust.new()  # gust ease and reef (ticket 71)
var _clear := AutoClear.new()  # ticket 85: motor clear of harbours before the hoisting turn
# furl driver
var _furl_held: bool = false
var _furl_held_t: float = 0.0
var _unfurling: bool = false
# engine driver
var _engine_goal: int = -1  # lever index to set once running; -1 none
var _engine_stop: bool = false
var _engine_ours: bool = false  # auto-sail started the engine and stops it when done
var _engine_off_when_sailing: bool = false
# phases
var _irons_t: float = 0.0
var _irons_side: int = -1
var _irons_prev_step: int = -1
var _retry_t: float = 0.0
var _hoist_sent: bool = false
# avoidance
var _probe_t: float = 0.0
var _via_motor: bool = false  # ticket 37: motoring up a channel (_channel_steer)
var _avoiding: bool = false
var _avoid_heading: float = 0.0
var _override := PackedFloat64Array([0.0, 1.0, -1.0])  # ticket 36: course, speed factor, until
# anchoring
var _a_step: AnchorStep = AnchorStep.PREP
var _spot: Vector2 = Vector2.ZERO
var _tried: Array[Vector2] = []
var _check_t: float = 0.0
var _raise_far: bool = true
var _automated: bool = false  # holds InputRouter's Automated sequence context


func _init() -> void:
	cfg = load(CONFIG_PATH) as AutoConfig
	if cfg == null:
		cfg = AutoConfig.new()


func setup(p: BoatPhysics, c: BoatControls, m: Motor, a: Anchor) -> void:
	physics = p
	controls = c
	motor = m
	anchor = a
	if not controls.player_used.is_connected(_on_player_used):
		controls.player_used.connect(_on_player_used)
	if not anchor.player_used.is_connected(_on_player_used):
		anchor.player_used.connect(_on_player_used)
	AutoHeaveTo.hook(self, c)  # ticket 34: locking the helm hands it over
	if not Events.cast_off.is_connected(_on_cast_off):
		Events.cast_off.connect(_on_cast_off)


func _exit_tree() -> void:
	_set_automated(false)


# --- public API ---


## L3 / P: all three assists on or off together; on also gives every hand task back.
func toggle() -> void:
	if Game.mode != &"cruise":
		_set_enabled(false)
		assist_helm = false
		assist_trim = false
		assist_reef = false
		return
	_set_enabled(not enabled)
	assist_helm = enabled
	assist_trim = enabled
	assist_reef = enabled
	_msg("AUTO_ON" if enabled else "AUTO_OFF", &"info")


func set_destination(p: Vector2, kind: StringName, id: StringName = &"") -> void:
	route.clear()
	route_index = 0
	_go_to(p, kind, id)


func clear_destination() -> void:
	route.clear()
	route_index = 0
	via.clear()
	destination_kind = &""
	destination_id = &""
	course = _current_cog()


func set_route(points: Array[Vector2], loop: bool) -> void:
	route = points.duplicate()
	route_loop = loop
	route_index = 0
	if route.is_empty():
		clear_destination()
	else:
		_go_to(route[0], &"mark", &"")


## Left stick while auto-sail steers: turns the held course (ignored with a destination).
func nudge(stick_x: float, dt: float) -> void:
	if destination_kind != &"":
		return
	course = wrapf(course + cfg.nudge_rate * clampf(stick_x, -1.0, 1.0) * dt, 0.0, TAU)


## B in the Automated sequence context: stop the sequence and give the player the boat.
func cancel_sequence() -> void:
	if phase != Phase.ANCHORING:
		return
	_set_enabled(false)
	assist_helm = false
	assist_trim = false
	assist_reef = false
	_msg("AUTO_OFF", &"info")


## Ticket 36 (AutoTraffic): steer course c (rad) until Clock.sim_time `until`; speed_factor is kept
## for the engine (auto-sail does not use it under sail).
func avoid_override(c: float, speed_factor: float, until: float) -> void:
	_override = PackedFloat64Array([c, speed_factor, until])


## Ticket 85: motoring clear of a harbour to hoist (dock zones and balls do not pick it up).
func leaving() -> bool:
	return enabled and (phase == Phase.HOIST or phase == Phase.NO_WIND)


func is_hand(task: StringName) -> bool:
	return hand_tasks.has(task)


# --- tick ---


func tick(dt: float) -> void:
	if physics == null or dt <= 0.0 or paused_by_sequence:
		return
	_dt = dt
	if enabled and Game.mode != &"cruise":
		_set_enabled(false)
	_sample(dt)
	_since_reef += dt
	controls.auto_helm = enabled and assist_helm
	if not enabled:
		_set_status("")
		return
	_read_stick(dt)
	match phase:
		Phase.SAIL:
			_tick_sail(dt)
		Phase.HOIST:
			_tick_hoist(dt)
		Phase.NO_WIND:
			_tick_no_wind(dt)
		Phase.IRONS:
			_tick_irons(dt)
		Phase.RAISE:
			_tick_raise(dt)
		Phase.ANCHORING:
			_tick_anchoring(dt)
		Phase.ANCHORED, Phase.STOPPED:
			_steer_rudder(0.0)
	_tick_engine()
	_set_status(_status_key())


func _set_enabled(on: bool) -> void:
	if on == enabled:
		return
	enabled = on
	_release_furl()
	_turn = Turn.NONE
	_avoiding = false
	_set_automated(false)
	if on:
		hand_tasks.clear()
		_since_reef = cfg.reef_min_interval_s
		_gust.reset()
		_irons_t = 0.0
		if destination_kind == &"":
			course = _current_cog()
		_side = 1 if physics.twa >= 0.0 else -1
		_leg_t = 0.0
		mode = Mode.REACH
		phase = Phase.SAIL
		if anchor.state != Anchor.State.UP and destination_kind == &"":
			phase = Phase.ANCHORED
		elif controls.main_state == BoatControls.MainState.DOWN:
			_begin_hoist()
	else:
		controls.auto_helm = false
		_engine_goal = -1
		_engine_stop = false
		_engine_off_when_sailing = false
		if phase == Phase.ANCHORING:
			phase = Phase.SAIL
		_set_status("")


func _go_to(p: Vector2, kind: StringName, id: StringName) -> void:
	destination = p
	destination_kind = kind
	destination_id = id
	via.plan(physics.pos if physics != null else p, p)
	course = AutoNav.bearing(physics.pos, via.point(p)) if physics != null else course
	_tried.clear()
	if phase == Phase.ANCHORED or phase == Phase.STOPPED:
		phase = Phase.SAIL


# --- sailing ---


func _tick_sail(dt: float) -> void:
	if anchor.state != Anchor.State.UP and not is_hand(&"anchor"):
		if destination_kind == &"":
			phase = Phase.ANCHORED
		else:
			_begin_raise()
		return
	if controls.main_state == BoatControls.MainState.DOWN and _reef_assist():
		_begin_hoist()
		return
	_update_destination()
	if phase != Phase.SAIL or _channel_steer(dt):
		return
	var target: float = _sail_heading(dt)
	target = _avoid(target, dt)
	target = _turn_guard(target)
	_steer(target)
	_trim(dt)
	_reef_rules(dt)
	_drive_furl(_furl_rule(), dt)
	if _engine_off_when_sailing:
		var main_set: bool = controls.main_state == BoatControls.MainState.UP
		var jib_set: bool = absf(physics.jib_furl - _furl_rule()) < FURL_OUT_TOL
		if main_set and jib_set and physics.stw > cfg.engine_off_stw_kn * KN:
			_engine_off_when_sailing = false
			if _engine_ours:
				_engine_off()
	_check_irons(dt)


## Ticket 37: in a channel (AutoChannel.in_channel) auto-sail steers straight down the
## centreline, no tacks or gybes; a leg too close to the wind to lay is motored (engine at
## channel_throttle, sails trimmed as they fall), and the engine stops once clear of it.
func _channel_steer(dt: float) -> bool:
	var inside: bool = via.in_channel(physics.pos)
	var up: bool = (
		inside and absf(angle_difference(_wind_from, course)) < deg_to_rad(cfg.upwind_limit_deg)
	)
	if up != _via_motor:
		_via_motor = up
		if up:
			_engine_on(cfg.channel_throttle)
		elif _engine_ours:
			_engine_off()
	if inside:
		_steer(course - _leeway)
		_trim(dt)
		_turn = Turn.NONE
	return inside


## Heading target from the sailing mode (beat, reach, run), laylines and the leg timer.
func _sail_heading(dt: float) -> float:
	var wf: float = _wind_from
	var off: float = angle_difference(wf, course)  # course - wind direction
	var aoff: float = absf(off)
	var lw: float = absf(_leeway)
	var hyst: float = deg_to_rad(cfg.mode_hysteresis_deg)
	var up_lim: float = deg_to_rad(cfg.upwind_limit_deg)
	var run_twa: float = deg_to_rad(cfg.run_twa_deg)
	match mode:
		Mode.BEAT:
			if aoff > up_lim + hyst:
				mode = Mode.REACH
		Mode.RUN:
			if aoff < run_twa:
				mode = Mode.REACH
		Mode.REACH:
			if aoff < up_lim:
				_enter_mode(Mode.BEAT)
			elif aoff > deg_to_rad(cfg.downwind_limit_deg):
				_enter_mode(Mode.RUN)
	var tol: float = deg_to_rad(cfg.layline_tol_deg)
	match mode:
		Mode.BEAT:
			var beat: float = deg_to_rad(polar.best_upwind_twa(tws_avg_kn()))
			var lay: float = beat + lw
			if -_side * off >= lay:
				return course - _leeway  # laid: straight at it
			if _turn == Turn.NONE:
				_leg_t += dt
				if _leg_t >= cfg.leg_time_s or _side * off >= lay - tol:
					_switch_side()
			return wf - _side * beat
		Mode.RUN:
			var dw: float = wf + PI
			var d: float = angle_difference(dw, course)
			var lay_r: float = PI - run_twa - lw
			if _side * d >= lay_r:
				return course - _leeway
			if _turn == Turn.NONE:
				_leg_t += dt
				if _leg_t >= cfg.leg_time_s or -_side * d >= lay_r - tol:
					_switch_side()
			return wf - _side * run_twa
	return course - _leeway


func _enter_mode(m: Mode) -> void:
	mode = m
	_side = 1 if physics.twa >= 0.0 else -1
	_leg_t = 0.0


func _switch_side() -> void:
	_side = -_side
	_leg_t = 0.0


## Tracks tacks and jibes toward the target; during a jibe holds the stern off the wind until
## the main is sheeted in.
func _turn_guard(target: float) -> float:
	var twa: float = physics.twa
	var tgt_twa: float = angle_difference(target, _wind_from)
	var s_cur: int = 1 if twa >= 0.0 else -1
	var s_tgt: int = 1 if tgt_twa >= 0.0 else -1
	_target_side = s_tgt
	if s_cur != s_tgt:
		if _turn == Turn.NONE:
			var tack: bool = absf(twa) + absf(tgt_twa) < PI
			if tack and physics.stw < _tack_min_stw():
				# Too slow to carry through the wind: build speed on a close reach first.
				_target_side = s_cur
				return _wind_from - s_cur * deg_to_rad(cfg.build_speed_twa_deg)
			_turn = Turn.TACK if tack else Turn.JIBE
	elif _turn == Turn.JIBE or absf(twa) >= deg_to_rad(cfg.tack_clear_deg):
		_turn = Turn.NONE
	var main_up: bool = controls.main_state != BoatControls.MainState.DOWN
	if (
		_turn == Turn.JIBE
		and s_cur != s_tgt
		and main_up
		and _trims(&"main")
		and physics.main_sheet > cfg.jibe_main_sheet + 0.05
	):
		return _wind_from - s_cur * deg_to_rad(170.0)
	return target


## Water speed needed to start a tack: a fraction of the polar speed on a close reach.
func _tack_min_stw() -> float:
	var v: float = polar.speed_kn(tws_avg_kn(), cfg.build_speed_twa_deg) * KN
	return cfg.tack_min_speed_frac * v


func _update_destination() -> void:
	if destination_kind == &"":
		return
	via.advance(physics.pos)
	course = AutoNav.bearing(physics.pos, via.point(destination))
	if via.active():
		return
	var dist: float = physics.pos.distance_to(destination)
	if destination_kind == &"anchorage" and auto_anchor and not is_hand(&"anchor"):
		if dist <= cfg.anchor_search_m:
			_begin_anchoring()
		return
	if dist > cfg.arrive_radius_m:
		return
	var kind: StringName = destination_kind
	var id: StringName = destination_id
	if kind == &"dock":
		request_docking.emit(id)
	arrived.emit(kind, id)
	if not route.is_empty():
		route_index += 1
		if route_index >= route.size():
			if route_loop:
				route_index = 0
			else:
				clear_destination()
				return
		var keep: Array[Vector2] = route
		_go_to(keep[route_index], &"mark", &"")
		return
	clear_destination()


# --- steering ---


func _steer(target: float) -> void:
	var tgt_twa: float = angle_difference(target, _wind_from)
	_bear_away_err = 0.0
	if signf(tgt_twa) == signf(physics.twa):
		_bear_away_err = maxf(absf(tgt_twa) - absf(physics.twa), 0.0)
	if not assist_helm:
		return
	var err: float = angle_difference(physics.heading, target)
	# Integral only near the target (no wind-up in tacks): a steady weather helm needs rudder
	# that a P-D helm would only give with a steady heading error.
	var i_lim: float = deg_to_rad(cfg.helm_i_max_deg) / maxf(cfg.ki, 1e-6)
	var near: bool = absf(err) < deg_to_rad(cfg.helm_i_band_deg)
	_helm_i = clampf(_helm_i + err * _dt, -i_lim, i_lim) if near else 0.0
	var r: float = cfg.kp * err + cfg.ki * _helm_i - cfg.kd * physics.yaw_rate
	# Astern the rudder works backwards, unless the prop wash over it is stronger.
	if physics.cfg.rudder_inflow_factor * physics.stw + physics.rudder_inflow_extra < 0.0:
		r = -r
	_steer_rudder(r)


func _steer_rudder(rudder: float) -> void:
	if not assist_helm:
		return
	var lim: float = deg_to_rad(physics.cfg.rudder_max_deg)
	controls.cmd_steer(clampf(rudder / lim, -1.0, 1.0), false)


func _read_stick(dt: float) -> void:
	if not assist_helm or not controls.input_enabled or not InputRouter.boat_input_active():
		return
	var st: float = InputRouter.steer()
	if st != 0.0:
		nudge(st, dt)


# --- trim ---


func _trims(sail: StringName) -> bool:
	return assist_trim and not is_hand(sail)


## Sheets both sails to their angle-of-attack targets; main_over >= 0 overrides the main.
func _trim(dt: float, main_over: float = -1.0) -> void:
	var a: float = absf(rad_to_deg(physics.awa))
	var bc: BoatConfig = physics.cfg
	var main_t: float = clampf(
		(a - cfg.main_aoa_deg - bc.main_sheet_min_deg) / bc.main_sheet_range_deg, 0.0, 1.0
	)
	var jib_t: float = clampf(
		(a - cfg.jib_aoa_deg - bc.jib_sheet_min_deg) / bc.jib_sheet_range_deg, 0.0, 1.0
	)
	if _turn == Turn.TACK:
		jib_t = 1.0
	var s_cur: int = 1 if physics.twa >= 0.0 else -1
	if _turn == Turn.JIBE and s_cur != _target_side:
		main_t = cfg.jibe_main_sheet
	# Ease the main in a gust that heels the boat too far, or when the helm can't bear away
	# (weather helm), as a crew would.
	var heel_x: float = absf(rad_to_deg(physics.heel)) - cfg.heel_ease_deg
	var bear_x: float = rad_to_deg(_bear_away_err) - cfg.bear_ease_deg
	main_t += maxf(heel_x, 0.0) * cfg.heel_ease_per_deg + maxf(bear_x, 0.0) * cfg.bear_ease_per_deg
	_gust.tick(dt, absf(rad_to_deg(physics.heel)), cfg)
	main_t += _gust.ease
	main_t = clampf(main_t, 0.0, 1.0)
	if main_over >= 0.0:
		main_t = main_over
	if _trims(&"main"):
		if controls.main_state == BoatControls.MainState.UP:
			_drive_sheet(true, main_t, dt)
		else:
			controls.cmd_main_sheet(0.0, 0.0)
	if _trims(&"jib"):
		_drive_sheet(false, jib_t, dt)


func _drive_sheet(main: bool, target: float, dt: float) -> void:
	var cur: float = physics.main_sheet if main else physics.jib_sheet
	var rate: float = physics.cfg.main_sheet_rate if main else physics.cfg.jib_sheet_rate
	var d: float = target - cur
	var pressure: float = clampf(absf(d) / maxf(rate * dt, 1e-6), 0.0, 1.0)
	if main:
		controls.cmd_main_sheet(signf(d), pressure)
	else:
		controls.cmd_jib_sheet(signf(d), pressure)


# --- reefing and furling ---


func _reef_assist() -> bool:
	return assist_reef and not is_hand(&"reef")


func _reef_rules(dt: float) -> void:
	if not _reef_assist() or controls.main_state != BoatControls.MainState.UP:
		_below_t = 0.0
		return
	var r: int = controls.reef
	var avg: float = tws_avg_kn()
	var want: int = r
	if avg >= cfg.reef2_kn:
		want = 2
	elif avg >= cfg.reef1_kn:
		want = maxi(r, 1)
	if r >= 1:
		var thr: float = cfg.reef1_kn if r == 1 else cfg.reef2_kn
		_below_t = _below_t + dt if avg < thr - cfg.shake_margin_kn else 0.0
		if _below_t >= cfg.shake_wait_s and want == r:
			want = r - 1
	if _heel_avg_deg() > cfg.heel_reef_deg and r < 2:
		want = maxi(want, r + 1)
	var gust: bool = _gust.want_reef(cfg) and r < 2 and _since_reef >= cfg.gust_reef_interval_s
	if gust:
		want = maxi(want, r + 1)
	var pre: int = _gust.squall_reef(physics, avg, cfg)  # a squall ahead: reef before it hits
	want = maxi(want, pre)
	var urgent: bool = gust or pre > r or AutoHeavy.reef2_due(avg, r, cfg)  # ticket 41
	if want == r or (_since_reef < cfg.reef_min_interval_s and not urgent):
		return
	_gust.reefed()
	# One change per interval; a jump of two reefs is one change (the second is queued).
	if want > r:
		controls.cmd_reef_in()
		if want - r >= 2:
			controls.cmd_reef_in()
	else:
		controls.cmd_reef_out()
	_since_reef = 0.0
	_below_t = 0.0


## The jib furl the rules want (1 = fully out).
func _furl_rule() -> float:
	var avg: float = tws_avg_kn()
	# Only a full averaging window may roll the jib away (one early gust is not a storm).
	var full: bool = _tws_buf.size() >= roundi(cfg.tws_avg_s / SAMPLE_S)
	if avg > cfg.jib_furl_kn and full:
		_jib_storm = true
	elif avg < cfg.jib_unfurl_kn:
		_jib_storm = false
	if _jib_storm:
		return 0.0
	return AutoHeavy.jib_target(avg, controls.reef, physics.jib_furl, cfg)  # ticket 41


## Rolls the jib to target with the furl buttons' API: hold to roll in, tap to roll out.
func _drive_furl(target: float, dt: float) -> void:
	if not _reef_assist() or is_hand(&"furl"):
		_release_furl()
		return
	var f: float = physics.jib_furl
	if _furl_held:
		_furl_held_t += dt
		# A release inside the tap time would be a tap; hold at least that long.
		if f <= target + 1e-4 and _furl_held_t >= BoatControls.FURL_TAP_S + dt:
			controls.cmd_furl_hold(false)
			_furl_held = false
		return
	if _unfurling:
		var stop_at: float = target - physics.cfg.furl_rate * BoatControls.FURL_TAP_S
		if target < physics.cfg.furl_full_out and f >= maxf(stop_at, target - FURL_IN_TOL):
			_unfurling = false
			_press_furl()
		elif f >= minf(target, physics.cfg.furl_full_out):
			_unfurling = false
		return
	if f > target + FURL_IN_TOL:
		_press_furl()
	elif f < target - FURL_OUT_TOL and f < physics.cfg.furl_full_out:
		controls.cmd_furl_tap()
		_unfurling = true


func _press_furl() -> void:
	controls.cmd_furl_hold(true)
	_furl_held = true
	_furl_held_t = 0.0


func _release_furl() -> void:
	if _furl_held and controls != null and not is_hand(&"furl"):
		controls.cmd_furl_hold(false)
	_furl_held = false
	_unfurling = false


# --- irons, hoisting, no wind ---


func _check_irons(dt: float) -> void:
	var irons: bool = (
		absf(physics.twa) < deg_to_rad(physics.cfg.irons_twa_deg)
		and physics.stw < physics.cfg.irons_stw_mps
	)
	_irons_t = _irons_t + dt if irons else 0.0
	if _irons_t < cfg.irons_wait_s:
		return
	_irons_t = 0.0
	var s_cur: int = 1 if physics.twa >= 0.0 else -1
	# Falling off: |twa| growing, d|twa|/dt = -sign(twa) * yaw_rate.
	_irons_side = s_cur if -s_cur * physics.yaw_rate > 0.01 else -1
	_irons_prev_step = motor.step_index
	if motor.state == Motor.State.RUNNING or motor.state == Motor.State.STARTING:
		motor.cmd_set_step(_step_for(cfg.irons_throttle))
		_engine_goal = _step_for(cfg.irons_throttle)
	else:
		_engine_on(cfg.irons_throttle)
	phase = Phase.IRONS
	_turn = Turn.NONE


func _tick_irons(dt: float) -> void:
	var exit_twa: float = deg_to_rad(cfg.irons_exit_twa_deg)
	if absf(physics.twa) > exit_twa:
		if _engine_ours:
			_engine_off()
		else:
			motor.cmd_set_step(_irons_prev_step)
		_side = 1 if physics.twa >= 0.0 else -1
		_leg_t = 0.0
		_turn = Turn.NONE
		_irons_t = 0.0
		phase = Phase.SAIL
		return
	_irons_t += dt
	if _irons_t >= cfg.irons_boost_s and motor.lever() < cfg.irons_boost_throttle - 1e-3:
		_set_lever(cfg.irons_boost_throttle)  # strong wind: 0.33 can't stop the sternway
	_steer(_wind_from - _irons_side * (exit_twa + deg_to_rad(10.0)))
	_trim(dt, 1.0)  # main eased right out so it doesn't push the bow back up


func _begin_hoist() -> void:
	_clear.begin(physics.heading)  # ticket 85
	if _tws_buf.is_empty():
		_sample(0.0)  # no sample yet (paused while docked since the start): the wind now
	if tws_avg_kn() < cfg.no_wind_kn:
		phase = Phase.NO_WIND
		_retry_t = 0.0
		_engine_on(cfg.hoist_throttle)
		return
	phase = Phase.HOIST
	_hoist_sent = false
	_engine_on(cfg.hoist_throttle)


func _tick_hoist(dt: float) -> void:
	var clearing: bool = _clear.tick(physics, _wind_from, cfg, dt)  # ticket 85
	var turning: bool = absf(angle_difference(physics.heading, _clear.heading)) > PI / 3.0
	_set_lever(cfg.hoist_throttle if clearing and not turning else cfg.irons_throttle)  # ticket 85
	if clearing:
		_steer(_clear.heading)
		_trim(dt)
		return
	_steer(_wind_from)
	if controls.main_state == BoatControls.MainState.DOWN and not _hoist_sent:
		controls.cmd_hoist_or_drop()
		_hoist_sent = true
	if controls.main_state == BoatControls.MainState.UP:
		phase = Phase.SAIL
		if destination_kind == &"":  # ticket 85: hold a course out into open water
			course = AutoClear.open_course(physics, _wind_from, course, cfg)
		_engine_off_when_sailing = true
		_turn = Turn.NONE
		mode = Mode.REACH
	_trim(dt)


func _tick_no_wind(dt: float) -> void:
	_update_destination()
	if phase != Phase.NO_WIND:
		return
	var clearing: bool = _clear.tick(physics, _wind_from, cfg, dt)  # ticket 85
	_steer(_clear.heading if clearing else _avoid(course - _leeway, dt))
	_retry_t += dt
	if _retry_t >= cfg.no_wind_retry_s:
		_retry_t = 0.0
		if tws_avg_kn() >= cfg.no_wind_kn:
			_begin_hoist()


func _on_cast_off() -> void:
	_engine_ours = _engine_ours or motor.state == Motor.State.RUNNING  # the crew's, for the cast off
	if enabled and _reef_assist() and controls.main_state == BoatControls.MainState.DOWN:
		_begin_hoist()


# --- anchor raise ---


func _begin_raise() -> void:
	phase = Phase.RAISE
	_raise_far = true
	_engine_on(cfg.raise_throttle)
	_raise_anchor()


func _raise_anchor() -> void:
	if anchor.state == Anchor.State.DROPPING or anchor.state == Anchor.State.SET:
		anchor.cmd_hold()


## Motors gently toward the anchor while the windlass pulls. True once the anchor is up.
func _drive_raise() -> bool:
	if anchor.state == Anchor.State.UP:
		return true
	_raise_anchor()
	var bow: Vector2 = anchor.bow()
	var far: bool = bow.distance_to(anchor.anchor_pos) > cfg.raise_near_m
	if far != _raise_far and motor.state == Motor.State.RUNNING and _engine_goal < 0:
		_raise_far = far
		motor.cmd_set_step(_step_for(cfg.raise_throttle if far else 0.0))
	if far:
		_steer(AutoNav.bearing(physics.pos, anchor.anchor_pos))
	else:
		_steer_rudder(0.0)
	return false


func _tick_raise(_dt: float) -> void:
	if is_hand(&"anchor"):
		phase = Phase.SAIL
		return
	if not _drive_raise():
		return
	if controls.main_state == BoatControls.MainState.DOWN and _reef_assist():
		_begin_hoist()
	else:
		phase = Phase.SAIL
		if _engine_ours:
			_engine_off()


# --- auto-anchor ---


func _begin_anchoring() -> void:
	var spot: Variant = AutoNav.pick_spot(destination, cfg, _tried)
	if spot == null:
		_msg("AUTO_ANCHOR_FAILED", &"warning")
		clear_destination()
		return
	_spot = spot
	phase = Phase.ANCHORING
	_a_step = AnchorStep.PREP
	_set_automated(true)
	if motor.state == Motor.State.OFF or motor.state == Motor.State.STOPPING:
		_engine_on(cfg.anchor_approach_throttle)
	else:
		motor.cmd_set_step(_step_for(cfg.anchor_approach_throttle))


func _approach_point() -> Vector2:
	var to: float = _wind_from + PI
	return _spot + cfg.anchor_approach_m * Vector2(sin(to), -cos(to))


func _tick_anchoring(dt: float) -> void:
	match _a_step:
		AnchorStep.PREP:
			# Head to wind with the main eased while the jib rolls in and the main comes down.
			_steer(_wind_from)
			_drive_furl(0.0, dt)
			_trim(dt, 1.0)
			var ms: BoatControls.MainState = controls.main_state
			if ms == BoatControls.MainState.UP:
				if controls.reef < 2:
					controls.cmd_reef_in()
				else:
					controls.cmd_hoist_or_drop()
			if ms == BoatControls.MainState.DOWN and physics.jib_furl <= 0.0:
				_release_furl()
				_a_step = AnchorStep.TRANSIT
				_set_lever(cfg.anchor_transit_throttle)
		AnchorStep.TRANSIT:
			var p: Vector2 = _approach_point()
			var dist: float = physics.pos.distance_to(p)
			_steer(AutoNav.bearing(physics.pos, p))
			_set_lever(cfg.anchor_transit_throttle if dist > 40.0 else cfg.anchor_approach_throttle)
			if dist < 12.0:
				_a_step = AnchorStep.APPROACH
		AnchorStep.APPROACH:
			_tick_approach()
		AnchorStep.PAYOUT:
			_steer(_wind_from)  # bow to the wind: backs straight downwind
			# The lever has no 0.33 astern step: astern only while the sternway is slow.
			var slow: bool = -physics.u < cfg.anchor_payout_mps
			_set_lever(cfg.anchor_payout_throttle if slow else 0.0)
			if anchor.state == Anchor.State.UP:
				_a_step = AnchorStep.APPROACH  # the drop was refused; try again
			elif anchor.state == Anchor.State.SET:
				_a_step = AnchorStep.CHECK
				_check_t = 0.0
				_set_lever(cfg.anchor_check_throttle)
		AnchorStep.CHECK:
			_steer(_wind_from)
			_check_t += dt
			if anchor.dragging:
				_tried.append(_spot)
				_a_step = AnchorStep.RAISE
				_raise_far = true
				_set_lever(cfg.raise_throttle)
				anchor.cmd_hold()
			elif _check_t >= cfg.anchor_check_s:
				_set_lever(0.0)
				_engine_off()
				_set_automated(false)
				phase = Phase.ANCHORED
				var id: StringName = destination_id
				destination_kind = &""
				arrived.emit(&"anchorage", id)
		AnchorStep.RAISE:
			if not _drive_raise():
				return
			var next: Variant = (
				AutoNav.pick_spot(destination, cfg, _tried) if _tried.size() < 2 else null
			)
			if next == null:
				_msg("AUTO_ANCHOR_FAILED", &"warning")
				_set_lever(0.0)
				_set_automated(false)
				destination_kind = &""
				phase = Phase.STOPPED
				return
			_spot = next
			_a_step = AnchorStep.TRANSIT


func _tick_approach() -> void:
	var bow: Vector2 = anchor.bow()
	var dist: float = bow.distance_to(_spot)
	if dist > cfg.anchor_drop_radius_m:
		_steer(AutoNav.bearing(physics.pos, _spot))
	else:
		_steer_rudder(0.0)
	var slow: bool = physics.sog < cfg.anchor_drop_sog_mps
	if dist > cfg.anchor_neutral_m or (slow and dist > cfg.anchor_drop_radius_m + 1.0):
		_set_lever(cfg.anchor_approach_throttle)
	else:
		_set_lever(0.0)
	if dist <= cfg.anchor_drop_radius_m and slow:
		anchor.cmd_tap()
		if anchor.state == Anchor.State.DROPPING:
			_a_step = AnchorStep.PAYOUT
			_set_lever(cfg.anchor_payout_throttle)


func _set_automated(on: bool) -> void:
	if on == _automated:
		return
	_automated = on
	InputRouter.request_context(InputRouter.Context.AUTOMATED, on)


# --- hazard avoidance ---


## Every PROBE_S: when the desired heading meets water under depth_min_m within depth_ahead_m,
## the nearest heading (or the other tack / gybe) that stays deep for avoid_clear_m.
func _avoid(desired: float, dt: float) -> float:
	if Clock.sim_time < _override[2]:  # ticket 36: AutoTraffic's give-way or stand-on course
		return _override[0]
	_probe_t -= dt
	if _probe_t > 0.0:
		return _avoid_heading if _avoiding else desired
	_probe_t = PROBE_S
	_avoiding = false
	if AutoNav.shallow_at(physics.pos, desired, cfg.depth_ahead_m, cfg.depth_min_m) >= INF:
		return desired
	var other: float = INF
	if mode == Mode.BEAT:
		other = _wind_from + _side * deg_to_rad(polar.best_upwind_twa(tws_avg_kn()))
	elif mode == Mode.RUN:
		other = _wind_from + _side * deg_to_rad(cfg.run_twa_deg)
	var no_go: float = deg_to_rad(polar.best_upwind_twa(tws_avg_kn()) - cfg.layline_tol_deg)
	var best: float = INF
	var best_cost: float = INF
	var far_h: float = desired
	var far_d: float = -1.0
	var cands: Array[float] = []
	var k: float = cfg.avoid_step_deg
	while k <= cfg.avoid_max_deg + 1e-3:
		cands.append(desired + deg_to_rad(k))
		cands.append(desired - deg_to_rad(k))
		k += cfg.avoid_step_deg
	if other < INF:
		cands.append(other)
	for h: float in cands:
		var is_other: bool = h == other
		if not is_other and absf(angle_difference(h, _wind_from)) < no_go:
			continue
		var cost: float = absf(angle_difference(desired, h))
		var shallow: float = AutoNav.shallow_at(physics.pos, h, cfg.avoid_clear_m, cfg.depth_min_m)
		if shallow >= INF and cost < best_cost:
			best = h
			best_cost = cost
		elif shallow > far_d and shallow < INF:
			far_d = shallow
			far_h = h
	if best >= INF:
		best = far_h
	if best == other:
		_switch_side()
		return best
	_avoiding = true
	_avoid_heading = best
	return best


# --- engine ---


func _engine_on(throttle: float) -> void:
	_engine_stop = false
	_engine_goal = _step_for(throttle)
	if motor.state == Motor.State.OFF or motor.state == Motor.State.STOPPING:
		_engine_ours = true


func _engine_off() -> void:
	_engine_goal = -1
	_engine_stop = true
	_engine_ours = false


## Sets the lever now when the engine runs, else once it has started.
func _set_lever(throttle: float) -> void:
	var i: int = _step_for(throttle)
	if motor.state == Motor.State.RUNNING:
		motor.cmd_set_step(i)
		_engine_goal = -1
	else:
		_engine_on(throttle)


func _tick_engine() -> void:
	if _engine_stop:
		if motor.state == Motor.State.RUNNING:
			motor.cmd_set_step(_step_for(0.0))
			motor.cmd_toggle()
		if motor.state != Motor.State.STARTING:
			_engine_stop = false
		return
	if _engine_goal < 0:
		return
	match motor.state:
		Motor.State.OFF:
			if motor.fuel_l <= 0.0:
				_engine_goal = -1
				return
			motor.cmd_set_step(_step_for(0.0))
			motor.cmd_toggle()
		Motor.State.RUNNING:
			motor.cmd_set_step(_engine_goal)
			_engine_goal = -1


## The motor lever step nearest to throttle.
func _step_for(throttle: float) -> int:
	var steps: PackedFloat32Array = motor.cfg.steps
	var best: int = 0
	for i in steps.size():
		if absf(steps[i] - throttle) < absf(steps[best] - throttle):
			best = i
	return best


# --- averages and wind ---


func _sample(dt: float) -> void:
	var tw: Vector2 = Wind.main.velocity_at(physics.pos) if Wind.main != null else Vector2.ZERO
	var tws: float = tw.length()
	var wf: float = (
		wrapf(atan2(-tw.x, tw.y), 0.0, TAU)
		if tws > 1e-6
		else wrapf(physics.heading + physics.twa, 0.0, TAU)
	)
	var unit: Vector2 = Vector2(sin(wf), cos(wf))
	if not _have_wind:
		_have_wind = true
		_wind_vec = unit
		_leeway = _leeway_now()
	else:
		var a: float = 1.0 - exp(-dt / WIND_TAU_S)
		_wind_vec = _wind_vec.lerp(unit, a)
		_leeway = lerpf(_leeway, _leeway_now(), a)
	_wind_from = wrapf(atan2(_wind_vec.x, _wind_vec.y), 0.0, TAU)
	_sample_t -= dt
	if _sample_t > 0.0 and not _tws_buf.is_empty():
		return
	_sample_t += SAMPLE_S
	if _sample_t <= 0.0:
		_sample_t = SAMPLE_S
	AutoNav.push(_tws_buf, tws / KN, cfg.tws_avg_s / SAMPLE_S)
	AutoNav.push(_heel_buf, absf(rad_to_deg(physics.heel)), cfg.heel_reef_wait_s / SAMPLE_S)


## Leeway for course corrections: meaningless at low speed, so faded out there and clamped.
func _leeway_now() -> float:
	var lim: float = deg_to_rad(cfg.leeway_max_deg)
	return clampf(physics.leeway, -lim, lim) * smoothstep(0.5, 1.5, physics.stw)


## The 10 m true wind speed averaged over the last tws_avg_s, kn.
func tws_avg_kn() -> float:
	return AutoNav.mean(_tws_buf)


func _heel_avg_deg() -> float:
	return AutoNav.mean(_heel_buf)


## Smoothed true wind direction (where it blows from), radians.
func wind_from() -> float:
	return _wind_from


# --- helpers ---


func _current_cog() -> float:
	if physics == null:
		return course
	return physics.cog if physics.sog > 0.3 else physics.heading


func _on_player_used(task: StringName) -> void:
	if task == &"helm":
		return
	hand_tasks[task] = true
	if task == &"furl":
		_furl_held = false
		_unfurling = false


func _msg(key: String, kind: StringName) -> void:
	Events.message.emit(tr(key), kind)


# --- status ---


func _status_key() -> String:
	if PHASE_STATUS.has(phase):
		if phase == Phase.ANCHORING and _a_step == AnchorStep.RAISE:
			return "AUTO_RAISING"
		return PHASE_STATUS[phase]
	var key: String = "AUTO_REACHING" if destination_kind != &"" else "AUTO_HOLDING"
	if _turn != Turn.NONE:
		key = "AUTO_TACKING" if _turn == Turn.TACK else "AUTO_JIBING"
	elif controls.main_state == BoatControls.MainState.REEFING:
		key = "AUTO_REEFING"
	elif mode == Mode.BEAT:
		key = "AUTO_BEAT_STBD" if physics.twa >= 0.0 else "AUTO_BEAT_PORT"
	elif mode == Mode.RUN:
		key = "AUTO_RUN_STBD" if physics.twa >= 0.0 else "AUTO_RUN_PORT"
	return key


func _set_status(key: String) -> void:
	var text: String = tr(key) if key != "" else ""
	if text == status_text:
		return
	status_text = text
	status_changed.emit(text)


# --- save ---


func to_dict() -> Dictionary:
	var d: Dictionary = {}
	for key: String in AutoNav.PILOT_SAVE_KEYS:
		d[key] = get(key)
	d["destination_kind"] = String(destination_kind)
	d["destination_id"] = String(destination_id)
	d["hand_tasks"] = hand_tasks.keys().map(func(k: StringName) -> String: return String(k))
	d["destination"] = [destination.x, destination.y]
	d["spot"] = [_spot.x, _spot.y]
	d["wind_vec"] = [_wind_vec.x, _wind_vec.y]
	d["route"] = route.map(func(p: Vector2) -> Array: return [p.x, p.y])
	d["via"] = via.to_dict()
	d["tried"] = _tried.map(func(p: Vector2) -> Array: return [p.x, p.y])
	d["tws_buf"] = Array(_tws_buf)
	d["heel_buf"] = Array(_heel_buf)
	d["gust"] = _gust.to_dict()
	d["clear"] = _clear.to_dict()
	return d


func from_dict(d: Dictionary) -> void:
	_release_furl()
	for key: String in AutoNav.PILOT_SAVE_KEYS:
		if not d.has(key):
			continue
		match typeof(get(key)):
			TYPE_BOOL:
				set(key, bool(d[key]))
			TYPE_INT:
				set(key, int(d[key]))
			_:
				set(key, float(d[key]))
	destination_kind = StringName(str(d.get("destination_kind", "")))
	destination_id = StringName(str(d.get("destination_id", "")))
	hand_tasks.clear()
	for k: Variant in d.get("hand_tasks", []):
		hand_tasks[StringName(str(k))] = true
	destination = AutoNav.vec(d.get("destination", [0.0, 0.0]))
	_spot = AutoNav.vec(d.get("spot", [0.0, 0.0]))
	_wind_vec = AutoNav.vec(d.get("wind_vec", [0.0, 1.0]))
	_wind_from = wrapf(atan2(_wind_vec.x, _wind_vec.y), 0.0, TAU)
	route.clear()
	for p: Variant in d.get("route", []):
		route.append(AutoNav.vec(p))
	via.from_dict(d.get("via", {}))
	_tried.clear()
	for p: Variant in d.get("tried", []):
		_tried.append(AutoNav.vec(p))
	_tws_buf = PackedFloat32Array(d.get("tws_buf", []))
	_heel_buf = PackedFloat32Array(d.get("heel_buf", []))
	_gust.from_dict(d.get("gust", {}))
	_clear.from_dict(d.get("clear", {}))
	_probe_t = 0.0
	_avoiding = false
	_set_automated(enabled and phase == Phase.ANCHORING)
