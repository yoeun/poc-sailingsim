class_name Emergencies
extends Node
## Emergencies and breakdowns (#86): taking on water, steering failure, a fouled
## propeller, engine failure, a parted shroud, a dragging anchor and a fire. Each has a start,
## the symptoms a skipper notices, the right first actions (resolved) and a failure. Learn lesson
## C13 (#89) starts them on purpose with start(); in Cruise, with Settings > Gameplay
## "Breakdowns: Rare", the mechanical ones (CRUISE_KINDS) start at random while sailing or
## motoring offshore, and stay `broken` until repaired at a dock (the Services tab).
## Child of PlayerBoat (it reads the boat's physics, controls, motor, anchor, systems and
## autopilot); World sets hull, tow, docking, manual_docking and passage and calls tick() after
## the docking and before the hull, so the leak lands in the same step.
## Every started / resolved / failed is an Events.message and Events.emergency (Logbook and
## LessonRunner forward it to their checkers as the event `emergency`). Water and the fouled
## propeller "start" when their symptoms show (the bilge alarm, the line wrapping); before that
## they are armed (is_active is true). Numbers come from EmergencyConfig.

signal started(kind: StringName)
signal resolved(kind: StringName)  # the right first actions are complete
signal failed(kind: StringName, reason_key: String)  # sinking, dismasted, fire out of control, engine damaged

const CONFIG_PATH := "res://data/emergency_config.tres"
const SMOKE_SCENE := preload("res://boat/fx/smoke.tscn")
const KINDS: Array[StringName] = [
	&"taking_on_water",
	&"steering_failure",
	&"fouled_prop",
	&"engine_failure",
	&"rigging_failure",
	&"dragging_anchor",
	&"fire"
]
const CRUISE_KINDS: Array[StringName] = [
	&"taking_on_water", &"steering_failure", &"fouled_prop", &"engine_failure", &"rigging_failure"
]
const LEAK_SEACOCKS: Array[StringName] = [
	&"head_intake", &"head_outlet", &"galley_sink", &"engine_raw_water"
]
const LEAK_HINTS: Dictionary = {
	&"head_intake": "MSG_LEAK_AT_HEAD",
	&"head_outlet": "MSG_LEAK_AT_HEAD",
	&"galley_sink": "MSG_LEAK_AT_GALLEY",
	&"engine_raw_water": "MSG_LEAK_AT_ENGINE",
}
const FAIL_KEYS: Dictionary = {
	&"sinking": "MSG_EMERG_SINKING",
	&"dismasted": "MSG_EMERG_DISMASTED",
	&"fire_out_of_control": "MSG_EMERG_FIRE_LOST",
	&"engine_damaged": "MSG_EMERG_ENGINE_DAMAGED",
}
const LAND_RINGS: int = 4  # random breakdowns: land sampled on this many rings out to min_land_m
const LAND_BEARINGS: int = 16

var cfg: EmergencyConfig
var boat: Node  # PlayerBoat (or a stand-in with physics, controls, motor, anchor, systems, autopilot)
var hull: HullState  # World sets it; null = no bilge
var tow: Tow  # World sets it; null = no tow (Learn has one but never offers it)
var docking: DockingSequence
var manual_docking: ManualDocking  # Learn
var passage: Passage
var active: Dictionary = {}  # kind → state Dictionary
var broken: Dictionary = {}  # kind → true until repaired at a dock (Cruise)
var leak_seacock: StringName = &""  # the failed hose (until repaired)
var shroud_side: int = 0  # +1 starboard / -1 port shroud parted (until repaired), 0 = none
var back_s: float = 0.0  # broken side to windward with heel over shroud_heel_deg this long
var session_s: float = 0.0  # real seconds since the game was loaded or started
var rng := RandomNumberGenerator.new()

var _smoke: FireSmoke


func _init() -> void:
	name = "Emergencies"
	cfg = load(CONFIG_PATH) as EmergencyConfig
	if cfg == null:
		cfg = EmergencyConfig.new()
	reseed()


func _ready() -> void:
	var s: BoatSystems = _systems()
	if s != null:
		s.fire_burning = fire_burning
		if not s.extinguisher_emptied.is_connected(_on_extinguisher_emptied):
			s.extinguisher_emptied.connect(_on_extinguisher_emptied)


## The breakdowns' RNG from the game seed (a new game; tests).
func reseed() -> void:
	rng.seed = Game.rng_seed(Game.RNG_BREAKDOWNS)


func is_active(kind: StringName) -> bool:
	return active.has(kind)


## True while a fire burns (BoatSystems leaves the extinguisher message to us then).
func fire_burning() -> bool:
	return active.has(&"fire") and not bool((active[&"fire"] as Dictionary)["out"])


## 0..1: how thick the fire's smoke is (its burning time over fire_out_of_control_s).
func fire_density() -> float:
	if not fire_burning():
		return 0.0
	var st: Dictionary = active[&"fire"]
	return clampf(float(st["burn_s"]) / maxf(cfg.fire_out_of_control_s, 1.0), 0.0, 1.0)


# --- start ---


## Starts (or arms) an emergency. params: taking_on_water "seacock"; steering_failure
## "angle_deg"; fire "variant" (&"engine" / &"electrical"); fouled_prop "random" (Cruise: wraps
## while motoring in gear). A dragging anchor needs the boat anchored. Ignored when already active.
func start(kind: StringName, params: Dictionary = {}) -> void:
	if not kind in KINDS or active.has(kind):
		return
	var st: Dictionary = {}
	match kind:
		&"taking_on_water":
			st = _start_water(params)
		&"steering_failure":
			st = _start_steering(params)
		&"fouled_prop":
			st = _start_fouled(params)
		&"engine_failure":
			st = _start_engine()
		&"rigging_failure":
			st = _start_rigging()
		&"dragging_anchor":
			st = _start_drag()
		&"fire":
			st = _start_fire(params)
	if st.is_empty():
		return
	active[kind] = st
	if Game.mode != &"learn" and kind in CRUISE_KINDS:
		broken[kind] = true
	if bool(st.get("begun", false)):
		_announce(kind)


func _start_water(params: Dictionary) -> Dictionary:
	var sc := StringName(str(params.get("seacock", "")))
	if not sc in LEAK_SEACOCKS:
		sc = LEAK_SEACOCKS[rng.randi_range(0, LEAK_SEACOCKS.size() - 1)]
	leak_seacock = sc
	return {"seacock": String(sc), "begun": false}


func _start_steering(params: Dictionary) -> Dictionary:
	var p: BoatPhysics = _physics()
	p.rudder_jam_angle = (
		deg_to_rad(float(params["angle_deg"])) if params.has("angle_deg") else p.rudder
	)
	p.rudder = p.rudder_jam_angle
	p.rudder_jammed = true
	_msg("MSG_EMERG_STEERING", &"alarm")
	return {"begun": true}


func _start_fouled(params: Dictionary) -> Dictionary:
	var wrap_after: float = -1.0
	if bool(params.get("random", false)):
		wrap_after = rng.randf_range(cfg.fouled_gear_min_s, cfg.fouled_gear_max_s)
	return {
		"phase": "armed",
		"begun": false,
		"astern_s": 0.0,
		"gear_s": 0.0,
		"wrap_after_s": wrap_after,
		"run_s": 0.0,
		"x": 0.0,
		"z": 0.0,
	}


func _start_engine() -> Dictionary:
	var m: Motor = _motor()
	m.failed = true
	if m.state != Motor.State.OFF:
		m.stop_now("MSG_EMERG_ENGINE")
	else:
		_msg("MSG_EMERG_ENGINE", &"alarm")
	return {"begun": true}


func _start_rigging() -> Dictionary:
	var p: BoatPhysics = _physics()
	if p.dismasted:
		return {}
	shroud_side = 1 if p.twa >= 0.0 else -1  # the windward shroud parts
	back_s = 0.0
	_msg("MSG_EMERG_SHROUD", &"alarm")
	return {"begun": true, "t": 0.0, "over": false, "tacked": false}


func _start_drag() -> Dictionary:
	var a: Anchor = _anchor()
	if a == null or a.state != Anchor.State.SET:
		return {}
	# The holding falls to drag_holding_factor, and under the load the rode carries now, so the
	# anchor drags in a steady wind too (a boat that backs down slowly, astern drag #10, does not
	# snatch the rode as it did before).
	var full: float = a.holding_force() / maxf(a.holding_scale, 1e-3)
	a.holding_scale = clampf(
		0.5 * a.tension() / maxf(full, 1.0), cfg.drag_holding_min, cfg.drag_holding_factor
	)
	return {"begun": false, "raised": false}


func _start_fire(params: Dictionary) -> Dictionary:
	var v: String = str(params.get("variant", "engine"))
	if v != "electrical":
		v = "engine"
	_msg("MSG_FIRE_ENGINE" if v == "engine" else "MSG_FIRE_ELECTRICAL", &"alarm")
	var st: Dictionary = {
		"variant": v, "begun": true, "burn_s": 0.0, "out": false, "reignite_s": -1.0
	}
	_show_smoke(true)
	return st


# --- tick ---


func tick(dt: float) -> void:
	if dt <= 0.0:
		return
	session_s += dt
	for kind: StringName in active.keys():
		if not active.has(kind):
			continue
		var st: Dictionary = active[kind]
		match kind:
			&"taking_on_water":
				_tick_water(st)
			&"steering_failure":
				if _systems() != null and _systems().tiller == BoatSystems.Tiller.RIGGED:
					_resolve(kind)
			&"fouled_prop":
				_tick_fouled(st, dt)
			&"engine_failure":
				if _anchored() or _docked():
					_resolve(kind)
			&"rigging_failure":
				_tick_rigging(st, dt)
			&"dragging_anchor":
				_tick_drag(st)
			&"fire":
				_tick_fire(st, dt)
	_tick_faults(dt)
	_roll(dt)


func _tick_water(st: Dictionary) -> void:
	var water: float = hull.water_l if hull != null else 0.0
	var closed: bool = not _seacock_open(StringName(str(st["seacock"])))
	if not bool(st["begun"]) and (water >= cfg.bilge_alarm_l - 1e-6 or closed):
		st["begun"] = true
		_announce(&"taking_on_water")
		if not closed:
			_msg(LEAK_HINTS[StringName(str(st["seacock"]))], &"warning")
	if closed and water < cfg.water_resolved_l:
		_resolve(&"taking_on_water")
	elif hull != null and hull.is_full():
		_fail(&"taking_on_water", &"sinking")


func _tick_fouled(st: Dictionary, dt: float) -> void:
	var m: Motor = _motor()
	var running: bool = m.state == Motor.State.RUNNING
	match str(st["phase"]):
		"armed":
			var full_astern: bool = running and m.lever() <= m.cfg.steps[0] + 1e-6
			st["astern_s"] = float(st["astern_s"]) + dt if full_astern else 0.0
			if running and absf(m.lever()) > 1e-6:
				st["gear_s"] = float(st["gear_s"]) + dt
			var wrap_after: float = float(st["wrap_after_s"])
			if (
				float(st["astern_s"]) >= cfg.fouled_astern_s - 1e-6
				or (wrap_after >= 0.0 and float(st["gear_s"]) >= wrap_after)
			):
				_wrap(st)
		"fouled", "off":
			if running:
				st["run_s"] = float(st["run_s"]) + dt
				if float(st["run_s"]) >= cfg.fouled_damage_s - 1e-6:
					_fail(&"fouled_prop", &"engine_damaged")
					start(&"engine_failure")
					return
			else:
				st["phase"] = "off"
			var from := Vector2(float(st["x"]), float(st["z"]))
			var far: bool = _physics().pos.distance_to(from) >= cfg.fouled_clear_m - 1e-6
			if str(st["phase"]) == "off" and not running and far:
				_resolve(&"fouled_prop")


## The line wraps: no thrust, the engine labours, the stall point is kept.
func _wrap(st: Dictionary) -> void:
	var m: Motor = _motor()
	m.prop_fouled = true
	m.labouring = true
	var p: Vector2 = _physics().pos
	st["phase"] = "fouled"
	st["x"] = p.x
	st["z"] = p.y
	st["run_s"] = 0.0
	st["begun"] = true
	_msg("MSG_EMERG_FOULED", &"alarm")
	_announce(&"fouled_prop")


func _tick_rigging(st: Dictionary, dt: float) -> void:
	if _physics().dismasted:
		active.erase(&"rigging_failure")
		return
	st["t"] = float(st["t"]) + dt
	var windward: bool = _broken_windward()
	if not bool(st["tacked"]) and not windward:
		st["tacked"] = true
	if float(st["t"]) <= cfg.shroud_grace_s + 1e-6:
		if windward and _heel_over():
			st["over"] = true
		if (
			float(st["t"]) >= cfg.shroud_grace_s - 1e-6
			and not bool(st["tacked"])
			and bool(st["over"])
		):
			_dismast()
			return
	var c: BoatControls = _controls()
	var reefed: bool = (c.reef if c != null else _physics().reef) >= 1
	if bool(st["tacked"]) and reefed:
		_resolve(&"rigging_failure")


func _tick_drag(st: Dictionary) -> void:
	var a: Anchor = _anchor()
	if not bool(st["begun"]) and a.dragging:
		st["begun"] = true
		_announce(&"dragging_anchor", "")  # the anchor's own drag alarm is the message
	if not bool(st["raised"]):
		if a.state == Anchor.State.UP or a.state == Anchor.State.RAISING:
			st["raised"] = true
			a.holding_scale = 1.0
		return
	if a.state == Anchor.State.SET and not a.dragging and a.scope() >= cfg.reanchor_scope - 1e-6:
		if not bool(st["begun"]):
			st["begun"] = true
			_announce(&"dragging_anchor", "")
		_resolve(&"dragging_anchor")


func _tick_fire(st: Dictionary, dt: float) -> void:
	if bool(st["out"]):
		var left: float = float(st["reignite_s"])
		if left < 0.0:
			return
		left -= dt
		st["reignite_s"] = left
		if left <= 1e-6:
			st["out"] = false
			st["reignite_s"] = -1.0
			_msg("MSG_FIRE_BACK", &"alarm")
			_show_smoke(true)
		return
	st["burn_s"] = float(st["burn_s"]) + dt
	if _smoke != null:
		_smoke.density = fire_density()
		_smoke.set_wind(_physics().awa, _physics().aws)
	if float(st["burn_s"]) >= cfg.fire_out_of_control_s - 1e-6:
		_show_smoke(false)
		_fail(&"fire", &"fire_out_of_control")


## An extinguisher's discharge ended (BoatSystems): the right class with the source cut puts the
## fire out for good; with the source on it comes back; a wrong class does nothing.
func _on_extinguisher_emptied(kind: StringName) -> void:
	if not fire_burning():
		return
	var st: Dictionary = active[&"fire"]
	var engine: bool = str(st["variant"]) == "engine"
	var right: bool = kind == &"abc" or (engine and kind == &"b")
	if not right:
		_msg("MSG_FIRE_WRONG_CLASS", &"warning")
		return
	var s: BoatSystems = _systems()
	var cut: bool = (not s.fuel_open) if engine else (not s.battery_on)
	st["out"] = true
	_show_smoke(false)
	_msg("MSG_FIRE_OUT", &"info")
	if cut:
		_resolve(&"fire")
	else:
		st["reignite_s"] = cfg.fire_reignite_s


## What stays broken after the first actions: the hose leaks while its seacock is open, the
## parted shroud dismasts on the wrong tack, a jammed wheel jams again with the tiller stowed.
func _tick_faults(dt: float) -> void:
	if hull != null:
		var leaking: bool = leak_seacock != &"" and _seacock_open(leak_seacock)
		hull.extra_leak_lps = cfg.hose_leak_lps if leaking else 0.0
	var p: BoatPhysics = _physics()
	if broken.has(&"steering_failure") and not p.rudder_jammed:
		var s: BoatSystems = _systems()
		if s != null and s.tiller == BoatSystems.Tiller.STOWED:
			p.rudder_jam_angle = p.rudder
			p.rudder_jammed = true
	_tick_shroud(dt)


## After a good tack (or the grace without heeling), the broken side to windward with heel over
## shroud_heel_deg for shroud_back_s dismasts.
func _tick_shroud(dt: float) -> void:
	if shroud_side == 0 or _physics().dismasted:
		back_s = 0.0
		return
	if active.has(&"rigging_failure"):
		var st: Dictionary = active[&"rigging_failure"]
		if not bool(st["tacked"]) and float(st["t"]) <= cfg.shroud_grace_s + 1e-6:
			back_s = 0.0
			return
	if _broken_windward() and _heel_over():
		back_s += dt
		if back_s >= cfg.shroud_back_s - 1e-6:
			_dismast()
	else:
		back_s = 0.0


## The mast goes over the side: no sails (BoatPhysics, BoatControls), RigVisuals drops it,
## Cruise offers the tow (reason dismasted).
func _dismast() -> void:
	var p: BoatPhysics = _physics()
	p.dismasted = true
	p.main_lift_enabled = false
	p.jib_furl = 0.0
	back_s = 0.0
	if tow != null and Game.mode != &"learn":
		tow.dismasted = true
	if active.has(&"rigging_failure"):
		_fail(&"rigging_failure", &"dismasted")
	else:
		_msg(FAIL_KEYS[&"dismasted"], &"alarm")
		failed.emit(&"rigging_failure", "dismasted")
		Events.emergency.emit(&"rigging_failure", &"failed", &"dismasted")


# --- Cruise random breakdowns ---


static func breakdowns_on() -> bool:
	return str(Settings.get_or_default("gameplay", "breakdowns")) == "rare"


func _roll(dt: float) -> void:
	if Game.mode != &"cruise" or not breakdowns_on():
		return
	if session_s < cfg.min_session_s or not can_break():
		return
	if rng.randf() >= dt / maxf(cfg.rare_mean_interval_s, 1.0):
		return
	if not place_ok(_physics().pos):
		return
	var kinds: Array[StringName] = []
	for k: StringName in CRUISE_KINDS:
		if not broken.has(k) and not active.has(k):
			kinds.append(k)
	if kinds.is_empty():
		return
	start(kinds[rng.randi_range(0, kinds.size() - 1)], {"random": true})


## Sailing or motoring by hand or on auto-sail: not docked, anchored, moored, towed, in passage
## mode or an automated sequence, and nothing else going on.
func can_break() -> bool:
	if not active.is_empty() or _docked() or _sequence():
		return false
	var a: Anchor = _anchor()
	if a != null and a.state != Anchor.State.UP:
		return false
	var p: BoatPhysics = _physics()
	var m: Motor = _motor()
	var motoring: bool = m != null and m.state == Motor.State.RUNNING
	return motoring or (not p.dismasted and (p.main_hoist > 0.5 or p.jib_furl > 0.1))


## Docking or casting off, passage mode, a tow, or an automated sequence owns the boat.
func _sequence() -> bool:
	if docking != null and docking.state != DockingSequence.State.NONE:
		return true
	if (passage != null and passage.active) or (tow != null and tow.towing):
		return true
	var c: BoatControls = _controls()
	if c != null and not c.input_enabled:
		return true
	var ap: Autopilot = _autopilot()
	return ap != null and (ap.paused_by_sequence or ap.phase == Autopilot.Phase.ANCHORING)


## Deeper than min_depth_m and no land within min_land_m.
func place_ok(p: Vector2) -> bool:
	if Seabed.depth(p) <= cfg.min_depth_m:
		return false
	if Seabed.is_land(p):
		return false
	for r: int in range(1, LAND_RINGS + 1):
		var rad: float = cfg.min_land_m * float(r) / float(LAND_RINGS)
		for b: int in LAND_BEARINGS:
			var ang: float = TAU * float(b) / float(LAND_BEARINGS)
			if Seabed.is_land(p + rad * Vector2(sin(ang), -cos(ang))):
				return false
	return true


# --- repairs (dock services) ---


func repair_cost() -> int:
	var total: int = 0
	for k: Variant in broken:
		total += int(cfg.repair_costs.get(StringName(str(k)), 0))
	return total


## Fixes every breakdown: hose, steering, propeller, engine and rig (the mast back).
func repair_all() -> void:
	var p: BoatPhysics = _physics()
	var m: Motor = _motor()
	if broken.has(&"steering_failure"):
		p.rudder_jammed = false
	if broken.has(&"fouled_prop") or broken.has(&"engine_failure"):
		m.prop_fouled = false
		m.failed = false
		m.labouring = false
	if broken.has(&"rigging_failure"):
		p.dismasted = false
		shroud_side = 0
		back_s = 0.0
		if tow != null:
			tow.dismasted = false
	if broken.has(&"taking_on_water"):
		leak_seacock = &""
		if hull != null:
			hull.extra_leak_lps = 0.0
	for k: StringName in CRUISE_KINDS:
		active.erase(k)
	broken.clear()


# --- signals and messages ---


func _announce(kind: StringName, key: String = "-") -> void:
	if key == "-":
		key = "MSG_EMERG_WATER" if kind == &"taking_on_water" else ""
	if key != "":
		_msg(key, &"alarm")
	_auto_off()
	started.emit(kind)
	Events.emergency.emit(kind, &"started", &"")


func _resolve(kind: StringName) -> void:
	active.erase(kind)
	Events.message.emit(tr("MSG_EMERG_RESOLVED") % tr("EMERG_" + String(kind).to_upper()), &"info")
	resolved.emit(kind)
	Events.emergency.emit(kind, &"resolved", &"")


func _fail(kind: StringName, reason: StringName) -> void:
	active.erase(kind)
	_msg(FAIL_KEYS.get(reason, "MSG_EMERG_FAILED"), &"alarm")
	failed.emit(kind, String(reason))
	Events.emergency.emit(kind, &"failed", reason)


## Auto-sail does not fix emergencies: the alarm hands the boat back to the player.
func _auto_off() -> void:
	var ap: Autopilot = _autopilot()
	if ap == null or not ap.enabled:
		return
	ap._set_enabled(false)  # as MobPractice: Autopilot.toggle would say plain "Auto-sail off"
	ap.assist_helm = false
	ap.assist_trim = false
	ap.assist_reef = false
	_msg("MSG_AUTO_OFF_EMERGENCY", &"info")


func _msg(key: String, kind: StringName) -> void:
	Events.message.emit(tr(key), kind)


# --- smoke ---


func _show_smoke(on: bool) -> void:
	var b: Node3D = boat as Node3D
	if on and _smoke == null and b != null:
		_smoke = SMOKE_SCENE.instantiate() as FireSmoke
		_smoke.position = BoatTypes.of(b).hatch  # the forehatch (#110)
		b.add_child(_smoke)
	if _smoke != null:
		_smoke.emitting = on
		_smoke.density = fire_density()


func smoke() -> FireSmoke:
	return _smoke


# --- the boat ---


func _physics() -> BoatPhysics:
	return boat.get(&"physics") as BoatPhysics


func _controls() -> BoatControls:
	return boat.get(&"controls") as BoatControls


func _motor() -> Motor:
	return boat.get(&"motor") as Motor


func _anchor() -> Anchor:
	return boat.get(&"anchor") as Anchor


func _systems() -> BoatSystems:
	return boat.get(&"systems") as BoatSystems if boat != null else null


func _autopilot() -> Autopilot:
	return boat.get(&"autopilot") as Autopilot


func _seacock_open(id: StringName) -> bool:
	var s: BoatSystems = _systems()
	return s == null or bool(s.seacocks.get(id, true))


func _anchored() -> bool:
	var a: Anchor = _anchor()
	return a != null and a.state == Anchor.State.SET and not a.dragging


func _docked() -> bool:
	if docking != null and docking.is_docked():
		return true
	return manual_docking != null and manual_docking.state == ManualDocking.State.SECURED


## The broken shroud is on the windward side (the wind from its side).
func _broken_windward() -> bool:
	var twa: float = _physics().twa
	return shroud_side != 0 and signf(twa) == float(shroud_side)


func _heel_over() -> bool:
	return absf(rad_to_deg(_physics().heel)) > cfg.shroud_heel_deg


# --- save ---


func to_dict() -> Dictionary:
	var act: Dictionary = {}
	for k: Variant in active:
		act[String(k)] = (active[k] as Dictionary).duplicate(true)
	var br: Array[String] = []
	for k: Variant in broken:
		br.append(String(k))
	return {
		"active": act,
		"broken": br,
		"leak_seacock": String(leak_seacock),
		"shroud_side": shroud_side,
		"back_s": back_s,
		"session_s": session_s,
		"rng_seed": str(rng.seed),
		"rng_state": str(rng.state),
	}


func from_dict(d: Dictionary) -> void:
	active.clear()
	var act: Variant = d.get("active", {})
	if act is Dictionary:
		for k: Variant in act as Dictionary:
			var kind := StringName(str(k))
			if kind in KINDS and (act as Dictionary)[k] is Dictionary:
				active[kind] = ((act as Dictionary)[k] as Dictionary).duplicate(true)
	broken.clear()
	var br: Variant = d.get("broken", [])
	if br is Array:
		for k: Variant in br as Array:
			if StringName(str(k)) in CRUISE_KINDS:
				broken[StringName(str(k))] = true
	leak_seacock = StringName(str(d.get("leak_seacock", "")))
	shroud_side = int(d.get("shroud_side", 0))
	back_s = float(d.get("back_s", 0.0))
	session_s = float(d.get("session_s", 0.0))
	if d.has("rng_seed"):
		rng.seed = str(d["rng_seed"]).to_int()
	if d.has("rng_state"):
		rng.state = str(d["rng_state"]).to_int()
	_show_smoke(fire_burning())
