class_name Anchor
extends Node
## The bower anchor, its 55 m rode and the windlass: drop, pay out, set, hold or drag, swing
## alarm, raise. The rode pulls the bow through a BoatPhysics external force. Child of
## PlayerBoat, ticked after the Motor and before physics.step. Numbers come from AnchorConfig.

signal state_changed(state: State, dragging: bool)
signal alarm(kind: StringName)  # &"dragging", &"swing_circle"
signal player_used(task: StringName)  # &"anchor": the player pressed the anchor button

enum State { UP, DROPPING, SET, RAISING }

const CONFIG_PATH := "res://data/anchor_config.tres"
const KN: float = 0.514444
const PROGRESS_EPS_M: float = 0.01  # rode growth under this does not count as progress
const LOW_TIDE_AHEAD_S: float = 12.0 * 3600.0  # the low tide warning looks this far ahead

var physics: BoatPhysics:
	set = _set_physics
var cfg: AnchorConfig
var state: State = State.UP
var dragging: bool = false
var paused: bool = false  # DROPPING or RAISING paused by a tap
var anchor_pos: Vector2  # on the seabed (x, z)
var rode_out: float = 0.0
var rode_target: float = 0.0
var input_enabled: bool = true  # false while an automated sequence owns the boat
var hint: String = ""  # message key for the anchor panel hint line, "" = none
## Ticket 61 (dragging anchor): the holding force × this; back to 1 when the anchor is raised.
var holding_scale: float = 1.0
## Ticket 64: the player stopped the payout with a tap; the rode stays that short once set (a
## tap when set lets out 5 m from there and pays out freely again).
var held_short: bool = false

var _depth: float = 0.0  # cached depth at the anchor
var _drop_t: float = 0.0  # s since the drop
var _stall_t: float = 0.0  # s since rode_out last grew while paying out
var _stall_ref: float = 0.0  # rode_out at the last progress
var _hint_shown: bool = false
var _let_out_shown: bool = false
var _clear_t: float = 0.0  # s with T <= holding while dragging
var _outside: bool = false  # bow outside the swing circle (alarm given)
var _windlass_paused: bool = false
var _broken_out: bool = false
var _tension: float = 0.0  # mean rode tension over the last physics step, N
var _t_sum: float = 0.0
var _t_n: int = 0
var _force: Callable


func _init() -> void:
	_force = _rode_force
	cfg = load(CONFIG_PATH) as AnchorConfig
	if cfg == null:
		cfg = AnchorConfig.new()


func _ready() -> void:
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)


func _set_physics(p: BoatPhysics) -> void:
	if physics != null:
		physics.external_forces.erase(_force)
	physics = p
	if physics != null and not physics.external_forces.has(_force):
		physics.external_forces.append(_force)


# --- commands (player button, auto-sail, tests) ---


## D-pad left tap: drop / pause or resume paying out / let out 5 m more / pause the windlass.
func cmd_tap() -> void:
	match state:
		State.UP:
			_drop()
		State.DROPPING:
			paused = not paused
			held_short = paused
			if not paused:
				_resume_payout()
			_emit_state()
		State.SET:
			if held_short:
				held_short = false
				rode_target = minf(rode_out + cfg.let_out_step_m, cfg.rode_total_m)
			elif rode_target >= cfg.rode_total_m - 1e-6:
				_msg(tr("MSG_RODE_ALL_OUT") % roundi(cfg.rode_total_m), &"info")
			else:
				var from: float = maxf(rode_target, rode_out)
				rode_target = minf(from + cfg.let_out_step_m, cfg.rode_total_m)
		State.RAISING:
			paused = not paused
			_emit_state()


## D-pad left held 1 s: raise (from DROPPING or SET, dragging included).
func cmd_hold() -> void:
	if state != State.DROPPING and state != State.SET:
		return
	dragging = false
	paused = false
	held_short = false
	_broken_out = false
	_windlass_paused = false
	_outside = false
	hint = ""
	_enter(State.RAISING)


func depth_at_anchor() -> float:
	return Seabed.depth(anchor_pos)


## Ticket 39: the least still water at the boat over the next 12 game hours (from game time now).
func lowest_water_m(now: float) -> float:
	var d: float = Seabed.depth(physics.pos) - Seabed.tide_m()
	return d + Tide.lowest_between(now, now + LOW_TIDE_AHEAD_S)


## Ticket 07's low tide warning, real since ticket 39: anchored (not UP) where the lowest water
## over the next 12 game hours is under draft + min_extra_depth_m.
func low_tide_warning() -> bool:
	if state == State.UP or physics == null or not Seabed.tide_fn.is_valid():
		return false
	var need: float = physics.cfg.draft_m + cfg.min_extra_depth_m
	return lowest_water_m(Clock.game_time) < need


func scope() -> float:
	return rode_out / maxf(depth_at_anchor(), 1e-3)


func holding_force() -> float:
	if state == State.UP:
		return 0.0
	var scope_factor: float = clampf(
		(scope() - 1.0) / maxf(cfg.target_scope - 1.0, 1e-3), 0.15, 1.0
	)
	var bottom_factor: float = Seabed.holding_factor(Seabed.bottom(anchor_pos))
	return cfg.base_holding_n * bottom_factor * scope_factor * holding_scale


## Rode tension, N (mean over the last physics step).
func tension() -> float:
	return _tension


func swing_radius() -> float:
	var loa: float = physics.cfg.loa_m if physics != null else 0.0
	return rode_out + loa + cfg.swing_margin_m


## True once the anchor has broken out of the bottom while raising (the rode no longer pulls).
func is_broken_out() -> bool:
	return _broken_out


## The bow roller in world (x, z).
func bow() -> Vector2:
	return physics.pos + physics.forward() * cfg.bow_x_m


# --- tick ---


func tick(dt: float) -> void:
	if dt <= 0.0 or physics == null:
		return
	if _t_n > 0:
		_tension = _t_sum / float(_t_n)
		_t_sum = 0.0
		_t_n = 0
	match state:
		State.DROPPING:
			_tick_dropping(dt)
		State.SET:
			_tick_set(dt)
		State.RAISING:
			_tick_raising(dt)


func _drop() -> void:
	if physics.sog >= cfg.max_speed_to_drop_mps:
		_msg(tr("MSG_TOO_FAST_ANCHOR") % roundi(cfg.max_speed_to_drop_mps / KN), &"warning")
		return
	var b: Vector2 = bow()
	var d: float = Seabed.depth(b)
	var max_depth: float = cfg.rode_total_m / 3.0
	if d > max_depth:
		_msg(tr("MSG_TOO_DEEP_ANCHOR") % floori(max_depth), &"warning")
		return
	if d < physics.cfg.draft_m + cfg.min_extra_depth_m:
		_msg(tr("MSG_TOO_SHALLOW_ANCHOR"), &"warning")
		return
	anchor_pos = b
	_depth = d
	rode_target = minf(cfg.target_scope * d, cfg.rode_total_m)
	rode_out = minf(_dist3d(), rode_target)
	dragging = false
	paused = false
	held_short = false
	hint = ""
	_drop_t = 0.0
	_clear_t = 0.0
	_outside = false
	_broken_out = false
	_windlass_paused = false
	_tension = 0.0
	_t_sum = 0.0
	_t_n = 0
	_resume_payout()
	_enter(State.DROPPING)
	_msg(tr("MSG_ANCHOR_DROPPING"), &"info")


func _resume_payout() -> void:
	_stall_t = 0.0
	_stall_ref = rode_out
	_hint_shown = false
	_let_out_shown = false
	hint = ""


func _tick_dropping(dt: float) -> void:
	_drop_t += dt
	if not paused and rode_out < rode_target:
		_payout()
		if rode_out > _stall_ref + PROGRESS_EPS_M:
			_stall_ref = rode_out
			_stall_t = 0.0
			if _hint_shown:
				_hint_shown = false
				hint = ""
		else:
			_stall_t += dt
		if _stall_t >= cfg.stall_hint_s - 1e-6 and not _hint_shown:
			_hint_shown = true
			hint = "MSG_MOTOR_ASTERN_SET"
			_msg(tr("MSG_MOTOR_ASTERN_SET"), &"info")
		if _stall_t >= cfg.stall_give_up_s - 1e-6:
			paused = true  # stop paying out and check with what is out
			_emit_state()
	if paused or rode_out >= rode_target - 1e-6:
		_set_check()


func _set_check() -> void:
	if _drop_t < cfg.set_time_s - 1e-6:
		return
	if rode_out > cfg.set_min_scope * _depth:
		paused = false
		hint = ""
		_enter(State.SET)
		_msg(tr("MSG_ANCHOR_SET") % scope(), &"info")
	elif not _let_out_shown:
		_let_out_shown = true
		hint = "MSG_LET_OUT_MORE"
		_msg(tr("MSG_LET_OUT_MORE"), &"info")


func _tick_set(dt: float) -> void:
	if not held_short:
		_payout()
	var hold: float = holding_force()
	if _tension > hold:
		var speed: float = minf((_tension - hold) / cfg.drag_divisor_n, cfg.drag_max_mps)
		var to_bow: Vector2 = bow() - anchor_pos
		anchor_pos += to_bow.limit_length(speed * dt)
		_depth = Seabed.depth(anchor_pos)
		_clear_t = 0.0
		if not dragging:
			dragging = true
			_emit_state()
			alarm.emit(&"dragging")
			_msg(tr("MSG_ANCHOR_DRAGGING"), &"alarm")
	elif dragging:
		_clear_t += dt
		if _clear_t >= cfg.drag_clear_s - 1e-6:
			dragging = false
			_clear_t = 0.0
			_emit_state()
	var outside: bool = bow().distance_to(anchor_pos) > swing_radius()
	if outside and not _outside:
		alarm.emit(&"swing_circle")
		_msg(tr("MSG_SWING_ALARM"), &"alarm")
	_outside = outside


func _tick_raising(dt: float) -> void:
	if paused:
		return
	if _broken_out:
		rode_out = maxf(0.0, rode_out - cfg.windlass_mps * dt)
		if rode_out <= 0.0:
			rode_out = 0.0
			rode_target = 0.0
			_broken_out = false
			_tension = 0.0
			hint = ""
			_enter(State.UP)
			_msg(tr("MSG_ANCHOR_UP"), &"info")
		return
	if _tension >= cfg.windlass_max_pull_n:
		if not _windlass_paused:
			_windlass_paused = true
			hint = "MSG_MOTOR_TO_ANCHOR"
			_msg(tr("MSG_MOTOR_TO_ANCHOR"), &"warning")
		return
	if _windlass_paused:
		_windlass_paused = false
		hint = ""
	var rate: float = cfg.windlass_mps
	if _stretch() > 0.0:
		# Taut: the boat has to be hauled up; the windlass slows as its pull nears the limit.
		var load: float = clampf(1.0 - _tension / cfg.windlass_max_pull_n, 0.0, 1.0)
		rate = minf(cfg.windlass_mps, cfg.windlass_max_boat_mps) * load
	rode_out = maxf(0.0, rode_out - rate * dt)
	if rode_out < cfg.breakout_scope * _depth:
		_broken_out = true
		_tension = 0.0
		_emit_state()


## Pays out rode as the bow falls back, up to rode_target.
func _payout() -> void:
	if rode_out < rode_target:
		rode_out = clampf(_dist3d(), rode_out, rode_target)


## Straight-line distance from the bow roller to the anchor on the bottom.
func _dist3d() -> float:
	var dh: float = bow().distance_to(anchor_pos)
	var dv: float = _depth + cfg.bow_height_m
	return sqrt(dh * dh + dv * dv)


func _horizontal_length() -> float:
	return sqrt(maxf(rode_out * rode_out - _depth * _depth, 0.0))


func _stretch() -> float:
	return maxf(0.0, bow().distance_to(anchor_pos) - _horizontal_length())


## BoatPhysics external force: the rode tension at the bow, toward the anchor.
func _rode_force(bp: BoatPhysics, _water_boat: Vector2) -> Vector4:
	if state == State.UP or _broken_out:
		return Vector4.ZERO
	var f: Vector2 = bp.forward()
	var s: Vector2 = bp.starboard()
	var b: Vector2 = bp.pos + f * cfg.bow_x_m
	var to_anchor: Vector2 = anchor_pos - b
	var dh: float = to_anchor.length()
	var t: float = 0.0
	if dh > 1e-6:
		var stretch: float = dh - _horizontal_length()
		if stretch > 0.0:
			var dir: Vector2 = to_anchor / dh
			var bow_vel: Vector2 = bp.world_velocity() + s * (bp.yaw_rate * cfg.bow_x_m)
			var closing: float = -bow_vel.dot(dir)  # + moving away from the anchor
			t = stretch * cfg.stretch_n_per_m + maxf(closing, 0.0) * cfg.damping_n_s_per_m
	_t_sum += t
	_t_n += 1
	if t <= 0.0:
		return Vector4.ZERO
	var force: Vector2 = to_anchor / dh * t
	var f_w: float = force.dot(s)
	return Vector4(force.dot(f), f_w, cfg.bow_x_m * f_w, 0.0)


func _enter(s: State) -> void:
	state = s
	_emit_state()


func _emit_state() -> void:
	state_changed.emit(state, dragging)
	Events.anchor_state_changed.emit(int(state))


# --- player input ---


func _on_command(name: StringName) -> void:
	if not input_enabled or physics == null:
		return
	match name:
		&"anchor_tap":
			player_used.emit(&"anchor")
			cmd_tap()
		&"anchor_hold":
			player_used.emit(&"anchor")
			cmd_hold()


func _msg(text: String, kind: StringName) -> void:
	Events.message.emit(text, kind)


# --- save ---


func to_dict() -> Dictionary:
	return {
		"state": int(state),
		"dragging": dragging,
		"paused": paused,
		"anchor_x": anchor_pos.x,
		"anchor_z": anchor_pos.y,
		"rode_out": rode_out,
		"rode_target": rode_target,
		"held_short": held_short,
		"hint": hint,
		"depth": _depth,
		"drop_t": _drop_t,
		"stall_t": _stall_t,
		"stall_ref": _stall_ref,
		"hint_shown": _hint_shown,
		"let_out_shown": _let_out_shown,
		"clear_t": _clear_t,
		"outside": _outside,
		"windlass_paused": _windlass_paused,
		"broken_out": _broken_out,
		"tension": _t_sum / float(_t_n) if _t_n > 0 else _tension,
	}


func from_dict(d: Dictionary) -> void:
	state = int(d.get("state", State.UP)) as State
	dragging = bool(d.get("dragging", false))
	paused = bool(d.get("paused", false))
	anchor_pos = Vector2(float(d.get("anchor_x", 0.0)), float(d.get("anchor_z", 0.0)))
	rode_out = float(d.get("rode_out", 0.0))
	rode_target = float(d.get("rode_target", 0.0))
	held_short = bool(d.get("held_short", false))
	hint = String(d.get("hint", ""))
	_depth = float(d.get("depth", Seabed.depth(anchor_pos)))
	_drop_t = float(d.get("drop_t", 0.0))
	_stall_t = float(d.get("stall_t", 0.0))
	_stall_ref = float(d.get("stall_ref", rode_out))
	_hint_shown = bool(d.get("hint_shown", false))
	_let_out_shown = bool(d.get("let_out_shown", false))
	_clear_t = float(d.get("clear_t", 0.0))
	_outside = bool(d.get("outside", false))
	_windlass_paused = bool(d.get("windlass_paused", false))
	_broken_out = bool(d.get("broken_out", false))
	_tension = float(d.get("tension", 0.0))
	_t_sum = 0.0
	_t_n = 0
	_emit_state()
