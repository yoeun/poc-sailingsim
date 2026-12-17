class_name StopReasons
extends RefCounted
## The shared "the skipper is needed" rules (#16): passage mode (#80) stops for passage_reason(),
## time warp drops to ×1 for warp_reason() (passage_reason() plus the warp-only reasons). Moved
## out of Passage unchanged. A null source never stops anything.

const SHOAL_DEPTH_M: float = 5.0  # stop for water under this ahead (spec I5)
const SHOAL_STEP_M: float = 25.0
const SHOAL_HALF_W_M: float = 100.0  # the corridor is 200 m wide: centre and +-100 m lines
const SHOAL_RECHECK_M: float = 1.0  # the corridor is sampled again once the boat moved this far
const ARRIVE_M: float = 0.2 * 1852.0  # the arrival circle the corridor stops at (Passage's)

var physics: BoatPhysics
var autopilot: Autopilot
var anchor: Anchor
var docking: DockingSequence
var grounding: Grounding
var weather: Weather
var squalls: Squalls
var shallow_alarm: ShallowAlarm
var traffic: Traffic
var ice: IceField  # #18: null = no ice field, nothing is checked
var fog: FogOverlay
var emergencies: Emergencies
var hull_state: HullState
var tow: Tow
var mob: MobPractice

var _shoal_at: Vector2 = Vector2.INF  # boat position of the last corridor sample
var _shoal_dir: Vector2 = Vector2.ZERO
var _shoal: bool = false
var _shoal_depth: float = SHOAL_DEPTH_M
var _ice_at: Vector2 = Vector2.INF  # the same for the ice zone (#18)
var _ice_dir: Vector2 = Vector2.ZERO
var _ice_version: int = -1
var _ice: bool = false


## Forget the cached corridor (a passage or warp starts).
func reset_cache() -> void:
	_shoal_at = Vector2.INF
	_ice_at = Vector2.INF


## The text of an alarm that ends a passage, "" for none: GROUNDED, the anchor down or
## dragging, the shallow alarms (#52), #66's collision warning.
func alarm_text() -> String:
	if grounding != null and grounding.state == Grounding.State.GROUNDED:
		return TranslationServer.translate("PASSAGE_ALARM_AGROUND")
	if anchor != null and anchor.dragging:
		return TranslationServer.translate("HUD_ANCHOR_DRAGGING")
	if anchor != null and anchor.state != Anchor.State.UP:
		return TranslationServer.translate("PASSAGE_ALARM_ANCHOR")
	var t: String = ""
	if shallow_alarm != null and shallow_alarm.under_keel_active:
		t = TranslationServer.translate("SHALLOW_UNDER_KEEL") % shallow_alarm.depth_m
	elif shallow_alarm != null and shallow_alarm.ahead_active:
		t = TranslationServer.translate("SHALLOW_AHEAD")
	elif traffic != null:  # #66: a collision course with an AI boat
		t = traffic.alarm_text()
	return t


func rough_weather() -> bool:
	return weather != null and weather.is_stormy()


func squall_ahead() -> bool:
	return (
		squalls != null
		and physics != null
		and squalls.nearest_ahead(physics.pos, physics.heading, physics.boost) != null
	)


## Water under SHOAL_DEPTH_M within passage_stop_shoal_m ahead in a 200 m corridor (three
## lines, every SHOAL_STEP_M). With a destination on auto-sail the corridor runs along the
## course to it and stops at the arrival circle (every harbour is shallow); otherwise along the
## boat's heading. Sampled again once the boat moved SHOAL_RECHECK_M or the direction turned.
func shoal_ahead(depth_m: float = SHOAL_DEPTH_M) -> bool:
	if physics == null:
		return false
	var p: Vector2 = physics.pos
	var c: Array = _corridor(Clock.config.passage_stop_shoal_m)
	var dir: Vector2 = c[0]
	var length: float = c[1]
	if (
		p.distance_to(_shoal_at) < SHOAL_RECHECK_M
		and dir.dot(_shoal_dir) > 0.9999
		and depth_m == _shoal_depth
	):
		return _shoal
	_shoal_at = p
	_shoal_dir = dir
	_shoal_depth = depth_m
	_shoal = shoal_in_corridor(p, dir, length, depth_m)
	return _shoal


## The corridor ahead: [direction, length]. Toward the destination (stopping short of the
## arrival circle) when auto-sail has one, else along the heading for `max_m`.
func _corridor(max_m: float) -> Array:
	var p: Vector2 = physics.pos
	max_m *= physics.boost  # #135: as far ahead in time as unboosted
	if autopilot != null and autopilot.enabled and autopilot.destination_kind != &"":
		var to: Vector2 = autopilot.destination - p
		return [to.normalized(), minf(max_m, to.length() - ARRIVE_M)]
	return [Vector2(sin(physics.heading), -cos(physics.heading)), max_m]


## #18: the ice zone within the ice field's warn_m ahead along the corridor (AutoIce's 100 m wide
## line), or the boat inside the zone. Sampled again once the boat moved SHOAL_RECHECK_M, the
## course turned or the zone was rebuilt. Never true without an ice field.
func ice_ahead() -> bool:
	if ice == null or physics == null:
		return false
	var p: Vector2 = physics.pos
	if ice.zone.contains(p):
		return true
	var c: Array = _corridor(ice.config.warn_m)
	var dir: Vector2 = c[0]
	if (
		p.distance_to(_ice_at) < SHOAL_RECHECK_M
		and dir.dot(_ice_dir) > 0.9999
		and ice.zone.version == _ice_version
	):
		return _ice
	_ice_at = p
	_ice_dir = dir
	_ice_version = ice.zone.version
	var length: float = c[1]
	_ice = length > 0.0 and is_finite(ice.zone.first_on_line(p, dir, length, AutoIce.HALF_W_M))
	return _ice


static func shoal_in_corridor(
	p: Vector2, dir: Vector2, length: float, depth_m: float = SHOAL_DEPTH_M
) -> bool:
	var side := Vector2(-dir.y, dir.x)
	var d: float = SHOAL_STEP_M
	while d <= length + 1e-3:
		var c: Vector2 = p + dir * d
		for o: float in [0.0, -SHOAL_HALF_W_M, SHOAL_HALF_W_M]:
			if Seabed.depth(c + side * o) < depth_m:
				return true
		d += SHOAL_STEP_M
	return false


## { reason: StringName, text: String } or {}: passage mode's order (alarm, weather, squall,
## shoal). text is the alarm's own text for &"alarm", else the reason's message.
func passage_reason(shoal_depth_m: float = SHOAL_DEPTH_M) -> Dictionary:
	var alarm: String = alarm_text()
	if alarm != "":
		return {"reason": &"alarm", "text": alarm}
	if rough_weather():
		return _r(&"weather", "PASSAGE_WEATHER")
	if squall_ahead():
		return _r(&"squall", "PASSAGE_SQUALL")
	if shoal_ahead(shoal_depth_m):
		return _r(&"shoal", "PASSAGE_SHOAL")
	if ice_ahead():
		return _r(&"ice", "PASSAGE_ICE")
	return {}


## passage_reason() plus the warp-only reasons (#16 section 5, items 3-6), {} when warp may run.
## One-shot events (messages, emergencies starting, auto-sail switching off) are TimeWarp's.
func warp_reason() -> Dictionary:
	var r: Dictionary = passage_reason(Clock.config.warp_shoal_depth_m)
	if not r.is_empty():
		return r
	for rule: Array in _warp_rules():
		if bool((rule[0] as Callable).call()):
			return _r(rule[1], rule[2])
	return {}


## [holds: Callable -> bool, reason, text key] in order.
func _warp_rules() -> Array:
	return [
		[traffic_near, &"traffic", "WARP_REASON_TRAFFIC"],
		[near_dock, &"dock", "WARP_REASON_DOCK"],
		[
			func() -> bool:
				return (
					(emergencies != null and not emergencies.active.is_empty())
					or (tow != null and tow.towing)
				),
			&"emergency",
			"WARP_REASON_EMERGENCY"
		],
		[func() -> bool: return mob != null and mob.is_running(), &"mob", "WARP_REASON_MOB"],
		[func() -> bool: return fog != null and fog.active, &"fog", "WARP_REASON_FOG"],
		[
			func() -> bool: return InputRouter.is_context_active(InputRouter.Context.SYSTEMS),
			&"systems",
			"WARP_REASON_SYSTEMS"
		],
	]


## An AI boat (not lying at its dock) within TimeConfig.warp_traffic_m that is within
## warp_traffic_cpa_m now or will pass that close; one sailing alongside or opening is not.
func traffic_near() -> bool:
	if traffic == null or physics == null:
		return false
	var lim: float = Clock.config.warp_traffic_m * physics.boost  # #135: the same time ahead
	var close: float = Clock.config.warp_traffic_cpa_m * physics.boost
	var p: Vector2 = physics.pos
	var v: Vector2 = physics.shown_world_velocity()
	for b: AiBoat in traffic.boats():
		if b.state == AiBoat.State.DOCKED:
			continue
		var d: float = b.pos.distance_to(p)
		if d >= lim:
			continue
		if d < close:
			return true
		# A boat sailing alongside or opening is no reason to stop: only one closing to `close`.
		var c: Vector2 = Colregs.cpa(p, v, b.pos, b.vel)
		if c.y >= 0.0 and c.x < close:
			return true
	return false


## Inside a dock zone or a marina basin, a docking prompt showing, a docking sequence running
## or docked (#55).
func near_dock() -> bool:
	if docking == null:
		return false
	if docking.prompt_kind != &"" or docking.is_busy() or docking.is_docked():
		return true
	for z: Node in docking.zones:
		if z is DockZone and (z as DockZone).inside:
			return true
		if z is MarinaGate and (z as MarinaGate).in_basin:
			return true
	return false


static func _r(reason: StringName, key: String) -> Dictionary:
	return {"reason": reason, "text": TranslationServer.translate(key)}
