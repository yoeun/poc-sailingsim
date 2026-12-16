class_name BoatSystems
extends Node
## The boat's systems (#85): battery switch, DC breakers, VHF and its radio check, the
## electric and manual bilge pumps, five seacocks, the fuel shut-off, the emergency tiller and two
## fire extinguishers. Child of PlayerBoat, ticked first in its sim_step (before the motor and the
## physics), so its effects land in the same step: the pump flags on HullState (World sets
## `hull`), the raw-water and fuel stops on the Motor, the tiller's rudder authority on the
## physics. NavLights, the HUD speed box, the depth chart and the shallow alarm read powered().
## The Systems overlay (ui/systems) is its panel; #86's emergencies build on it.
## Every change emits `changed` and Events.systems_changed (what = the switch, breaker or seacock
## id). Numbers come from BoatSystemsConfig (data/boat_systems_config.tres).

signal changed(what: StringName, value: Variant)
## An extinguisher finished its discharge (#86's fire decides the outcome).
signal extinguisher_emptied(kind: StringName)

enum Battery { OFF, ONE, TWO, BOTH }
enum Tiller { STOWED, RIGGING, RIGGED }

const CONFIG_PATH := "res://data/boat_systems_config.tres"
const BREAKERS: Array[StringName] = [
	&"nav_lights", &"steaming_light", &"anchor_light", &"vhf", &"bilge_pump", &"instruments"
]
const SEACOCKS: Array[StringName] = [
	&"head_intake", &"head_outlet", &"galley_sink", &"engine_raw_water", &"cockpit_drains"
]
const EXTINGUISHERS: Array[StringName] = [&"b", &"abc"]
## Where the extinguisher's cloud comes out (boat local: the companionway, forward of the
## cockpit).

var cfg: BoatSystemsConfig
var physics: BoatPhysics
var motor: Motor
var hull: HullState  # World sets it (#81); null = no bilge
var battery: Battery = Battery.BOTH
var breakers: Dictionary = {}  # id → bool; Cruise default all true
var seacocks: Dictionary = {}  # id → true = open; default all open
var fuel_open: bool = true
var electric_pump_auto: bool = true  # pump switch Off / Auto
var vhf_channel: int = 16
var tiller: Tiller = Tiller.STOWED
var tiller_progress_s: float = 0.0
var extinguishers: Dictionary = {&"b": true, &"abc": true}  # true = charged
var battery_on: bool:  # battery != OFF
	get:
		return battery != Battery.OFF
## Held on the overlay's "Manual bilge pump" row (sets HullState.manual_pumping each tick).
var manual_pump_held: bool = false
## The raw-water timer: seconds the engine has run with the raw-water seacock closed.
var overheat_s: float = 0.0
var fuel_lines_s: float = 0.0  # seconds the engine has run with the fuel shut-off closed
## The text key of the harbour that answers the radio check (#11: RegionData.vhf_station_key).
var station_key: String = "VHF_STATION_DEFAULT"
var radio_reply: String = ""  # the last radio check's reply (the overlay shows it)
var radio_pending: bool = false
## Issue #86: returns true while a fire burns (it then handles extinguisher_emptied itself).
var fire_burning: Callable = Callable()

var _radio_t: float = 0.0
var _radio_ch: int = 0
var _discharge: Dictionary = {}  # kind → seconds left
var _tiller_msg_t: float = 0.0
var _cloud: CPUParticles3D


func _init() -> void:
	cfg = load(CONFIG_PATH) as BoatSystemsConfig
	if cfg == null:
		cfg = BoatSystemsConfig.new()
	reset_defaults()


func _ready() -> void:
	if not Events.docked.is_connected(_on_docked):
		Events.docked.connect(_on_docked)


func _exit_tree() -> void:
	if Events.docked.is_connected(_on_docked):
		Events.docked.disconnect(_on_docked)


## A new Cruise game and every Learn lesson: battery Both, every breaker on, every seacock open,
## fuel open, pump Auto, the default channel, tiller stowed, both extinguishers full.
func reset_defaults() -> void:
	battery = Battery.BOTH
	breakers.clear()
	for b: StringName in BREAKERS:
		breakers[b] = true
	seacocks.clear()
	for s: StringName in SEACOCKS:
		seacocks[s] = true
	fuel_open = true
	electric_pump_auto = true
	vhf_channel = cfg.default_channel
	tiller = Tiller.STOWED
	tiller_progress_s = 0.0
	for e: StringName in EXTINGUISHERS:
		extinguishers[e] = true
	_discharge.clear()
	overheat_s = 0.0
	fuel_lines_s = 0.0
	radio_pending = false
	radio_reply = ""
	manual_pump_held = false
	if physics != null:
		physics.rudder_authority = 1.0


## Learn (#89): the defaults, then a lesson's `systems` checker param: any to_dict() keys
## (battery as an int or its name, "breakers" / "seacocks" by id) plus "all_breakers": bool.
func apply_lesson(d: Dictionary) -> void:
	reset_defaults()
	if d.is_empty():
		return
	var o: Dictionary = d.duplicate(true)
	if o.has("all_breakers"):
		for b: StringName in BREAKERS:
			breakers[b] = bool(o["all_breakers"])
		o.erase("all_breakers")
	if o.get("battery") is String:
		o["battery"] = maxi(0, Battery.keys().find(String(o["battery"]).to_upper()))
	from_dict(o)


func powered(breaker: StringName) -> bool:
	return battery_on and bool(breakers.get(breaker, false))


# --- switches ---


func set_battery(b: Battery) -> void:
	if b == battery:
		return
	battery = b
	if b == Battery.OFF and _engine_running():
		_msg("MSG_BATTERY_OFF_RUNNING", &"warning")
	if not powered(&"vhf"):
		_cancel_radio()
	_changed(&"battery", int(b))


func set_breaker(id: StringName, on: bool) -> void:
	if not breakers.has(id) or bool(breakers[id]) == on:
		return
	breakers[id] = on
	if id == &"vhf" and not on:
		_cancel_radio()
	_changed(id, on)


func set_seacock(id: StringName, open: bool) -> void:
	if not seacocks.has(id) or bool(seacocks[id]) == open:
		return
	seacocks[id] = open
	_changed(id, open)


func set_fuel(open: bool) -> void:
	if open == fuel_open:
		return
	fuel_open = open
	_changed(&"fuel", open)


func set_electric_pump(auto: bool) -> void:
	if auto == electric_pump_auto:
		return
	electric_pump_auto = auto
	_changed(&"electric_pump", auto)


func set_vhf_channel(ch: int) -> void:
	if ch == vhf_channel or not ch in cfg.vhf_channels:
		return
	vhf_channel = ch
	_cancel_radio()
	_changed(&"vhf_channel", ch)


## The next (dir +1) or previous (-1) channel the panel offers.
func step_vhf_channel(dir: int) -> void:
	var chs: PackedInt32Array = cfg.vhf_channels
	var i: int = chs.find(vhf_channel)
	set_vhf_channel(chs[clampi(i + dir, 0, chs.size() - 1)] if i >= 0 else chs[0])


## "22A" for 22, the plain number for the others.
static func channel_text(ch: int) -> String:
	return "22A" if ch == 22 else str(ch)


# --- VHF ---


## The radio check: on a working channel the harbour answers after reply_s, on the distress
## channel the reply is the channel rule, anywhere else "No reply" after no_reply_s.
func radio_check() -> void:
	if not powered(&"vhf"):
		_msg("MSG_VHF_NO_POWER", &"warning")
		return
	if radio_pending:
		return
	Cues.play(&"vhf_squelch")
	_radio_ch = vhf_channel
	radio_reply = tr("VHF_CALLING") % channel_text(_radio_ch)
	if _radio_ch == cfg.distress_channel:
		_radio_answer(false, tr("VHF_REPLY_16"))
		return
	radio_pending = true
	_radio_t = 0.0
	changed.emit(&"radio_reply", radio_reply)


func _radio_tick(dt: float) -> void:
	if not radio_pending:
		return
	_radio_t += dt
	if _radio_ch in cfg.answer_channels:
		if _radio_t >= cfg.reply_s - 1e-6:
			_radio_answer(true, tr("VHF_REPLY_OK") % tr(station_key))
	elif _radio_t >= cfg.no_reply_s - 1e-6:
		_radio_answer(false, tr("VHF_NO_REPLY"))


func _radio_answer(answered: bool, text: String) -> void:
	radio_pending = false
	radio_reply = text
	Cues.play(&"vhf_squelch")
	Events.message.emit(text, &"info")
	changed.emit(&"radio_reply", text)
	Events.radio_check.emit(_radio_ch, answered)


func _cancel_radio() -> void:
	if radio_pending:
		radio_pending = false
		radio_reply = ""
		changed.emit(&"radio_reply", radio_reply)


# --- steering ---


## STOWED → RIGGING (tiller_rig_s) → RIGGED; RIGGED → STOWED at once (refused while the wheel
## steering is jammed). Also the command wheel's "Rig emergency tiller" (#84).
func rig_emergency_tiller() -> void:
	match tiller:
		Tiller.STOWED:
			tiller = Tiller.RIGGING
			tiller_progress_s = 0.0
			_tiller_msg_t = 0.0
			_tiller_msg()
			_changed(&"tiller", int(tiller))
		Tiller.RIGGED:
			if physics != null and physics.rudder_jammed:
				_msg("MSG_TILLER_WHEEL_BROKEN", &"warning")
				return
			tiller = Tiller.STOWED
			tiller_progress_s = 0.0
			if physics != null:
				physics.rudder_authority = 1.0
			_msg("MSG_TILLER_STOWED", &"info")
			_changed(&"tiller", int(tiller))


func tiller_left_s() -> float:
	return maxf(0.0, cfg.tiller_rig_s - tiller_progress_s)


func _tiller_tick(dt: float) -> void:
	if tiller != Tiller.RIGGING:
		return
	tiller_progress_s += dt
	if tiller_progress_s >= cfg.tiller_rig_s - 1e-6:
		tiller_progress_s = cfg.tiller_rig_s
		tiller = Tiller.RIGGED
		_apply_tiller()
		_msg("MSG_TILLER_RIGGED", &"info")
		_changed(&"tiller", int(tiller))
		return
	_tiller_msg_t += dt
	if _tiller_msg_t >= cfg.tiller_msg_every_s - 1e-6:
		_tiller_msg_t = 0.0
		_tiller_msg()


func _tiller_msg() -> void:
	Events.message.emit(tr("MSG_TILLER_RIGGING") % ceili(tiller_left_s() - 1e-6), &"info")


## RIGGED: the tiller's authority, and a jammed wheel no longer holds the rudder.
func _apply_tiller() -> void:
	if physics == null:
		return
	if tiller == Tiller.RIGGED:
		physics.rudder_authority = cfg.tiller_authority
		physics.rudder_jammed = false
	else:
		physics.rudder_authority = 1.0


# --- extinguishers ---


## Uses an extinguisher (&"b" / &"abc", or the command wheel's &"extinguisher_b" /
## &"extinguisher_abc"): a discharge of extinguisher_s, then empty. False when it is empty.
func use_extinguisher(kind: StringName) -> bool:
	var k := StringName(String(kind).trim_prefix("extinguisher_"))
	if not extinguishers.has(k):
		return false
	if not bool(extinguishers[k]) or _discharge.has(k):
		_msg("MSG_EXTINGUISHER_EMPTY", &"warning")
		return false
	_discharge[k] = cfg.extinguisher_s
	_show_cloud()
	Events.systems_changed.emit(StringName("extinguisher_" + String(k) + "_use"), true)
	return true


func discharging(kind: StringName) -> bool:
	return _discharge.has(kind)


func _extinguisher_tick(dt: float) -> void:
	for k: StringName in _discharge.keys():
		var left: float = float(_discharge[k]) - dt
		if left > 1e-6:
			_discharge[k] = left
			continue
		_discharge.erase(k)
		extinguishers[k] = false
		var fire: bool = fire_burning.is_valid() and bool(fire_burning.call())
		if not fire:
			_msg("MSG_EXTINGUISHER_DISCHARGED", &"info")
		_changed(StringName("extinguisher_" + String(k)), false)
		extinguisher_emptied.emit(k)
	if _cloud != null and _discharge.is_empty():
		_cloud.emitting = false


## Empty extinguishers are recharged free whenever the boat is docked in Cruise.
func _on_docked(_dock_id: StringName) -> void:
	if Game.mode == &"learn":
		return
	for k: StringName in EXTINGUISHERS:
		if not bool(extinguishers[k]) and not _discharge.has(k):
			extinguishers[k] = true
			_changed(StringName("extinguisher_" + String(k)), true)


# --- tick ---


func tick(dt: float) -> void:
	if dt <= 0.0:
		return
	_engine_tick(dt)
	_pump_tick()
	_radio_tick(dt)
	_tiller_tick(dt)
	_extinguisher_tick(dt)


## The raw-water seacock and the fuel shut-off while the engine runs.
func _engine_tick(dt: float) -> void:
	if not _engine_running():
		overheat_s = 0.0
		fuel_lines_s = 0.0
		return
	if bool(seacocks[&"engine_raw_water"]):
		overheat_s = 0.0
	else:
		var before: float = overheat_s
		overheat_s += dt
		if before < cfg.overheat_warn_s - 1e-6 and overheat_s >= cfg.overheat_warn_s - 1e-6:
			_msg("MSG_ENGINE_OVERHEATING", &"warning")
		if overheat_s >= cfg.overheat_stop_s - 1e-6:
			overheat_s = 0.0
			motor.stop_now("MSG_ENGINE_OVERHEATED")
			return
	if fuel_open:
		fuel_lines_s = 0.0
	else:
		fuel_lines_s += dt
		if fuel_lines_s >= cfg.fuel_lines_s - 1e-6:
			fuel_lines_s = 0.0
			motor.stop_now("MSG_ENGINE_FUEL_STOPPED")


func _pump_tick() -> void:
	if hull == null:
		return
	hull.electric_pump_on = (
		electric_pump_auto and powered(&"bilge_pump") and hull.water_l > cfg.pump_min_water_l
	)
	hull.manual_pumping = manual_pump_held


func _engine_running() -> bool:
	return motor != null and motor.state == Motor.State.RUNNING


func _changed(what: StringName, value: Variant) -> void:
	changed.emit(what, value)
	Events.systems_changed.emit(what, value)


func _msg(key: String, kind: StringName) -> void:
	Events.message.emit(tr(key), kind)


## The white cloud from the companionway (made on first use, on the boat).
func _show_cloud() -> void:
	var p: Node3D = get_parent() as Node3D
	if _cloud == null and p != null:
		_cloud = _make_cloud()
		p.add_child(_cloud)
	if _cloud != null:
		_cloud.emitting = true


func _make_cloud() -> CPUParticles3D:
	var c := CPUParticles3D.new()
	c.name = "ExtinguisherCloud"
	c.emitting = false
	c.amount = 48
	c.lifetime = 1.6
	c.position = BoatTypes.of_physics(physics).companionway  # #110
	c.direction = Vector3(0.0, 1.0, 0.0)
	c.spread = 35.0
	c.initial_velocity_min = 0.6
	c.initial_velocity_max = 1.4
	c.gravity = Vector3(0.0, 0.3, 0.0)
	c.scale_amount_min = 0.5
	c.scale_amount_max = 1.2
	var m := SphereMesh.new()
	m.radius = 0.25
	m.height = 0.5
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material = mat
	c.mesh = m
	return c


# --- save ---


func to_dict() -> Dictionary:
	var ext: Dictionary = {}
	for k: StringName in EXTINGUISHERS:
		ext[String(k)] = bool(extinguishers[k]) and not _discharge.has(k)
	return {
		"battery": int(battery),
		"breakers": _str_keys(breakers),
		"seacocks": _str_keys(seacocks),
		"fuel_open": fuel_open,
		"electric_pump_auto": electric_pump_auto,
		"vhf_channel": vhf_channel,
		"tiller": int(tiller),
		"tiller_progress_s": tiller_progress_s,
		"extinguishers": ext,
		"overheat_s": overheat_s,
		"fuel_lines_s": fuel_lines_s,
		"rudder_jammed": physics.rudder_jammed if physics != null else false,
		"rudder_jam_angle": physics.rudder_jam_angle if physics != null else 0.0,
	}


func from_dict(d: Dictionary) -> void:
	battery = clampi(int(d.get("battery", battery)), 0, Battery.BOTH) as Battery
	_merge(breakers, d.get("breakers", {}))
	_merge(seacocks, d.get("seacocks", {}))
	_merge(extinguishers, d.get("extinguishers", {}))
	fuel_open = bool(d.get("fuel_open", fuel_open))
	electric_pump_auto = bool(d.get("electric_pump_auto", electric_pump_auto))
	vhf_channel = int(d.get("vhf_channel", vhf_channel))
	tiller = clampi(int(d.get("tiller", tiller)), 0, Tiller.RIGGED) as Tiller
	tiller_progress_s = float(d.get("tiller_progress_s", tiller_progress_s))
	overheat_s = float(d.get("overheat_s", overheat_s))
	fuel_lines_s = float(d.get("fuel_lines_s", fuel_lines_s))
	_discharge.clear()
	radio_pending = false
	radio_reply = ""
	if physics != null:
		physics.rudder_jammed = bool(d.get("rudder_jammed", physics.rudder_jammed))
		physics.rudder_jam_angle = float(d.get("rudder_jam_angle", physics.rudder_jam_angle))
	_apply_tiller()
	if tiller == Tiller.RIGGED and physics != null:
		physics.rudder_jammed = false


static func _str_keys(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: Variant in src:
		out[String(k)] = src[k]
	return out


## Copies the known ids of from (String or StringName keys) into to.
static func _merge(to: Dictionary, from: Variant) -> void:
	if not from is Dictionary:
		return
	for k: Variant in from as Dictionary:
		var id := StringName(str(k))
		if to.has(id):
			to[id] = bool((from as Dictionary)[k])
