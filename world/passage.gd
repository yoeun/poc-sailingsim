class_name Passage
extends Node
## Passage mode (#80): with the full chart open in Cruise and a destination set, X hands
## the leg to auto-sail and fast-forwards it. World.sim_step then runs its ordinary 1/60 s inner
## step Clock.passage_factor times a frame (×2, ×4, ×8 or ×16): the exact simulation of ×1, more
## of it per real second. The 3D view is hidden (the viewport's disable_3d, the boat's visual
## heave and pitch filters off, the birds away) and the chart is the passage screen: the boat,
## its track, the course and wind lines, the factor chip top centre (right of the objective
## pill, clear of the event bar under it) and the HUD's clock and
## objective pills. check_step() runs after every inner step and stops the passage at the exact
## sim moment something needs the skipper: arrival within 0.2 nm, shoal water ahead, ice ahead
## (#18), a squall ahead, rough weather, an alarm, auto-sail off. B or View (closing the chart)
## cancels. On stop the factor is 1 again, the 3D view and the HUD come back and a message says why.
## SaveRules refuses to save while `active`; AudioDirector keeps only Ambience (set_passage).

signal started(factor: int)
## &"arrived", &"shoal", &"ice", &"squall", &"weather", &"alarm", &"cancel", &"autosail_off"
signal stopped(reason: StringName)

const NM_M: float = 1852.0
const ARRIVE_M: float = 0.2 * NM_M  # stop (and refuse a start) this close to the destination
const START_DEPTH_M: float = 10.0  # no start with water under this within passage_stop_shoal_m
const START_GRID_M: float = 25.0
const SHOAL_DEPTH_M: float = 5.0  # stop for water under this ahead (spec I5)
const SHOAL_STEP_M: float = 25.0
const SHOAL_HALF_W_M: float = 100.0  # the corridor is 200 m wide: centre and +-100 m lines
const SHOAL_RECHECK_M: float = 1.0  # the corridor is sampled again once the boat moved this far
const RECENTRE_PX: float = 120.0
const FACTOR_TOP: float = 66.0  # the factor chip's top without an objective pill
const FACTOR_GAP: float = 10.0  # right of the HUD's objective pill (the event bar is under it)
const DEFAULT_FACTOR: int = 8
## The text keys of the stops that only warn (the reason -> the key).
const WARNING_TEXT: Dictionary = {
	&"shoal": "PASSAGE_SHOAL",
	&"ice": "PASSAGE_ICE",
	&"squall": "PASSAGE_SQUALL",
	&"weather": "PASSAGE_WEATHER",
}

var active: bool = false
var factor: int = DEFAULT_FACTOR  # the selected chip; persists between passages in the session
var physics: BoatPhysics
var autopilot: Autopilot
var anchor: Anchor
var docking: DockingSequence
var grounding: Grounding
var weather: Weather
var squalls: Squalls
var shallow_alarm: ShallowAlarm
var traffic: Traffic  # #66: its collision warning stops a passage
var ice: IceField  # #18: the ice field (World sets it; null = no ice, nothing is checked)
var full_chart: FullChart
var audio: AudioDirector
var birds: Birds
var hud: Hud  # the factor chip sits right of its objective pill; null in tests
var last_message: String = ""  # the text of the last start refusal or stop (tests)
var row_chips: PassageChips  # in the chart's chips_row
var top_chip: PassageChips  # top centre while active

var _shoal_at: Vector2 = Vector2.INF  # boat position of the last corridor sample
var _shoal_dir: Vector2 = Vector2.ZERO
var _shoal: bool = false
var _ice_at: Vector2 = Vector2.INF  # the same for the ice zone (#18)
var _ice_dir: Vector2 = Vector2.ZERO
var _ice_version: int = -1
var _ice: bool = false
var _frames: int = 0
var _usec: int = 0


func _ready() -> void:
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)
	if full_chart != null:
		full_chart.closed.connect(_on_chart_closed)
		row_chips = PassageChips.new()
		row_chips.name = "PassageChips"
		row_chips.passage = self
		full_chart.chips_row.add_child(row_chips)
		top_chip = PassageChips.new()
		top_chip.name = "PassageFactor"
		top_chip.top = true
		top_chip.passage = self
		full_chart.root.add_child(top_chip)


func _exit_tree() -> void:
	if active:
		_restore()
	if InputRouter.command.is_connected(_on_command):
		InputRouter.command.disconnect(_on_command)


func _on_command(name: StringName) -> void:
	match name:
		&"passage":
			if full_chart != null and full_chart.is_open and not active:
				start()
		&"passage_factor_up":
			if full_chart != null and full_chart.is_open:
				_step_factor(1)
		&"passage_factor_down":
			if full_chart != null and full_chart.is_open:
				_step_factor(-1)


func _on_chart_closed() -> void:
	if active:
		stop(&"cancel")


func _step_factor(d: int) -> void:
	var sp: Array[int] = Clock.config.passage_speeds
	var i: int = sp.find(factor)
	if i < 0:
		i = sp.find(DEFAULT_FACTOR)
	set_factor(sp[clampi(i + d, 0, sp.size() - 1)])


## One of TimeConfig.passage_speeds; while active it applies from the next frame (sim_step
## reads Clock.passage_factor when its loop starts).
func set_factor(f: int) -> void:
	if not Clock.config.passage_speeds.has(f):
		return
	factor = f
	if active:
		Clock.passage_factor = f


# --- starting ---


## "" if a passage may start now, else the reason shown to the player (the first that fails).
func can_start() -> String:
	for rule: Array in _start_rules():
		if bool((rule[0] as Callable).call()):
			return tr(str(rule[1]))
	return ""


## [refuses: Callable -> bool, text key] in the order the player is told about them.
func _start_rules() -> Array:
	var p: BoatPhysics = physics
	var ap: Autopilot = autopilot
	return [
		[
			func() -> bool: return Game.mode != &"cruise" or not Clock.config.passage_allowed,
			"PASSAGE_NOT_HERE"
		],
		[
			func() -> bool: return ap == null or p == null or ap.destination_kind == &"",
			"PASSAGE_NO_DEST"
		],
		[func() -> bool: return not ap.enabled, "PASSAGE_NO_AUTO"],
		[func() -> bool: return docking != null and docking.is_docked(), "PASSAGE_CAST_OFF"],
		[
			func() -> bool: return anchor != null and anchor.state != Anchor.State.UP,
			"PASSAGE_RAISE_ANCHOR"
		],
		[func() -> bool: return grounding != null and grounding.is_grounded(), "PASSAGE_AGROUND"],
		[func() -> bool: return weather != null and weather.is_stormy(), "PASSAGE_TOO_ROUGH"],
		[func() -> bool: return ice != null and ice.zone.contains(p.pos), "PASSAGE_ICE_START"],  # #18
		[
			func() -> bool: return shallow_near(p.pos, Clock.config.passage_stop_shoal_m),
			"PASSAGE_SHALLOW_NEAR"
		],
		[
			func() -> bool: return p.pos.distance_to(ap.destination) <= ARRIVE_M,
			"PASSAGE_CLOSE_DEST"
		],
		[_sequence_running, "PASSAGE_BUSY"],
	]


## Water under START_DEPTH_M within radius of p (a START_GRID_M grid over the disc).
static func shallow_near(p: Vector2, radius: float) -> bool:
	var n: int = ceili(radius / START_GRID_M)
	for iy: int in range(-n, n + 1):
		for ix: int in range(-n, n + 1):
			var o := Vector2(ix, iy) * START_GRID_M
			if o.length() <= radius + 1e-3 and Seabed.depth(p + o) < START_DEPTH_M:
				return true
	return false


func _sequence_running() -> bool:
	if docking != null and docking.is_busy():
		return true
	if autopilot.phase in [Autopilot.Phase.ANCHORING, Autopilot.Phase.RAISE, Autopilot.Phase.HOIST]:
		return true
	return anchor != null and anchor.state in [Anchor.State.DROPPING, Anchor.State.RAISING]


## X on the chart: starts the passage, or shows why not (info message).
func start() -> void:
	if active:
		return
	var why: String = can_start()
	if why != "":
		_say(why, &"info")
		return
	active = true
	Clock.passage_factor = factor
	_shoal_at = Vector2.INF
	_ice_at = Vector2.INF
	_frames = 0
	_usec = 0
	_set_3d(false)
	if full_chart != null:
		if not full_chart.is_open:
			full_chart.open()
		full_chart.locked = true
		full_chart.center_on(physics.pos)
	if audio != null:
		audio.set_passage(true)
	started.emit(factor)


## Ends the passage: factor 1, the 3D view back, the chart closed, the message for the reason
## (text: the alarm's own text for &"alarm").
func stop(reason: StringName, text: String = "") -> void:
	if not active:
		return
	active = false
	_restore()
	if full_chart != null:
		full_chart.close()  # closed arrives with active false: no second stop
	if Game.debug_build and _frames > 0:
		print(
			(
				"Passage: average sim_step %.2f ms over %d frames"
				% [float(_usec) / float(_frames) / 1000.0, _frames]
			)
		)
	var msg: Array = _stop_message(reason, text)
	_say(str(msg[0]), StringName(msg[1]))
	stopped.emit(reason)


func _stop_message(reason: StringName, text: String) -> Array:
	match reason:
		&"arrived":
			var name: String = NavUtil.place_name(
				autopilot.destination_kind, autopilot.destination_id
			)
			return [tr("PASSAGE_ARRIVED") % name, &"info"]
		&"shoal", &"ice", &"squall", &"weather":
			return [tr(WARNING_TEXT[reason]), &"warning"]
		&"alarm":
			return [tr("PASSAGE_ALARM") % text, &"alarm"]
	return [tr("PASSAGE_STOPPED"), &"info"]


func _restore() -> void:
	Clock.passage_factor = 1
	_set_3d(true)
	if full_chart != null:
		full_chart.locked = false
	if audio != null:
		audio.set_passage(false)


func _set_3d(on: bool) -> void:
	if is_inside_tree():
		get_viewport().disable_3d = not on
	if physics != null:
		physics.visuals = on
	if birds != null:
		birds.set_forced_hidden(not on)


func _say(text: String, kind: StringName) -> void:
	last_message = text
	Events.message.emit(text, kind)


# --- stopping (World.sim_step, after every inner step) ---


func check_step() -> void:
	if not active:
		return
	var reason: StringName = &""
	var alarm: String = ""
	if not autopilot.enabled:
		reason = &"autosail_off"
	elif (
		autopilot.destination_kind == &""
		or physics.pos.distance_to(autopilot.destination) <= ARRIVE_M
	):
		reason = &"arrived"
	else:
		alarm = _alarm_text()
		if alarm != "":
			reason = &"alarm"
		elif weather != null and weather.is_stormy():
			reason = &"weather"
		elif squalls != null and squalls.nearest_ahead(physics.pos, physics.heading) != null:
			reason = &"squall"
		elif _shoal_ahead():
			reason = &"shoal"
		elif _ice_ahead():
			reason = &"ice"
	if reason != &"":
		stop(reason, alarm)


## The text of an alarm that ends the passage, "" for none: GROUNDED, the anchor down or
## dragging, the shallow alarms (#52), #66's collision warning.
func _alarm_text() -> String:
	if grounding != null and grounding.state == Grounding.State.GROUNDED:
		return tr("PASSAGE_ALARM_AGROUND")
	if anchor != null and anchor.dragging:
		return tr("HUD_ANCHOR_DRAGGING")
	if anchor != null and anchor.state != Anchor.State.UP:
		return tr("PASSAGE_ALARM_ANCHOR")
	var t: String = ""
	if shallow_alarm != null and shallow_alarm.under_keel_active:
		t = tr("SHALLOW_UNDER_KEEL") % shallow_alarm.depth_m
	elif shallow_alarm != null and shallow_alarm.ahead_active:
		t = tr("SHALLOW_AHEAD")
	elif traffic != null:  # #66: a collision course with an AI boat
		t = traffic.alarm_text()
	return t


## Water under SHOAL_DEPTH_M within passage_stop_shoal_m ahead along the course to the
## destination, in a 200 m corridor (three lines, every SHOAL_STEP_M). Water inside the arrival
## circle is not looked at: the passage ends there anyway, and every harbour is shallow.
## Sampled again once the boat moved SHOAL_RECHECK_M or the course turned.
func _shoal_ahead() -> bool:
	var p: Vector2 = physics.pos
	var to: Vector2 = autopilot.destination - p
	var dir: Vector2 = to.normalized()
	if p.distance_to(_shoal_at) < SHOAL_RECHECK_M and dir.dot(_shoal_dir) > 0.9999:
		return _shoal
	_shoal_at = p
	_shoal_dir = dir
	_shoal = shoal_in_corridor(
		p, dir, minf(Clock.config.passage_stop_shoal_m, to.length() - ARRIVE_M)
	)
	return _shoal


## #18: the ice zone within the ice field's warn_m ahead along the course to the destination (the
## corridor of _shoal_ahead, with AutoIce's 100 m wide line), or the boat inside the zone. Sampled
## again once the boat moved SHOAL_RECHECK_M, the course turned or the zone was rebuilt. Without an
## ice field (World sets none in the tropics, in Learn or without World.ice) it is never true.
func _ice_ahead() -> bool:
	if ice == null:
		return false
	var p: Vector2 = physics.pos
	if ice.zone.contains(p):
		return true
	var to: Vector2 = autopilot.destination - p
	var dir: Vector2 = to.normalized()
	if (
		p.distance_to(_ice_at) < SHOAL_RECHECK_M
		and dir.dot(_ice_dir) > 0.9999
		and ice.zone.version == _ice_version
	):
		return _ice
	_ice_at = p
	_ice_dir = dir
	_ice_version = ice.zone.version
	var length: float = minf(ice.config.warn_m, to.length() - ARRIVE_M)
	_ice = length > 0.0 and is_finite(ice.zone.first_on_line(p, dir, length, AutoIce.HALF_W_M))
	return _ice


static func shoal_in_corridor(p: Vector2, dir: Vector2, length: float) -> bool:
	var side := Vector2(-dir.y, dir.x)
	var d: float = SHOAL_STEP_M
	while d <= length + 1e-3:
		var c: Vector2 = p + dir * d
		for o: float in [0.0, -SHOAL_HALF_W_M, SHOAL_HALF_W_M]:
			if Seabed.depth(c + side * o) < SHOAL_DEPTH_M:
				return true
		d += SHOAL_STEP_M
	return false


# --- the passage screen ---


## World._physics_process: one frame's sim_step wall time (the debug average on stop).
func frame_done(usec: int) -> void:
	if active:
		_frames += 1
		_usec += usec


func _process(_delta: float) -> void:
	if top_chip != null and full_chart != null:
		var vs: Vector2 = full_chart.root.get_viewport_rect().size
		top_chip.position = Vector2(roundf((vs.x - top_chip.size.x) * 0.5), FACTOR_TOP)
		if hud != null:  # #112: the HUD keeps room for it right of the objective
			hud.objective_side_w = (top_chip.size.x + FACTOR_GAP) if top_chip.visible else 0.0
			if hud.slot_objective.is_visible_in_tree():
				top_chip.position = hud.objective_side_position(
					top_chip.size, FACTOR_GAP, FACTOR_TOP
				)
	if not active or full_chart == null or not full_chart.is_open:
		return
	var view: ChartView = full_chart.chart
	var q: Vector2 = view.world_to_view(physics.pos)
	var r := Rect2(Vector2(0.0, FullChart.TOP_PX), view.size - Vector2(0.0, FullChart.TOP_PX))
	if not r.grow(-RECENTRE_PX).has_point(q):
		full_chart.center_on(physics.pos)
