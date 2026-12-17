class_name Hud
extends CanvasLayer
## The HUD frame: a left column (panel slot, speed, heel, depth chart slot), a right column
## (Main, Reef and Jib boxes, wind rose, caption), the top strip (compass tape, objective slot,
## mode chip, top-right and gust slots, event messages) and the engine pill at the bottom centre.
## Issue #45 adds the weather pill (top right) and the "Seek shelter" banner (objective slot).
## Issue #46 adds the clock pill (top right, left of the weather pill).
## Issue #53 adds the objective pill (objective slot) and, while the full chart is open
## (chart_open), hides everything but the top strip and the top-right pills.
## Issue #65 adds the MOB pill (objective slot), which replaces the pill and banners there.
## Issue #83 adds the alongside prompt (objective slot, Learn): Secure, pick up, cast off.
## Issue #85: the Systems overlay hides the left column while open (systems_open); with the
## instruments breaker off (BoatSystems) SOG, VMG and the depth read "—".
## Nothing but the top strip and the engine pill enters the middle third of the screen. Boxes
## draw themselves; this script reads settings, refreshes them and lays them out every frame.

const SECTION := "hud"
const TIDE_GAP: float = 4.0  # depth chart to tide widget (#69)
## Hold command -> the box its progress ring sits on.
const HOLD_TARGETS: Dictionary = {
	&"main_hoist_drop": &"main",
	&"furl_hold_start": &"jib",
	&"anchor_hold": &"anchor",
	&"chart_open": &"compass",
	&"systems_overlay": &"mode_chip",
	&"dock_hold": &"docking",
	&"secure": &"alongside",
	&"warp_cycle": &"clock",  # #16: on the warp chip while it shows (_on_hold_progress)
}
const TOP_STRIP: Array[StringName] = [
	&"compass", &"mode_chip", &"events", &"shelter", &"objective", &"docking", &"alongside", &"mob"
]
## Boxes that stay over the full chart (#53): the top strip and the top-right pills.
const CHART_KEEP: Array[StringName] = [
	&"compass",
	&"mode_chip",
	&"events",
	&"shelter",
	&"objective",
	&"docking",
	&"alongside",
	&"mob",
	&"warp",
	&"clock",
	&"weather",
	&"gust",
]
const LOOK_INDICATOR := preload("res://ui/hud/look_indicator.tscn")
const DEPTH_CHART := preload("res://ui/hud/depth_chart.tscn")
const OBJECTIVE_PILL := preload("res://ui/hud/objective_pill.tscn")
const DOCKING_BANNER := preload("res://ui/hud/docking_banner.tscn")
const ALONGSIDE_PROMPT := preload("res://ui/hud/alongside_prompt.tscn")

## Issue #89: the top of the left column (its panel boxes, else the speed box); the lesson card
## stays above it.
var left_column_top: float = INF
var boat: Node  # PlayerBoat (physics, controls, motor, anchor, autopilot)
var rig: CameraRig  # for boat-up / north-up; null = boat-up
var screen_override: Vector2 = Vector2.ZERO  # tests: lay out for this size
var text_scale: float = 1.0
var show_rose: bool = true
var show_depth_chart: bool = true  # #77: HUD > Depth chart
var show_compass: bool = true
var show_events: bool = true
var trim_bands_on: bool = true
var chart_open: bool = false  # the full chart is open (#53): only the top strip shows
var systems_open: bool = false  # #85: the Systems overlay covers the left column
## Issue #82: "K3 Getting out of irons" in a Learn lesson (the mode chip shows it); "" otherwise.
var lesson_text: String = ""
## Issue #112: room kept right of the objective slot for a chip beside it (passage mode's factor
## chip and its gap); 0 = none.
var objective_side_w: float = 0.0
## Issue #101's frame rate counter under the mode chip (World sets it; null = none): the top
## strip keeps clear of it.
var fps_counter: Control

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
var captions: Captions  # #58: sound captions above the engine pill
var anchor_panel: AnchorPanel
var event_bar: EventBar
var hold_ring: HoldRing
var look_indicator: LookIndicator
var warp_chip: WarpChip  # #16: time warp factor
var clock_pill: ClockPill
var weather_pill: WeatherPill
var shelter_banner: ShelterBanner
var gust_pill: GustPill
var depth_chart: DepthChart  # #52, in slot_depth_chart
var tide_widget: TideWidget  # #69, under the depth chart (not in _boxes)
var objective_pill: ObjectivePill  # #53, in slot_objective
var docking_banner: DockingBanner  # #55, in slot_objective
var alongside_prompt: AlongsidePrompt  # #83 (Learn), in slot_objective
var mob_pill: MobPill  # #65, in slot_objective; World sets its source
var docking: DockingSequence  # #55 (World sets it); null = no docking banner
var manual_docking: ManualDocking  # #83 (World sets it in Learn); null = no prompt
## Issue #52: World's shallow-water alarms and track (the depth chart shows them).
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
@onready var slot_objective: Control = $Root/SlotObjective  # under the compass tape (#53)
@onready var slot_top_right: HBoxContainer = $Root/SlotTopRight  # clock, weather (#45, #46)
@onready var slot_gust: Control = $Root/SlotGust  # under the top-right pills (#49)
@onready var slot_left_panel: Control = $Root/SlotLeftPanel  # anchor panel, Learn checklist
@onready var slot_depth_chart: Control = $Root/SlotDepthChart  # 200 px (#52)
@onready var slot_lesson_card: Control = $Root/SlotLessonCard  # under the mode chip (#82)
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
	warp_chip = _add(&"warp", WarpChip.new(), slot_top_right)  # #16: left of the clock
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
	get_viewport().size_changed.connect(_invalidate_boxes)  # text sharpness follows the window
	apply_settings()
	_update()


func _add(n: StringName, box: HudBox, parent: Control = null) -> HudBox:
	box.name = String(n).to_pascal_case()
	box.hud = self
	(parent if parent != null else _root).add_child(box)
	_boxes[n] = box
	return box


func _on_settings_changed(_section: String = "", _key: String = "", _value: Variant = null) -> void:
	_invalidate_boxes()  # colours, key bindings
	apply_settings()


## Issue #117: every box is drawn anew at its next refresh (they redraw only what changed).
func _invalidate_boxes() -> void:
	for b: HudBox in _boxes.values():
		b.invalidate()
	tide_widget.invalidate()


## Reads the `hud` settings section (the screen is #77).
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


## Issue #85: the instruments breaker is powered (true without BoatSystems).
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
	warp_chip.visible = has_boat and warp_chip.wanted()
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
	# top strip (#112: every box fits between its neighbours; free text shortens)
	_size(compass)
	compass.position = Vector2(roundf((vs.x - compass.size.x) * 0.5), HudStyle.COMPASS_TOP)
	var cx: float = vs.x * 0.5
	var mid_l: float = compass.position.x if compass.visible else cx
	var mid_r: float = compass.position.x + compass.size.x if compass.visible else cx
	mode_chip.max_w = maxf(mid_l - g - e, HudStyle.MIN_PILL_W)
	_size(mode_chip)
	mode_chip.position = Vector2(e, e)
	slot_lesson_card.position = Vector2(e, e + mode_chip.size.y + g)
	_layout_top_right(vs, mid_r + g)
	var tr_h: float = maxf(slot_top_right.size.y, 40.0)
	gust_pill.max_w = maxf(vs.x - e - (mid_r + g), HudStyle.MIN_PILL_W)
	_fit_child(gust_pill)
	# a plain Control's minimum ignores its children: size it to the pill (#112: the pill
	# hung half off the right edge)
	slot_gust.size = _children_size(slot_gust)
	slot_gust.position = Vector2(vs.x - e - slot_gust.size.x, e + tr_h + 8.0)
	# objective slot: centred under the compass, clear of the top-left and top-right pills and
	# of the passage factor chip on its right (objective_side_w)
	var row := Rect2(0.0, HudStyle.OBJECTIVE_TOP, vs.x, HudStyle.OBJECTIVE_MAX_H)
	var lim: Vector2 = _free_span(row, vs)
	var half: float = minf(cx - lim.x, lim.y - cx - objective_side_w)
	var obj_max: float = maxf(roundf(half * 2.0), HudStyle.MIN_PILL_W)
	for c: Node in slot_objective.get_children():
		if c is HudBox:
			(c as HudBox).max_w = obj_max
			if (c as HudBox).visible:
				_fit_child(c as HudBox)
	slot_objective.size = _children_size(slot_objective)
	for c: Node in slot_objective.get_children():
		if c is Control:
			(c as Control).position.x = roundf(
				(slot_objective.size.x - (c as Control).size.x) * 0.5
			)
	slot_objective.position = Vector2(
		roundf((vs.x - slot_objective.size.x) * 0.5), HudStyle.OBJECTIVE_TOP
	)
	# left column, bottom up
	var lcx: float = e + HudStyle.COL_W * 0.5
	var y: float = vs.y - HudStyle.LEFT_BOTTOM
	var dc: float = HudStyle.DEPTH_CHART_PX
	if tide_widget.visible:  # #69: the tide line sits under the depth chart
		_size(tide_widget)
		var th: float = maxf(tide_widget.reserved_h(), tide_widget.size.y) + TIDE_GAP
		y = minf(y, vs.y - HudStyle.SAFE - th)
		tide_widget.position = Vector2(roundf(lcx - tide_widget.size.x * 0.5), y + TIDE_GAP)
	slot_depth_chart.size = Vector2(dc, dc)
	slot_depth_chart.position = Vector2(lcx - dc * 0.5, y - dc)
	y -= dc + g
	y = _stack(heel_box, lcx, y, vs) - g
	y = _stack(speed_box, lcx, y, vs) - g
	_layout_left_panel(lcx, y, vs)
	_layout_events(vs)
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


## Event messages under the objective slot (lower when a tall objective needs the room), as
## wide as the space between the left and right pieces they pass allows (#112).
func _layout_events(vs: Vector2) -> void:
	var ev_top: float = HudStyle.EVENTS_TOP
	if _slot_showing(slot_objective):
		ev_top = maxf(ev_top, slot_objective.position.y + slot_objective.size.y + 8.0)
	var ev_row := Rect2(0.0, ev_top, vs.x, HudStyle.EVENTS_MAX_H)
	var lim: Vector2 = _free_span(ev_row, vs)
	var cx: float = vs.x * 0.5
	event_bar.max_w = maxf(roundf(minf(cx - lim.x, lim.y - cx) * 2.0), HudStyle.MIN_PILL_W)
	_size(event_bar)
	event_bar.position = Vector2(roundf((vs.x - event_bar.size.x) * 0.5), ev_top)


## The top-right row (clock, weather, look indicator): the weather pill shortens its text so the
## row stays right of `left` (the compass tape's end).
func _layout_top_right(vs: Vector2, left: float) -> void:
	var e: float = HudStyle.EDGE
	var others: float = 0.0
	var n: int = 0
	for c: Node in slot_top_right.get_children():
		var k := c as Control
		if k == null or not k.visible:
			continue
		n += 1
		if k != weather_pill:
			others += k.get_combined_minimum_size().x
	var sep: float = float(slot_top_right.get_theme_constant(&"separation")) * maxf(n - 1, 0)
	weather_pill.max_w = maxf(vs.x - e - left - others - sep, HudStyle.MIN_PILL_W)
	_fit_child(weather_pill)
	slot_top_right.size = slot_top_right.get_combined_minimum_size()
	slot_top_right.position = Vector2(maxf(vs.x - e - slot_top_right.size.x, HudStyle.SAFE), e)
	# place the pills now, not at the container's deferred sort (the frame reads their rects)
	slot_top_right.notification(Container.NOTIFICATION_SORT_CHILDREN)


## Issue #112: the free x span (left, right) for a box centred in `row`: right of the top-left
## pieces (mode chip, lesson and hint cards) and left of the top-right ones (clock and weather
## pills, gust pill) that reach into the row, with a gap; the screen edges otherwise.
func _free_span(row: Rect2, vs: Vector2) -> Vector2:
	var g: float = HudStyle.GAP
	var l: float = HudStyle.EDGE
	var r: float = vs.x - HudStyle.EDGE
	var left: Array[Control] = [mode_chip, slot_lesson_card, slot_left_panel, speed_box]
	if fps_counter != null and fps_counter.is_visible_in_tree():
		left.append(fps_counter)
	for c: Control in left:
		var rr: Rect2 = _shown_rect(c) if c != fps_counter else Rect2(c.position, c.size)
		if rr.has_area() and rr.intersects(row):
			l = maxf(l, rr.end.x + g)
	for c: Control in [slot_top_right, slot_gust]:
		var rr: Rect2 = _shown_rect(c)
		if rr.has_area() and rr.intersects(row):
			r = minf(r, rr.position.x - g)
	return Vector2(l, r)


## A Control's rect when it shows something: a slot's visible children's bounds, a box's own.
func _shown_rect(c: Control) -> Rect2:
	if not c.visible:
		return Rect2()
	if c is HudBox:
		return Rect2(c.position, c.size)
	var out := Rect2()
	for k: Node in c.get_children():
		var kc := k as Control
		if kc == null or not kc.visible or not kc.size.x > 0.0:
			continue
		var r := Rect2(c.position + kc.position, kc.size)
		out = r if not out.has_area() else out.merge(r)
	return out


func _slot_showing(slot: Control) -> bool:
	return _shown_rect(slot).has_area()


## Sizes a box in a container slot to its box_size (its minimum size too, for the container).
func _fit_child(b: HudBox) -> void:
	var s: Vector2 = b.box_size()
	if b.custom_minimum_size != s:
		b.custom_minimum_size = s
	if b.size != s:
		b.size = s
		b.queue_redraw()


## Issue #112: where a chip right of the objective slot goes (passage mode's factor chip): beside
## the slot when it shows, else centred at `top`. Set objective_side_w to its width plus the
## gap so the objective pill leaves room for it.
func objective_side_position(chip: Vector2, gap: float, top: float) -> Vector2:
	var vs: Vector2 = screen_size()
	if not _slot_showing(slot_objective):
		return Vector2(roundf((vs.x - chip.x) * 0.5), top)
	return Vector2(
		slot_objective.position.x + slot_objective.size.x + gap,
		roundf(slot_objective.position.y + (slot_objective.size.y - chip.y) * 0.5)
	)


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


## Stacks the left panel slot's visible children bottom up above the speed box. #112: when
## they would reach the mode chip (or the FPS counter under it), boxes that can leave parts out
## do so, one level at a time.
func _layout_left_panel(cx: float, bottom: float, vs: Vector2) -> void:
	var limit: float = mode_chip.position.y + mode_chip.size.y + HudStyle.GAP
	if fps_counter != null and fps_counter.is_visible_in_tree():
		limit = maxf(limit, fps_counter.position.y + fps_counter.size.y + HudStyle.GAP)
	var kids: Array[HudBox] = []
	for k: Node in slot_left_panel.get_children():
		if k is HudBox:
			(k as HudBox).compact = 0
			kids.append(k as HudBox)
	_stack_left_panel(cx, bottom, vs)
	for level: int in range(1, 3):
		if left_column_top >= limit:
			return
		for b: HudBox in kids:
			b.compact = mini(level, b.compact_levels())
		_stack_left_panel(cx, bottom, vs)


func _stack_left_panel(cx: float, bottom: float, vs: Vector2) -> void:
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
	if t == &"clock" and warp_chip.visible:
		t = &"warp"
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
