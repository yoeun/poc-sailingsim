class_name HeavyWeather
extends Node
## Heavy weather (ticket 41): the storm jib (the genoa rolled to 25% or less), the overpowered
## and knockdown warnings while hand sailing, the squall-reef and heave-to (ticket 34) logbook
## checkers (Cruise), and auto-sail's run for shelter in a hurricane. Child of World;
## World._inner_step calls tick after the boat and the tow. The hurricane's warning, banner
## and free tow are tickets 13, 40 and 56 (ShelterBanner, Tow); auto-sail's storm jib is
## boat/auto_heavy.gd.

signal overpowered(active: bool)

const CONFIG_PATH := "res://data/heavy_weather_config.tres"
## Spec section 25 (decided): a jib furled to 0 < f <= 0.25 is a storm jib. The tolerance lets
## auto-sail's furl driver, which stops a hair past its 0.25 target, count.
const STORM_JIB_MAX_FURL: float = 0.25
const FURL_TOL: float = 1e-3
const HURRICANE: StringName = &"hurricane"

var cfg: HeavyWeatherConfig
var physics: BoatPhysics
var controls: BoatControls
var autopilot: Autopilot  # null = always hand sailing
var tow: Tow  # nearest dock, its name, docked and towing state
var weather: Weather
var squall_reef := SquallReefChecker.new()  # Cruise only (ticket 42's Logbook takes it over)
var heave_to: HoveToChecker  # ticket 34, Cruise only, made on first use (as squall_reef)

var _over_t: float = 0.0  # s the heel has stayed over overpowered_heel_deg
var _since_warn: float = INF  # s since the last "Overpowered" warning
var _active: bool = false
var _knock_shown: bool = false
var _shelter_given: bool = false  # the shelter run was set for this hurricane
var _auto_was_on: bool = false


func _init() -> void:
	name = "HeavyWeather"
	cfg = load(CONFIG_PATH) as HeavyWeatherConfig
	if cfg == null:
		cfg = HeavyWeatherConfig.new()


## Whether a jib furled to `furl` is a storm jib.
static func is_storm_jib(furl: float) -> bool:
	return furl > 0.0 and furl <= STORM_JIB_MAX_FURL + FURL_TOL


func storm_jib() -> bool:
	return physics != null and is_storm_jib(physics.jib_furl)


## The player trims the main: auto-sail off, its trim assist off, or the main a hand task.
func hand_sailing() -> bool:
	var ap: Autopilot = autopilot
	return ap == null or not ap.enabled or not ap.assist_trim or ap.is_hand(&"main")


## Reefing is the player's task now.
func hand_reefing() -> bool:
	var ap: Autopilot = autopilot
	return ap == null or not ap.enabled or not ap.assist_reef or ap.is_hand(&"reef")


func tick(dt: float) -> void:
	if physics == null or dt <= 0.0:
		return
	_tick_heel(dt)
	if Game.mode == &"cruise":
		squall_reef.tick(Squalls.main, physics.pos, controls, hand_reefing())
		_tick_heave_to(dt)
	_tick_shelter()


## Hove to by hand for 2 min ticks the logbook's "heave_to" (HoveToChecker, mode logbook).
func _tick_heave_to(dt: float) -> void:
	if heave_to == null:
		heave_to = HoveToChecker.new()
		heave_to.controls = controls
		heave_to.physics = physics
		heave_to.autopilot = autopilot
		heave_to.setup(null, {}, &"logbook")
	heave_to.tick(null, dt)


## "Overpowered: ease the main or reef" after overpowered_s over overpowered_heel_deg (at most
## every overpowered_repeat_s); "Knockdown risk!" once each time the heel passes the knockdown
## line. Hand sailing only: auto-sail eases and reefs by itself.
func _tick_heel(dt: float) -> void:
	_since_warn += dt
	var heel_deg: float = absf(rad_to_deg(physics.heel))
	var hand: bool = hand_sailing() and not physics.sleeping
	var over: bool = hand and heel_deg > cfg.overpowered_heel_deg
	_over_t = _over_t + dt if over else 0.0
	var active: bool = _over_t >= cfg.overpowered_s - 1e-6
	if active and _since_warn >= cfg.overpowered_repeat_s:
		_since_warn = 0.0
		Events.message.emit(tr("MSG_OVERPOWERED"), &"warning")
	if active != _active:
		_active = active
		overpowered.emit(active)
	if hand and heel_deg > cfg.knockdown_risk_heel_deg:
		if not _knock_shown:
			_knock_shown = true
			Events.message.emit(tr("MSG_KNOCKDOWN_RISK"), &"alarm")
	elif heel_deg < cfg.overpowered_heel_deg:
		_knock_shown = false


## Auto-sail in Hurricane conditions while not docked or towed: heads for the nearest dock
## (once per hurricane, and again when auto-sail is switched back on). A dock destination the
## player chose is kept: any harbour is shelter.
func _tick_shelter() -> void:
	var ap: Autopilot = autopilot
	var on: bool = ap != null and ap.enabled
	var just_on: bool = on and not _auto_was_on
	_auto_was_on = on
	var storm: bool = weather != null and weather.target != null and weather.target.id == HURRICANE
	if not storm:
		_shelter_given = false
		return
	if not on or (_shelter_given and not just_on) or Game.mode != &"cruise" or tow == null:
		return
	if tow.is_docked() or tow.towing:
		return
	_shelter_given = true
	if ap.destination_kind == &"dock":
		return
	var dock: DockData = tow.nearest_dock()
	if dock == null:
		return
	var b: Vector3 = tow.berth_of(dock)
	ap.set_destination(FullChart.dock_target(dock.id, Vector2(b.x, b.y)), &"dock", dock.id)
	Events.message.emit(tr("MSG_AUTO_SHELTER") % tow.dock_name(dock), &"warning")
