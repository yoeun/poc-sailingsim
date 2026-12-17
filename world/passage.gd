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
## Issue #16: the stop rules live in StopReasons and the hidden 3D view in FastView (both shared
## with time warp); starting a passage resets warp to ×1, and the chart's D-pad steps warp while
## no passage runs.

signal started(factor: int)
## &"arrived", &"shoal", &"ice", &"squall", &"weather", &"alarm", &"cancel", &"autosail_off"
signal stopped(reason: StringName)

const NM_M: float = 1852.0
const ARRIVE_M: float = 0.2 * NM_M  # stop (and refuse a start) this close to the destination
const START_DEPTH_M: float = 10.0  # no start with water under this within passage_stop_shoal_m
const START_GRID_M: float = 25.0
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
var reasons: StopReasons  # #16: the stop rules (World sets it; made from the fields if null)
var fast_view: FastView  # #16: the hidden 3D view (World sets it; made if null)
var time_warp: TimeWarp  # #16: reset when a passage starts; the chart D-pad steps it otherwise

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
				_step_or_warp(1)
		&"passage_factor_down":
			if full_chart != null and full_chart.is_open:
				_step_or_warp(-1)


func _on_chart_closed() -> void:
	if active:
		stop(&"cancel")


## #16: during a passage the D-pad changes its factor; otherwise it steps time warp.
func _step_or_warp(d: int) -> void:
	if not active and time_warp != null and Game.mode == &"cruise":
		time_warp.step(d)
		return
	_step_factor(d)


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
			func() -> bool: return shallow_near(p.pos, Clock.config.passage_stop_shoal_m * p.boost),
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
	if time_warp != null:
		var lit: int = Clock.warp_factor
		time_warp.reset()
		if Clock.config.passage_speeds.has(lit):
			factor = lit  # #16: X starts at the lit warp chip; from ×1 at the selected one
	active = true
	Clock.passage_factor = factor
	_reasons().reset_cache()
	_frames = 0
	_usec = 0
	_view().update()
	if full_chart != null:
		if not full_chart.is_open:
			full_chart.open()
		full_chart.locked = true
		full_chart.center_on(physics.pos)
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
	_view().update()
	if full_chart != null:
		full_chart.locked = false


## The shared stop rules; a Passage made without a World builds its own from its fields.
func _reasons() -> StopReasons:
	if reasons == null:
		reasons = StopReasons.new()
	reasons.physics = physics
	reasons.autopilot = autopilot
	reasons.anchor = anchor
	reasons.docking = docking
	reasons.grounding = grounding
	reasons.weather = weather
	reasons.squalls = squalls
	reasons.shallow_alarm = shallow_alarm
	reasons.traffic = traffic
	reasons.ice = ice
	return reasons


func _view() -> FastView:
	if fast_view == null:
		fast_view = FastView.new()
		fast_view.host = self
		fast_view.physics = physics
		fast_view.birds = birds
		fast_view.audio = audio
	return fast_view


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
		var r: Dictionary = _reasons().passage_reason()
		if not r.is_empty():
			reason = r["reason"]
			if reason == &"alarm":
				alarm = r["text"]
	if reason != &"":
		stop(reason, alarm)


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
