class_name Motor
extends Node
## The auxiliary inboard diesel: start/stop state machine, six-step throttle lever, thrust and
## prop walk (a BoatPhysics external force), prop wash over the rudder, fuel and engine hours.
## Child of PlayerBoat, ticked before physics.step. Numbers come from MotorConfig.
## Issue #85: a start needs the battery on and the fuel shut-off open (BoatSystems, `systems`);
## the raw-water and fuel stops call stop_now().
## Issue #86: a fouled propeller (`prop_fouled`: no thrust, any gear stalls a restarted engine)
## and a failed engine (`failed`: every start cranks, then gives up). Emergencies sets them.

signal state_changed(state: State)
signal throttle_changed(step_index: int, throttle: float)

enum State { OFF, STARTING, RUNNING, STOPPING }

var physics: BoatPhysics:
	set = _set_physics
var cfg: MotorConfig
var state: State = State.OFF
var step_index: int = 2  # index into cfg.steps; 2 = neutral
var throttle: float = 0.0  # actual, follows the lever at lever_rate
var fuel_l: float = 80.0
var engine_hours: float = 0.0  # sim seconds / 3600
var input_enabled: bool = true  # false while an automated sequence owns the boat
var systems: BoatSystems  # #85 (PlayerBoat sets it); null = no interlocks
var prop_fouled: bool = false  # #86: a line round the propeller: no thrust
var failed: bool = false  # #86: the engine won't start
## Issue #86: the line has just wrapped and the engine labours on in gear (the stall rule waits
## until the engine has stopped once); the sound reads it.
var labouring: bool = false
var stall_s: float = 0.0  # #86: seconds in gear with the propeller fouled

var _state_t: float = 0.0
var _thrust: Callable


func _init() -> void:
	_thrust = _thrust_force
	use_config(BoatTypes.default_type().motor)


## Issue #110: the boat type's motor (a full tank, lever in neutral).
func use_config(c: MotorConfig) -> void:
	cfg = c if c != null else MotorConfig.new()
	fuel_l = cfg.tank_l
	step_index = _neutral_index()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and physics != null:
		physics.rudder_inflow_extra = 0.0
		physics.prop_engaged = 0.0


func _ready() -> void:
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)


func _set_physics(p: BoatPhysics) -> void:
	if physics != null:
		physics.external_forces.erase(_thrust)
		physics.rudder_inflow_extra = 0.0
		physics.prop_engaged = 0.0
	physics = p
	if physics != null and not physics.external_forces.has(_thrust):
		physics.external_forces.append(_thrust)


# --- commands (player buttons, auto-sail, docking, tests) ---


## A / M: start when off, stop when running; ignored while starting or stopping.
func cmd_toggle() -> void:
	match state:
		State.OFF:
			if systems != null and not systems.battery_on:
				_msg("MSG_BATTERY_SWITCH_OFF", &"warning")
				Events.engine_start_refused.emit(&"battery_off")
			elif systems != null and not systems.fuel_open:
				_msg("MSG_FUEL_SHUT_OFF", &"warning")
				Events.engine_start_refused.emit(&"fuel_off")
			elif absf(lever()) > 1e-6:
				# #85: lesson C2 fails on a start tried in gear (#38 refuses it).
				Events.systems_changed.emit(&"engine_started_in_gear", true)
				_msg("MSG_THROTTLE_NEUTRAL", &"warning")
			elif fuel_l <= 0.0:
				_msg("MSG_OUT_OF_FUEL", &"warning")
			else:
				_set_state(State.STARTING)
				_msg("MSG_ENGINE_STARTING", &"info")
		State.RUNNING:
			_set_state(State.STOPPING)


## Moves the lever by delta_steps (+1 up / -1 down), clamped to the ends.
func cmd_step(delta_steps: int) -> void:
	cmd_set_step(step_index + delta_steps)


func cmd_set_step(index: int) -> void:
	var i: int = clampi(index, 0, cfg.steps.size() - 1)
	if i == step_index:
		return
	step_index = i
	throttle_changed.emit(step_index, throttle)


## The lever's throttle value (-1 full astern .. 1 full ahead).
func lever() -> float:
	return cfg.steps[step_index]


## The throttle that makes thrust: 0 unless the engine is running.
func effective_throttle() -> float:
	return throttle if state == State.RUNNING else 0.0


func rpm() -> float:
	if state != State.RUNNING:
		return 0.0
	return cfg.idle_rpm + (cfg.max_rpm - cfg.idle_rpm) * absf(throttle)


# --- tick ---


func tick(dt: float) -> void:
	if dt <= 0.0:
		return
	var before: float = throttle
	throttle = move_toward(throttle, lever(), cfg.lever_rate * dt)
	if throttle != before:
		throttle_changed.emit(step_index, throttle)
	_state_t += dt
	match state:
		State.STARTING:
			if failed and _state_t >= cfg.failed_crank_s - 1e-6:
				_set_state(State.OFF)
				_msg("MSG_ENGINE_WONT_START", &"warning")
			elif not failed and _state_t >= cfg.start_time_s - 1e-6:
				_set_state(State.RUNNING)
				_msg("MSG_ENGINE_ON", &"info")
		State.STOPPING:
			if _state_t >= cfg.stop_time_s - 1e-6:
				_set_state(State.OFF)
				_msg("MSG_ENGINE_OFF", &"info")
		State.RUNNING:
			engine_hours += dt / 3600.0
			fuel_l = maxf(0.0, fuel_l - cfg.burn_full_lph * absf(throttle) / 3600.0 * dt)
			if fuel_l <= 0.0:
				_msg("MSG_OUT_OF_FUEL", &"alarm")
				_set_state(State.STOPPING)
			else:
				_stall_tick(dt)


## Issue #86: a fouled propeller stalls a (re)started engine in any gear.
func _stall_tick(dt: float) -> void:
	if not prop_fouled or labouring or absf(lever()) < 1e-6:
		stall_s = 0.0
		return
	stall_s += dt
	if stall_s >= cfg.fouled_stall_s - 1e-6:
		stall_s = 0.0
		stop_now("MSG_ENGINE_STALLED")


## Issue #85: the engine stops at once (overheated, fuel starved), with message key.
func stop_now(key: String) -> void:
	if state == State.OFF:
		return
	_set_state(State.OFF)
	_msg(key, &"alarm")


func _set_state(s: State) -> void:
	state = s
	_state_t = 0.0
	if s != State.RUNNING:
		labouring = false
		stall_s = 0.0
	if s == State.STOPPING or s == State.OFF:
		cmd_set_step(_neutral_index())  # #138: a stopped engine leaves the lever in neutral
	state_changed.emit(state)


## BoatPhysics external force: thrust along the boat axis at the prop, and prop walk astern.
func _thrust_force(bp: BoatPhysics, water_boat: Vector2) -> Vector4:
	var t: float = 0.0 if prop_fouled else effective_throttle()
	var u_w: float = bp.u - water_boat.x
	bp.rudder_inflow_extra = prop_wash(t, u_w)
	# #10: a running engine (the prop turning in gear, or idling) keeps the transom flow clear
	bp.prop_engaged = 1.0 if state == State.STARTING or state == State.RUNNING else 0.0
	if t > 0.0:
		var f_u: float = cfg.thrust_ahead_n * t * maxf(0.0, 1.0 - u_w / cfg.free_speed_mps)
		return Vector4(f_u, 0.0, 0.0, 0.0)
	if t < 0.0:
		var a: float = absf(t)
		var f_w: float = -cfg.prop_walk_fraction * cfg.thrust_astern_n * a  # stern to port
		return Vector4(-cfg.thrust_astern_n * a, f_w, cfg.prop_x_m * f_w, 0.0)
	return Vector4.ZERO


## Prop wash over the rudder (m/s) at throttle t and water speed u_w: ahead only, fading to 0
## at prop_wash_fade_mps.
func prop_wash(t: float, u_w: float) -> float:
	if t <= 0.0:
		return 0.0
	var fade: float = clampf(1.0 - u_w / maxf(cfg.prop_wash_fade_mps, 1e-3), 0.0, 1.0)
	return cfg.prop_wash_mps * t * fade


func _neutral_index() -> int:
	for i in cfg.steps.size():
		if absf(cfg.steps[i]) < 1e-6:
			return i
	return 0


# --- player input ---


func _on_command(name: StringName) -> void:
	if not input_enabled:
		return
	match name:
		&"engine_toggle":
			cmd_toggle()
		&"throttle_up":
			cmd_step(1)
		&"throttle_down":
			cmd_step(-1)


func _msg(key: String, kind: StringName) -> void:
	Events.message.emit(tr(key), kind)


# --- save ---


func to_dict() -> Dictionary:
	var s: State = State.RUNNING if state == State.RUNNING else State.OFF
	return {
		"state": int(s),
		"step_index": step_index,
		"throttle": throttle,
		"fuel_l": fuel_l,
		"engine_hours": engine_hours,
	}


func from_dict(d: Dictionary) -> void:
	state = int(d.get("state", State.OFF)) as State
	if state != State.RUNNING:
		state = State.OFF
		labouring = false
	_state_t = 0.0
	step_index = clampi(int(d.get("step_index", step_index)), 0, cfg.steps.size() - 1)
	throttle = float(d.get("throttle", throttle))
	fuel_l = float(d.get("fuel_l", fuel_l))
	engine_hours = float(d.get("engine_hours", engine_hours))
	state_changed.emit(state)
	throttle_changed.emit(step_index, throttle)
