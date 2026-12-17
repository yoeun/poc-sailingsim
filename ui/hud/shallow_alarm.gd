class_name ShallowAlarm
extends RefCounted
## The two shallow-water alarms (#52, spec section 13 and M4). Three depth rules differ on
## purpose: auto-sail avoids 5 m at 60 m ahead, this HUD alarm is 4 m within 150 m, passage mode
## uses its own rule.
## - Under the keel: depth under the keel below Settings hud/shallow_alarm_m (default 3 m).
## - Ahead: any water shallower than AHEAD_DEPTH_M (charted depth plus the tide now) within
##   AHEAD_RANGE_M along the course over ground (the heading under 0.5 m/s), on three lines.
## Each fires its event message once when it becomes true and re-arms only after its condition
## has been false for REARM_S. Both are silent while the anchor is SET and while docked.
## World ticks it 4 times a second; the depth chart shows depth_m and the two states.

signal changed(kind: StringName, active: bool)  # &"under_keel", &"ahead"

const TICK_S: float = 0.25  # World calls tick() every 15 physics ticks
const SETTING_SECTION := "hud"
const SETTING_KEY := "shallow_alarm_m"
const DEFAULT_ALARM_M: float = 3.0
const AHEAD_DEPTH_M: float = 4.0
const AHEAD_STEP_M: float = 10.0
const AHEAD_RANGE_M: float = 150.0
const AHEAD_SIDE_M: float = 15.0
const COG_MIN_SOG: float = 0.5
const REARM_S: float = 3.0

var under_keel_active: bool = false
var ahead_active: bool = false
var depth_m: float = NAN  # depth under the keel at the last tick
var anchor: Anchor  # silent while SET; null = never anchored
var docked: bool = false  # silent while docked (#55 sends Events.docked / cast_off)
var instruments_on: bool = true  # #85: silent with the instruments breaker off

var _armed: Dictionary = {&"under_keel": true, &"ahead": true}
var _false_s: Dictionary = {&"under_keel": 0.0, &"ahead": 0.0}


func _init() -> void:
	Events.docked.connect(_on_docked)
	Events.cast_off.connect(_on_cast_off)


func _on_docked(_id: StringName) -> void:
	docked = true


func _on_cast_off() -> void:
	docked = false


## Depth under the keel: still-water depth at the current tide minus the draft (waves ignored).
func depth_under_keel(physics: BoatPhysics) -> float:
	return Seabed.depth(physics.pos) - physics.cfg.draft_m


func tick(physics: BoatPhysics) -> void:
	if physics == null:
		return
	depth_m = depth_under_keel(physics)
	var silent: bool = (
		docked or not instruments_on or (anchor != null and anchor.state == Anchor.State.SET)
	)
	var limit: float = float(Settings.get_value(SETTING_SECTION, SETTING_KEY, DEFAULT_ALARM_M))
	var keel: bool = not silent and depth_m < limit
	var ahead: bool = not silent and shallow_ahead(physics)
	_update(&"under_keel", keel, tr_msg("SHALLOW_UNDER_KEEL") % depth_m, &"alarm")
	_update(&"ahead", ahead, tr_msg("SHALLOW_AHEAD"), &"warning")


## True when water shallower than AHEAD_DEPTH_M lies within AHEAD_RANGE_M ahead.
static func shallow_ahead(physics: BoatPhysics) -> bool:
	var dir: Vector2 = physics.forward()
	var vel: Vector2 = physics.world_velocity()
	if vel.length() >= COG_MIN_SOG:
		dir = vel.normalized()
	var side := Vector2(-dir.y, dir.x)
	var d: float = AHEAD_STEP_M
	var reach: float = AHEAD_RANGE_M * maxf(physics.boost, 1.0)  # #135: the same warning time
	while d <= reach + 1e-3:
		var c: Vector2 = physics.pos + dir * d
		for o: float in [0.0, -AHEAD_SIDE_M, AHEAD_SIDE_M]:
			if Seabed.depth(c + side * o) < AHEAD_DEPTH_M:
				return true
		d += AHEAD_STEP_M
	return false


func _update(kind: StringName, on: bool, msg: String, msg_kind: StringName) -> void:
	var was: bool = under_keel_active if kind == &"under_keel" else ahead_active
	if on:
		_false_s[kind] = 0.0
		if _armed[kind]:
			_armed[kind] = false
			Events.message.emit(msg, msg_kind)
	else:
		_false_s[kind] = float(_false_s[kind]) + TICK_S
		if float(_false_s[kind]) >= REARM_S - 1e-6:
			_armed[kind] = true
	if kind == &"under_keel":
		under_keel_active = on
	else:
		ahead_active = on
	if was != on:
		changed.emit(kind, on)


static func tr_msg(key: String) -> String:
	return TranslationServer.translate(key)
