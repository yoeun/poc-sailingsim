class_name Hud
extends CanvasLayer
## The HUD frame: a left column (panel slot, speed, heel, depth chart slot), a right column
## (Main, Reef and Jib boxes, wind rose, caption), the top strip (compass tape, objective slot,
## mode chip, top-right and gust slots, event messages) and the engine pill at the bottom centre.
## Ticket 13 adds the weather pill (top right) and the "Seek shelter" banner (objective slot).
## Ticket 14 adds the clock pill (top right, left of the weather pill).
## Ticket 21 adds the objective pill (objective slot) and, while the full chart is open
## (chart_open), hides everything but the top strip and the top-right pills.
## Ticket 35 adds the MOB pill (objective slot), which replaces the pill and banners there.
## Ticket 58 adds the alongside prompt (objective slot, Learn): Secure, pick up, cast off.
## Ticket 60: the Systems overlay hides the left column while open (systems_open); with the
## instruments breaker off (BoatSystems) SOG, VMG and the depth read "—".
## Nothing but the top strip and the engine pill enters the middle third of the screen. Boxes
## draw themselves; this script reads settings, refreshes them and lays them out every frame.

const SECTION := "hud"
const TIDE_GAP: float = 4.0  # depth chart to tide widget (ticket 39)
## Hold command -> the box its progress ring sits on.
const HOLD_TARGETS: Dictionary = {
	&"main_hoist_drop": &"main",
	&"furl_hold_start": &"jib",
	&"anchor_hold": &"anchor",
	&"chart_open": &"compass",
	&"systems_overlay": &"mode_chip",
	&"dock_hold": &"docking",
	&"secure": &"alongside",
}
const TOP_STRIP: Array[StringName] = [
	&"compass", &"mode_chip", &"events", &"shelter", &"objective", &"docking", &"alongside", &"mob"
]
## Boxes that stay over the full chart (ticket 21): the top strip and the top-right pills.
const CHART_KEEP: Array[StringName] = [
	&"compass",
	&"mode_chip",
	&"events",
	&"shelter",
	&"objective",
	&"docking",
	&"alongside",
	&"mob",
	&"clock",
	&"weather",
	&"gust",
]
const LOOK_INDICATOR := preload("res://ui/hud/look_indicator.tscn")
const DEPTH_CHART := preload("res://ui/hud/depth_chart.tscn")
const OBJECTIVE_PILL := preload("res://ui/hud/objective_pill.tscn")
const DOCKING_BANNER := preload("res://ui/hud/docking_banner.tscn")
const ALONGSIDE_PROMPT := preload("res://ui/hud/alongside_prompt.tscn")

## Ticket 64: the top of the left column (its panel boxes, else the speed box); the lesson card
## stays above it.
var left_column_top: float = INF
var boat: Node  # PlayerBoat (physics, controls, motor, anchor, autopilot)
var rig: CameraRig  # for boat-up / north-up; null = boat-up
var screen_override: Vector2 = Vector2.ZERO  # tests: lay out for this size
var text_scale: float = 1.0
var show_rose: bool = true
var show_depth_chart: bool = true  # ticket 52: HUD > Depth chart
var show_compass: bool = true
var show_events: bool = true
var trim_bands_on: bool = true
var chart_open: bool = false  # the full chart is open (ticket 21): only the top strip shows
var systems_open: bool = false  # ticket 60: the Systems overlay covers the left column
## Ticket 57: "K3 Getting out of irons" in a Learn lesson (the mode chip shows it); "" otherwise.
var lesson_text: String = ""

var speed_box: SpeedBox
var heel_box: HeelBox
var main_box: SailDialBox
var reef_box: SailDialBox
var jib_box: SailDialBox
var wind_rose: WindRose
var caption: CaptionBox
var compass: CompassTape
var mode_chip: ModeChip
var engine_pill: EnginePill
var captions: Captions  # ticket 26: sound captions above the engine pill
var anchor_panel: AnchorPanel
var event_bar: EventBar
var hold_ring: HoldRing
var look_indicator: LookIndicator
var clock_pill: ClockPill
var weather_pill: WeatherPill
var shelter_banner: ShelterBanner
var gust_pill: GustPill
var depth_chart: DepthChart  # ticket 20, in slot_depth_chart
var tide_widget: TideWidget  # ticket 39, under the depth chart (not in _boxes)
var objective_pill: ObjectivePill  # ticket 21, in slot_objective
var docking_banner: DockingBanner  # ticket 23, in slot_objective
var alongside_prompt: AlongsidePrompt  # ticket 58 (Learn), in slot_objective
var mob_pill: MobPill  # ticket 35, in slot_objective; World sets its source
var docking: DockingSequence  # ticket 23 (World sets it); null = no docking banner
var manual_docking: ManualDocking  # ticket 58 (World sets it in Learn); null = no prompt
## Ticket 20: World's shallow-water alarms and track (the depth chart shows them).
var shallow_alarm: ShallowAlarm:
	set(v):
		shallow_alarm = v
		if depth_chart != null:
			depth_chart.alarm = v
var track: TrackRecorder:
	set(v):
		track = v
		if depth_chart != null:
			depth_chart.track = v

var _boxes: Dictionary = {}  # StringName -> HudBox

# slots later tickets fill (empty Control nodes positioned by the frame)
@onready var slot_objective: Control = $Root/SlotObjective  # under the compass tape (ticket 21)
@onready var slot_top_right: HBoxContainer = $Root/SlotTopRight  # clock, weather (13, 14)
@onready var slot_gust: Control = $Root/SlotGust  # under the top-right pills (ticket 17)
@onready var slot_left_panel: Control = $Root/SlotLeftPanel  # anchor panel, Learn checklist
@onready var slot_depth_chart: Control = $Root/SlotDepthChart  # 200 px (ticket 20)
@onready var slot_lesson_card: Control = $Root/SlotLessonCard  # under the mode chip (ticket 57)
@onready var _root: Control = $Root


func _ready() -> void:
	layer = 10
	speed_box = _add(&"speed", SpeedBox.new())
	heel_box = _add(&"heel", HeelBox.new())
	main_box = _add(&"main", SailDialBox.new())
	main_box.kind = SailDialBox.Kind.MAIN
	reef_box = _add(&"reef", SailDialBox.new())
	reef_box.kind = SailDialBox.Kind.REEF
	jib_box = _add(&"jib", SailDialBox.new())
	jib_box.kind = SailDialBox.Kind.JIB
	wind_rose = _add(&"rose", WindRose.new())
	caption = _add(&"caption", CaptionBox.new())
	compass = _add(&"compass", CompassTape.new())
	mode_chip = _add(&"mode_chip", ModeChip.new())
	engine_pill = _add(&"engine", EnginePill.new())
	event_bar = _add(&"events", EventBar.new())
	anchor_panel = _add(&"anchor", AnchorPanel.new(), slot_left_panel)
	clock_pill = _add(&"clock", ClockPill.new(), slot_top_right)
	weather_pill = _add(&"weather", WeatherPill.new(), slot_top_right)
	objective_pill = _add(
		&"objective", OBJECTIVE_PILL.instantiate() as ObjectivePill, slot_objective
	)
	shelter_banner = _add(&"shelter", ShelterBanner.new(), slot_objective)
	docking_banner = _add(&"docking", DOCKING_BANNER.instantiate() as DockingBanner, slot_objective)
	alongside_prompt = _add(
		&"alongside", ALONGSIDE_PROMPT.instantiate() as AlongsidePrompt, slot_objective
	)
	mob_pill = _add(&"mob", MobPill.new(), slot_objective)
	gust_pill = _add(&"gust", GustPill.new(), slot_gust)
	look_indicator = LOOK_INDICATOR.instantiate() as LookIndicator
	look_indicator.hud = self
	slot_top_right.add_child(look_indicator)
	depth_chart = DEPTH_CHART.instantiate() as DepthChart
	depth_chart.hud = self
	depth_chart.alarm = shallow_alarm
	depth_chart.track = track
	slot_depth_chart.add_child(depth_chart)
	tide_widget = TideWidget.new()
	tide_widget.name = "TideWidget"
	tide_widget.hud = self
	_root.add_child(tide_widget)
	hold_ring = HoldRing.new()
	_root.add_child(hold_ring)
	captions = Captions.new()
	captions.name = "Captions"
	captions.hud = self
	_root.add_child(captions)
	if not InputRouter.hold_progress.is_connected(_on_hold_progress):
		InputRouter.hold_progress.connect(_on_hold_progress)
	if Settings.has_signal(&"changed"):
		Settings.connect(&"changed", _on_settings_changed)
	apply_settings()
	_update()


func _add(n: StringName, box: HudBox, parent: Control = null) -> HudBox:
	box.name = String(n).to_pascal_case()
	box.hud = self
	(parent if parent != null else _root).add_child(box)
	_boxes[n] = box
	return box


func _on_settings_changed(_section: String = "", _key: String = "", _value: Variant = null) -> void:
	apply_settings()


## Reads the `hud` settings section (the screen is ticket 52).
func apply_settings() -> void:
	show_rose = bool(Settings.get_value(SECTION, "wind_rose", true))
	show_depth_chart = bool(Settings.get_value(SECTION, "depth_chart", true))
	show_compass = bool(Settings.get_value(SECTION, "compass_tape", true))
	show_events = bool(Settings.get_value(SECTION, "event_messages", true))
	trim_bands_on = bool(Settings.get_value(SECTION, "trim_bands", true))
	event_bar.enabled = show_events
	if not show_events:
		event_bar.clear()
	set_text_scale(float(Settings.get_value(SECTION, "text_scale", 1.0)))


## 1.0, 1.25 or 1.5: fonts scale, boxes grow, and above 1.0 the Reef box merges into Main.
func set_text_scale(s: float) -> void:
	text_scale = clampf(s, 1.0, 1.5)
	for b: HudBox in _boxes.values():
		b.text_scale = text_scale
	if tide_widget != null:
		tide_widget.text_scale = text_scale
	main_box.merge_reef = text_scale > 1.0
	if is_node_ready():
		_update()


## The rect of a visible box in HUD pixels, or an empty rect when hidden. Names: speed, heel,
## main, reef, jib, rose, caption, compass, mode_chip, engine, anchor, events, depth_chart.
func box_rect(n: StringName) -> Rect2:
	var c: Control = null
	if n == &"depth_chart":
		c = slot_depth_chart
	elif _boxes.has(n):
		c = _boxes[n]
	if c == null or not c.is_visible_in_tree():
		return Rect2()
	return Rect2(c.global_position, c.size)


## Names of the boxes showing now (layout tests).
func visible_boxes() -> Array[StringName]:
	var out: Array[StringName] = []
	for n: StringName in _boxes.keys():
		if box_rect(n).has_area():
			out.append(n)
	out.append(&"depth_chart")
	return out


## True for the boxes allowed inside the middle third (top strip and engine pill).
static func may_enter_middle(n: StringName) -> bool:
	return n == &"engine" or TOP_STRIP.has(n)


# --- data for the boxes ---


func physics() -> BoatPhysics:
	return boat.get(&"physics") as BoatPhysics if boat != null else null


func controls() -> BoatControls:
	return boat.get(&"controls") as BoatControls if boat != null else null


func motor() -> Motor:
	return boat.get(&"motor") as Motor if boat != null else null


func anchor() -> Anchor:
	return boat.get(&"anchor") as Anchor if boat != null else null


func autopilot() -> Autopilot:
	return boat.get(&"autopilot") as Autopilot if boat != null else null


## The boat's heading (the interpolated visual heading when the boat has one).
func heading() -> float:
	var h: Variant = boat.get(&"heading") if boat != null else null
	if h is float:
		return h
	var p: BoatPhysics = physics()
	return p.heading if p != null else 0.0


## Ticket 60: the instruments breaker is powered (true without BoatSystems).
func instruments_on() -> bool:
	var s: BoatSystems = boat.get(&"systems") as BoatSystems if boat != null else null
	return s == null or s.powered(&"instruments")


func learn() -> bool:
	return Game.mode == &"learn"


## Green trim bands: Cruise only, and the Settings switch.
func trim_bands() -> bool:
	return trim_bands_on and not learn()


## Boat-relative displays (boat-up and the first-person helm view).
func boat_up() -> bool:
	return rig == null or rig.view_mode != CameraRig.ViewMode.NORTH_UP


func first_person() -> bool:
	return rig != null and rig.view_mode == CameraRig.ViewMode.FIRST_PERSON


func hand_task(task: StringName) -> bool:
	var ap: Autopilot = autopilot()
	return ap != null and ap.enabled and ap.is_hand(task)


func has_destination() -> bool:
	var ap: Autopilot = autopilot()
	return ap != null and ap.destination_kind != &""


func destination() -> Vector2:
	var ap: Autopilot = autopilot()
	return ap.destination if ap != null else Vector2.ZERO


## Compass bearing (rad) from the boat to the destination, NAN with none.
func dest_bearing() -> float:
	var p: BoatPhysics = physics()
	if p == null or not has_destination():
		return NAN
	var d: Vector2 = destination() - p.pos
	if d.length_squared() < 1e-6:
		return NAN
	return wrapf(atan2(d.x, -d.y), 0.0, TAU)


func motoring_sails_down() -> bool:
	var m: Motor = motor()
	var c: BoatControls = controls()
	var p: BoatPhysics = physics()
	if m == null or c == null or p == null:
		return false
	var engine_on: bool = m.state == Motor.State.RUNNING or m.state == Motor.State.STARTING
	return engine_on and c.main_state == BoatControls.MainState.DOWN and p.jib_furl <= 0.001


func screen_size() -> Vector2:
	if screen_override != Vector2.ZERO:
		return screen_override
	return _root.get_viewport_rect().size


# --- frame ---


func _process(delta: float) -> void:
	event_bar.advance(delta)
	captions.advance(delta)
	if anchor_panel.visible:
		anchor_panel.sample(delta)
	_update()


func _input(event: InputEvent) -> void:
	event_bar.handle_input(event)


## Refreshes every box from the boat, applies the visibility rules and lays the frame out.
func _update() -> void:
	var has_boat: bool = physics() != null
	for n: StringName in _boxes.keys():
		var b: HudBox = _boxes[n]
		if has_boat or n == &"events":
			b.refresh()
	var a: Anchor = anchor()
	var anchor_on: bool = a != null and a.state != Anchor.State.UP
	if anchor_on and not anchor_panel.visible:
		anchor_panel.clear_history()
	for n: StringName in _boxes.keys():
		(_boxes[n] as HudBox).visible = has_boat
	event_bar.visible = true
	mode_chip.visible = true
	anchor_panel.visible = anchor_on
	reef_box.visible = has_boat and not main_box.collapsed and not main_box.merge_reef
	wind_rose.visible = has_boat and show_rose
	compass.visible = has_boat and show_compass
	weather_pill.visible = has_boat and Weather.main != null
	mob_pill.visible = has_boat and mob_pill.wanted()
	shelter_banner.visible = has_boat and shelter_banner.wanted() and not mob_pill.visible
	docking_banner.visible = (
		has_boat and docking_banner.wanted() and not shelter_banner.visible and not mob_pill.visible
	)
	alongside_prompt.visible = has_boat and alongside_prompt.showing() and not mob_pill.visible
	objective_pill.visible = (
		has_boat
		and objective_pill.wanted()
		and not shelter_banner.visible
		and not docking_banner.visible
		and not alongside_prompt.visible
		and not mob_pill.visible
	)
	gust_pill.visible = has_boat and gust_pill.shown
	depth_chart.visible = has_boat and not chart_open and show_depth_chart
	tide_widget.visible = depth_chart.visible and TideWidget.wanted()
	if tide_widget.visible:
		tide_widget.refresh()
	if chart_open:
		for n: StringName in _boxes.keys():
			if not CHART_KEEP.has(n):
				(_boxes[n] as HudBox).visible = false
	if systems_open:
		for b: Control in [speed_box, heel_box, depth_chart, tide_widget]:
			b.visible = false
	slot_left_panel.visible = not systems_open
	look_indicator.refresh()
	_layout()


func _layout() -> void:
	var vs: Vector2 = screen_size()
	var e: float = HudStyle.EDGE
	var g: float = HudStyle.GAP
	# top strip
	_size(compass)
	compass.position = Vector2(roundf((vs.x - compass.size.x) * 0.5), HudStyle.COMPASS_TOP)
	slot_objective.size = _children_size(slot_objective)
	for c: Node in slot_objective.get_children():
		if c is Control:
			(c as Control).position.x = roundf(
				(slot_objective.size.x - (c as Control).size.x) * 0.5
			)
	slot_objective.position = Vector2(
		roundf((vs.x - slot_objective.size.x) * 0.5), HudStyle.OBJECTIVE_TOP
	)
	_size(mode_chip)
	mode_chip.position = Vector2(e, e)
	slot_lesson_card.position = Vector2(e, e + mode_chip.size.y + g)
	slot_top_right.size = slot_top_right.get_combined_minimum_size()
	slot_top_right.position = Vector2(vs.x - e - slot_top_right.size.x, e)
	slot_gust.size = slot_gust.get_combined_minimum_size()
	var tr_h: float = maxf(slot_top_right.size.y, 40.0)
	slot_gust.position = Vector2(vs.x - e - slot_gust.size.x, e + tr_h + 8.0)
	_size(event_bar)
	event_bar.position = Vector2(roundf((vs.x - event_bar.size.x) * 0.5), HudStyle.EVENTS_TOP)
	# left column, bottom up
	var lcx: float = e + HudStyle.COL_W * 0.5
	var y: float = vs.y - HudStyle.LEFT_BOTTOM
	var dc: float = HudStyle.DEPTH_CHART_PX
	if tide_widget.visible:  # ticket 39: the tide line sits under the depth chart
		_size(tide_widget)
		var th: float = tide_widget.reserved_h() + TIDE_GAP
		y = minf(y, vs.y - HudStyle.EDGE * 0.5 - th)
		tide_widget.position = Vector2(roundf(lcx - tide_widget.size.x * 0.5), y + TIDE_GAP)
	slot_depth_chart.size = Vector2(dc, dc)
	slot_depth_chart.position = Vector2(lcx - dc * 0.5, y - dc)
	y -= dc + g
	y = _stack(heel_box, lcx, y, vs) - g
	y = _stack(speed_box, lcx, y, vs) - g
	_layout_left_panel(lcx, y, vs)
	# right column, bottom up
	var rcx: float = vs.x - e - HudStyle.COL_W * 0.5
	y = vs.y - HudStyle.RIGHT_BOTTOM
	y = _stack(caption, rcx, y, vs) - 6.0
	for b: HudBox in [wind_rose, jib_box, reef_box, main_box]:
		if b.visible:
			y = _stack(b, rcx, y, vs) - (g if b != wind_rose else g + 4.0)
	# engine pill
	_size(engine_pill)
	engine_pill.position = Vector2(
		roundf((vs.x - engine_pill.size.x) * 0.5),
		vs.y - HudStyle.ENGINE_BOTTOM - engine_pill.size.y
	)
	captions.text_scale = text_scale
	_size(captions)
	captions.position = Vector2(
		roundf((vs.x - captions.size.x) * 0.5), engine_pill.position.y - g - captions.size.y
	)
	_place_ring()


## A plain Control slot's size: its own minimum, or the largest visible child (the objective
## slot holds boxes that size themselves).
static func _children_size(slot: Control) -> Vector2:
	var s: Vector2 = slot.get_combined_minimum_size()
	for c: Node in slot.get_children():
		var k := c as Control
		if k != null and k.visible:
			s = s.max(k.size)
	return s


func _size(b: HudBox) -> void:
	var s: Vector2 = b.box_size()
	if s != b.size:
		b.size = s
		b.queue_redraw()


## Places a box centred on cx (kept on screen) with its bottom at bottom; returns its top.
func _stack(b: HudBox, cx: float, bottom: float, vs: Vector2) -> float:
	if not b.visible:
		return bottom + HudStyle.GAP
	_size(b)
	var x: float = clampf(
		roundf(cx - b.size.x * 0.5), HudStyle.EDGE, vs.x - HudStyle.EDGE - b.size.x
	)
	b.position = Vector2(x, roundf(bottom - b.size.y))
	return b.position.y


## Stacks the left panel slot's visible children bottom up above the speed box.
func _layout_left_panel(cx: float, bottom: float, vs: Vector2) -> void:
	var y: float = bottom
	var top: float = bottom
	var w: float = 0.0
	var kids: Array[Node] = slot_left_panel.get_children()
	kids.reverse()
	for k: Node in kids:
		var c := k as Control
		if c == null or not c.visible:
			continue
		var s: Vector2 = (c as HudBox).box_size() if c is HudBox else c.get_combined_minimum_size()
		if c.size != s:
			c.size = s
			c.queue_redraw()
		w = maxf(w, s.x)
		top = y - s.y
		c.position = Vector2(0.0, top)
		y = top - HudStyle.GAP
	var x: float = clampf(roundf(cx - w * 0.5), HudStyle.EDGE, vs.x - HudStyle.EDGE - w)
	slot_left_panel.position = Vector2(x, 0.0)
	slot_left_panel.size = Vector2(w, bottom)
	left_column_top = top
	for k: Node in kids:
		var c := k as Control
		if c != null:
			c.position.x = roundf((w - c.size.x) * 0.5)


func _on_hold_progress(cmd: StringName, f: float) -> void:
	if not HOLD_TARGETS.has(cmd):
		return
	var t: StringName = HOLD_TARGETS[cmd]
	if t == &"anchor" and not anchor_panel.visible:
		t = &"speed"
	hold_ring.target = t
	hold_ring.set_progress(f)
	_place_ring()


func _place_ring() -> void:
	if not hold_ring.visible:
		return
	var r: Rect2 = box_rect(hold_ring.target)
	if not r.has_area():
		hold_ring.visible = false
		return
	var d: float = HoldRing.D
	hold_ring.position = Vector2(r.end.x - d - 4.0, r.position.y + (minf(r.size.y, 40.0) - d) * 0.5)
