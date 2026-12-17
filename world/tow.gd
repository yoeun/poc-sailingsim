class_name Tow
extends Node
## Towing (#81): when the boat is stuck (hard aground, badly damaged, out of fuel in a
## calm, bilge full, dismasted) a tow takes it to the nearest dock for a fee, skipping game time
## for the trip. Offered from the pause menu and by a prompt that pops up by itself once per
## condition episode. A hurricane catching the boat away from a dock brings a free tow.
## Child of World; World.sim_step calls tick after the physics.
##
## A towed boat lies docked at the dock's first berth (DockingSequence.dock_now, #55) until
## the player casts off.

signal offered(reason: StringName)

const TOW_SPEED_MPS: float = 2.572  # 5 kn
const BASE_COST: float = 20.0
const COST_PER_NM: float = 2.0
const NM: float = 1852.0
const KN: float = 0.514444
const DAMAGE_PCT: float = 50.0
const CALM_KN: float = 4.0
const CALM_S: float = 60.0  # real seconds of calm with no fuel
const GROUNDED_OFFER_S: float = 60.0  # real seconds GROUNDED before the prompt pops up
const FAST_PCT: float = 70.0
const FADE_S: float = 0.5
const MENU_ORDER: int = 40
## Auto-offer triggers (each pops the prompt once per episode).
const TRIGGERS: Array[StringName] = [
	&"aground", &"damage", &"bilge_full", &"no_fuel_calm", &"dismasted"
]

var boat: PlayerBoat
var grounding: Grounding
var hull: HullState
var track: TrackRecorder
var pause_menu: PauseMenu
var prompt: TowPrompt
var fade: ColorRect  # World's fade rect; null = tow at once (tests)
var docks: Array[DockData] = []  # empty: Seabed.region's docks
var docking: DockingSequence  # #55: owns the docked state; null = Events only (tests)
var dismasted: bool = false  # #86's rigging failure sets it (Emergencies)
var docked_id: StringName = &""  # the dock the boat is held at, &"" = not docked
var towing: bool = false

var _calm_t: float = 0.0
var _shown: Dictionary = {}  # trigger -> true while its episode's prompt has been shown
var _rescue_pending: bool = false
var _weather: Weather
var _last_cost: float = 0.0


func _ready() -> void:
	PauseMenu.register_item(
		&"tow",
		"PAUSE_TOW",
		MENU_ORDER,
		_menu_tow,
		can_tow,
		func() -> bool: return Game.mode != &"learn",
		func() -> String: return tr("TOW_ONLY_WHEN"),
		PauseMenu.PAGE_BOAT
	)
	if not Events.docked.is_connected(_on_docked):
		Events.docked.connect(_on_docked)
		Events.cast_off.connect(_on_cast_off)


func _exit_tree() -> void:
	PauseMenu.unregister_item(&"tow")
	if Events.docked.is_connected(_on_docked):
		Events.docked.disconnect(_on_docked)
		Events.cast_off.disconnect(_on_cast_off)


## Listens for the hurricane (spec I9).
func watch_weather(w: Weather) -> void:
	_weather = w
	if w != null and not w.hurricane_arrived.is_connected(_on_hurricane):
		w.hurricane_arrived.connect(_on_hurricane)


## Issue #57: the rigging failure (#85) and the dock the boat is held at.
func to_dict() -> Dictionary:
	return {"dismasted": dismasted, "docked_id": String(docked_id)}


func from_dict(d: Dictionary) -> void:
	dismasted = bool(d.get("dismasted", false))
	docked_id = StringName(str(d.get("docked_id", "")))


func is_docked() -> bool:
	if docking != null:
		return docking.is_docked()
	return docked_id != &""


func reasons() -> Array[StringName]:
	var out: Array[StringName] = []
	if grounding != null and grounding.is_grounded():
		out.append(&"aground")
	if boat != null and boat.physics.hull_damage > DAMAGE_PCT:
		out.append(&"damage")
	if _no_fuel_calm():
		out.append(&"no_fuel_calm")
	if hull != null and hull.is_full():
		out.append(&"bilge_full")
	if dismasted:
		out.append(&"dismasted")
	return out


func can_tow() -> bool:
	return Game.mode != &"learn" and not is_docked() and not towing and not reasons().is_empty()


## Straight-line nearest dock (any dock has a free berth in v1); null with no docks. Docks with
## no berth the boat fits are skipped (#8), unless none has one.
func nearest_dock() -> DockData:
	var best: DockData = null
	var best_d: float = INF
	var all: Array[DockData] = _docks()
	var fitting: Array[DockData] = []
	for d: DockData in all:
		if _has_fitting_berth(d):
			fitting.append(d)
	for d: DockData in fitting if not fitting.is_empty() else all:
		var b: Vector3 = berth_of(d)
		var dist: float = boat.physics.pos.distance_to(Vector2(b.x, b.y))
		if dist < best_d:
			best_d = dist
			best = d
	return best


## 20 + 2 × distance in nm, rounded to whole dollars.
func cost_to(dock: DockData) -> float:
	return roundf(BASE_COST + COST_PER_NM * _distance_to(dock) / NM)


func dock_name(dock: DockData) -> String:
	var r: RegionData = Seabed.region
	if r != null:
		var isl: IslandData = r.island(dock.island_id)
		if isl != null and isl.display_name != "":
			return isl.display_name
	return String(dock.id)


## Fades out, tows the boat to the nearest dock and fades back in (at once without a fade rect).
func do_tow(free: bool = false) -> void:
	var dock: DockData = nearest_dock()
	if dock == null or towing:
		return
	if prompt != null and prompt.is_open():
		prompt.close()
	if fade == null:
		_tow_now(dock, free)
		return
	towing = true
	var was_paused: bool = Clock.paused
	Clock.paused = true  # the simulation stops during the fades
	var tw: Tween = fade.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(fade, "color:a", 1.0, FADE_S)
	tw.tween_callback(func() -> void: _place(dock, free))
	tw.tween_property(fade, "color:a", 0.0, FADE_S)
	tw.tween_callback(
		func() -> void:
			towing = false
			Clock.paused = was_paused
			_announce(dock, free)
	)


## Called by World.sim_step after the physics: watches the conditions.
func tick(dt: float) -> void:
	if _rescue_pending:
		_rescue_pending = false
		if not is_docked() and Game.mode != &"learn":
			do_tow(true)
			return
	if is_docked():
		return
	_tick_calm(dt)
	_auto_offer()


# --- internals ---


func _docks() -> Array[DockData]:
	if not docks.is_empty():
		return docks
	var out: Array[DockData] = []
	if Seabed.region != null:
		out.assign(Seabed.region.docks)
	return out


func _has_fitting_berth(d: DockData) -> bool:
	if docking == null:
		return true
	for i: int in d.berths.size():
		if docking.fits(d, i):
			return true
	return d.berths.is_empty()


## The dock's first berth the boat fits (#8; the first berth if none does).
func berth_index_of(d: DockData) -> int:
	if docking != null:
		for i: int in d.berths.size():
			if docking.fits(d, i):
				return i
	return 0


## That berth as Vector3(x, z, heading): heading (compass rad) from its −Z.
func berth_of(d: DockData) -> Vector3:
	if not d.berths.is_empty():
		var t: Transform3D = d.berths[berth_index_of(d)]
		var fwd: Vector3 = -t.basis.z
		return Vector3(t.origin.x, t.origin.z, wrapf(atan2(fwd.x, -fwd.z), 0.0, TAU))
	# No built berths (a dock outside the loaded scene): its approach point, bow to the dock.
	var h: float = deg_to_rad(d.heading_deg)
	var ap: Vector2 = d.approach_point
	if ap == Vector2.ZERO:
		ap = d.position + 30.0 * Vector2(sin(h), -cos(h))
	return Vector3(ap.x, ap.y, wrapf(h + PI, 0.0, TAU))


func _distance_to(dock: DockData) -> float:
	var b: Vector3 = berth_of(dock)
	return boat.physics.pos.distance_to(Vector2(b.x, b.y))


func _tow_now(dock: DockData, free: bool) -> void:
	_place(dock, free)
	_announce(dock, free)


## The tow itself: boat to the berth, systems stowed, time and money.
func _place(dock: DockData, free: bool) -> void:
	var d: float = _distance_to(dock)
	var cost: float = 0.0 if free else cost_to(dock)
	_last_cost = cost
	var b: Vector3 = berth_of(dock)
	var p: BoatPhysics = boat.physics
	p.pos = Vector2(b.x, b.y)
	p.heading = b.z
	p.u = 0.0
	p.v = 0.0
	p.yaw_rate = 0.0
	p.heel = 0.0
	p.heel_rate = 0.0
	p.rudder = 0.0
	p.rudder_target = 0.0
	_stow()
	if grounding != null:
		grounding.reset()
	boat.snap_visual()
	if docking != null:
		docking.dock_now(dock, berth_index_of(dock))  # emits Events.docked
	else:
		Events.docked.emit(dock.id)
	Clock.skip_game_seconds((d / TOW_SPEED_MPS) * Clock.day_rate)
	if not free:
		Events.charge.emit(cost, &"tow")
	if track != null:
		track.clear()
	_calm_t = 0.0
	Events.towed.emit(dock.id, cost, free)


## Anchor up with all rode in, engine off in neutral, jib furled, main down, no destination.
func _stow() -> void:
	var neutral: int = 0
	for i in boat.motor.cfg.steps.size():
		if absf(boat.motor.cfg.steps[i]) < 1e-6:
			neutral = i
	(
		boat
		. motor
		. from_dict(
			{
				"state": int(Motor.State.OFF),
				"step_index": neutral,
				"throttle": 0.0,
				"fuel_l": boat.motor.fuel_l,
				"engine_hours": boat.motor.engine_hours,
			}
		)
	)
	boat.anchor.from_dict({"state": int(Anchor.State.UP)})
	var c: Dictionary = boat.controls.to_dict()
	c["main_state"] = int(BoatControls.MainState.DOWN)
	c["reef"] = 0
	c["reef_to"] = 0
	c["reef_t"] = 0.0
	c["reef_queue"] = 0
	c["main_hoist"] = 0.0
	c["jib_furl"] = 0.0
	c["furl_target"] = 0.0
	c["sheet_eased"] = false
	c["sheet_return_rate"] = 0.0
	boat.controls.from_dict(c)
	boat.autopilot.cancel_sequence()
	boat.autopilot.clear_destination()


func _announce(dock: DockData, free: bool) -> void:
	if free:
		Events.message.emit(tr("MSG_TOW_RESCUE"), &"info")
	else:
		Events.message.emit(tr("MSG_TOWED") % [dock_name(dock), roundi(_last_cost)], &"info")


func _no_fuel_calm() -> bool:
	return boat != null and boat.motor.fuel_l <= 0.0 and _calm_t >= CALM_S - 1e-9


func _tick_calm(dt: float) -> void:
	var tws: float = 0.0
	if Wind.main != null:
		tws = Wind.main.speed_from_at(boat.physics.pos).x
	if boat.motor.fuel_l <= 0.0 and tws < CALM_KN * KN:
		_calm_t += dt
	else:
		_calm_t = 0.0


## The prompt pops up once per episode of each trigger.
func _auto_offer() -> void:
	for t: StringName in TRIGGERS:
		if not _trigger_on(t):
			_shown[t] = false
			continue
		if _shown.get(t, false) or not can_tow() or _menu_busy():
			continue
		_shown[t] = true
		_offer(t)
		return


func _trigger_on(t: StringName) -> bool:
	match t:
		&"aground":
			return (
				grounding != null
				and grounding.is_grounded()
				and grounding.grounded_time >= GROUNDED_OFFER_S - 1e-9
			)
		&"damage":
			return boat.physics.hull_damage > FAST_PCT
		&"bilge_full":
			return hull != null and hull.is_full()
		&"no_fuel_calm":
			return _no_fuel_calm()
		&"dismasted":  # #86's rigging failure
			return dismasted
	return false


func _menu_busy() -> bool:
	return (pause_menu != null and pause_menu.is_open()) or (prompt != null and prompt.is_open())


func _offer(reason: StringName) -> void:
	offered.emit(reason)
	_open_prompt()


func _open_prompt() -> void:
	var dock: DockData = nearest_dock()
	if prompt == null or dock == null:
		return
	prompt.open(tr("TOW_PROMPT") % [dock_name(dock), roundi(cost_to(dock))], _on_answer)


func _on_answer(accepted: bool) -> void:
	if accepted and can_tow():
		do_tow(false)


## Pause menu > Call for a tow: the prompt with the destination and the cost.
func _menu_tow() -> void:
	if pause_menu != null:
		pause_menu.close()
	_open_prompt()


func _on_hurricane() -> void:
	if Game.mode == &"learn" or is_docked():
		return
	_rescue_pending = true


func _on_docked(id: StringName) -> void:
	docked_id = id


func _on_cast_off() -> void:
	docked_id = &""
