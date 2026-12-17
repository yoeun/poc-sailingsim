class_name FullChart
extends CanvasLayer
## The full-screen nautical chart (#53), opened with `chart_open` (View held 0.4 s, or G)
## and closed with B or View. North-up, centred on the boat at 4 m/px on open; R2 / L2 (and the
## mouse wheel) zoom, the left stick (or the mouse) moves a cursor that snaps to docks,
## anchorages and marks, pushing against an edge (or right-dragging) pans. A (left click) sets
## or clears the destination on the boat's Autopilot, the one owner of the destination. The info
## panel (bottom left) gives bearing (magnetic), distance and ETA. #69: the tide table
## bottom right. #70: the forecast board on the right side.
## Issue #68: Y opens the tool wheel (ToolWheel): the plotting tools (PlotTool: bearing, fix, DR,
## dividers, plotter; the chosen one stays active until B, gets A and draws in its panel at the
## bottom centre), the wind lines (with #69's current arrows), forecast and tide table toggles, and
## Clear plot (confirmed with A). The plot (PlotLayer) is World's, saved with the game; HIGH
## islands' summits are drawn as charted landmarks and the bearing tools snap to them.
## The layer sits just under the HUD, which hides everything but its top strip while the chart
## is open, so the objective pill, the clock and the weather pills stay on top; the chart keeps
## the top TOP_PX clear for them. Both clocks keep running and the boat keeps its last controls
## or auto-sail: CHART turns boat input off (InputRouter).
## Issue #80: during a passage the chart is the passage screen (`locked`: A and Y do nothing;
## zoom, pan, B / View still work); Passage fills chips_row and keeps the boat in view.

signal opened
signal closed

const LAYER: int = 9  # under the HUD (10): its top strip shows over the chart
const TOP_PX: float = 70.0
const OPEN_M_PER_PX: float = 4.0
const MIN_M_PER_PX: float = 0.375
const REF_SIZE := Vector2(1280.0, 800.0)
const ZOOM_RATE: float = 2.0  # x per second at full trigger
const WHEEL_STEP: float = 1.25
const CURSOR_SPEED: float = 420.0  # px/s at full stick
const EDGE_PX: float = 80.0
const PAN_SPEED: float = 600.0  # px/s at full stick against an edge
const SNAP_PX: float = 30.0
const RELEASE_PX: float = 36.0
const SHAKE_S: float = 0.35
const SHAKE_PX: float = 6.0
const INFO_W: float = 300.0
const INFO_BG := Color("#10202ccc")
const INFO_PX: int = 15
const INFO_TITLE_PX: int = 17
const INFO_PAD: float = 14.0
const INFO_LINE: float = 21.0
const INFO_MARK_GAP: float = 6.0  # #67: before the mark's light and meaning
const INFO_MARK := Color("#9fd8ff")
const INFO_ICE := Color("#d6f0ff")  # #18: "Ice: thick" under the cursor
const MARGIN: float = 24.0
const LABEL_PX: int = 14
const WHEEL_SCENE := preload("res://ui/chart/tool_wheel.tscn")
const BAND := Color(0.063, 0.125, 0.173, 0.85)  # the top strip behind the HUD pills
const KN: float = 0.514444
const TOOL_W: float = 380.0  # #68: the tool panel, bottom centre
const TOOL_PAD: float = 12.0
const TOOL_TITLE_PX: int = 16
const TOOL_PX: int = 15
const TOOL_LINE: float = 20.0
const TOOL_GLYPH_PX: float = 22.0
const PEAK := Color("#3a3020")
const PEAK_PX: int = 11
const LANDMARK_SKIP: Array[StringName] = [&"dock", &"anchorage", &"mooring"]

var is_open: bool = false
var locked: bool = false  # #80: a passage runs; A (select) and Y (tools) are ignored
var cursor_world: Vector2 = Vector2.ZERO
var hovered: Dictionary = {}  # the snapped ChartData symbol, {} for a free point
var physics: BoatPhysics
var autopilot: Autopilot
var track: TrackRecorder
var hud: Hud  # hides all but its top strip while open; null in tests
var wind_lines := WindLines.new()
var current_arrows := CurrentArrows.new()  # #69: shown with the wind lines
var tide_table: TideTable  # #69: bottom right
var forecast: ForecastBoard  # #70: right side, under the top strip
var course_line := CourseLine.new()
var ice_layer: IceLayer  # #18: present only while the world has an IceField
var plot := PlotLayer.new()  # #68: World sets its own (saved)
var tool: PlotTool  # the active plotting tool; null = none (A sets destinations)
var wheel: ToolWheel
var tide_shown: bool = true  # the tide table's wheel toggle (shown only with a tide)
var confirm_clear: bool = false  # "Clear plot" waits for A (B keeps the plot)

var _cursor_px: Vector2 = Vector2.ZERO
var _ice_field: IceField
var _snap_off: Vector2 = Vector2.ZERO  # stick / mouse offset from the snapped symbol
var _shake_t: float = 0.0
var _bumpers: int = 0  # last frame's bumper state (InputRouter.chart_bumpers), for edges
var _landmarks: Array[Dictionary] = []
var _landmarks_data: ChartData

@onready var root: Control = $Root
@onready var chart: ChartView = $Root/Chart
@onready var info: Control = $Root/Info
@onready var chips_row: HBoxContainer = $Root/ChipsRow
@onready var _overlay: Control = $Root/Overlay


func _ready() -> void:
	layer = LAYER
	root.visible = false
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.gui_input.connect(_on_gui_input)
	chart.underlays.append(wind_lines.draw)
	chart.overlays.append(current_arrows.draw)
	ice_layer = IceLayer.attach(chart, ice_layer, _ice_field, true)
	tide_table = TideTable.new()
	tide_table.name = "TideTable"
	root.add_child(tide_table)
	forecast = ForecastBoard.new()
	forecast.layout = ForecastBoard.Layout.LIST
	forecast.visible = false
	root.add_child(forecast)
	chart.overlays.append(course_line.draw)
	chart.overlays.append(_draw_peaks)
	chart.overlays.append(_draw_plot)
	wheel = WHEEL_SCENE.instantiate() as ToolWheel
	root.add_child(wheel)
	wheel.chosen.connect(_on_wheel_chosen)
	chart.set_process(false)  # refreshed from here while open
	_overlay.draw.connect(_draw_overlay)
	info.draw.connect(_draw_info)
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)


func _exit_tree() -> void:
	if is_open:
		InputRouter.request_context(InputRouter.Context.CHART, false)
	if InputRouter.command.is_connected(_on_command):
		InputRouter.command.disconnect(_on_command)


func _on_command(name: StringName) -> void:
	match name:
		&"chart_open":
			open()
		&"chart_close":
			close()
		&"chart_back":
			back()
		&"chart_select":
			if is_open and not locked:
				press_a()
		&"chart_tools":
			if is_open and not locked:
				if wheel.visible:
					wheel.close_wheel()
				else:
					open_wheel()


func open() -> void:
	if is_open:
		return
	is_open = true
	root.visible = true
	_layout()
	InputRouter.request_context(InputRouter.Context.CHART, true)
	chart.m_per_px = OPEN_M_PER_PX
	chart.center = physics.pos if physics != null else Seabed.rect().get_center()
	_clamp_center()
	hovered = {}
	_cursor_px = chart.world_to_view(chart.center)
	cursor_world = chart.view_to_world(_cursor_px)
	wind_lines.restart()
	if hud != null:
		hud.chart_open = true
	_refresh(0.0)
	opened.emit()


## Shows or hides the forecast board (#70).
func toggle_forecast(on: bool = not forecast.visible) -> void:
	forecast.visible = on
	if on:
		forecast.show_from(Clock.game_time)
		_layout()


func close() -> void:
	if not is_open:
		return
	is_open = false
	wheel.close_wheel()
	set_tool(null)
	confirm_clear = false
	root.visible = false
	InputRouter.request_context(InputRouter.Context.CHART, false)
	if hud != null:
		hud.chart_open = false
	closed.emit()


func _layout() -> void:
	var vs: Vector2 = root.get_viewport_rect().size
	root.position = Vector2.ZERO
	root.size = vs
	chart.position = Vector2.ZERO
	chart.size = vs
	_overlay.size = vs
	info.size = Vector2(INFO_W, _info_h())
	info.position = Vector2(MARGIN, vs.y - MARGIN - info.size.y)
	tide_table.visible = TideTable.wanted() and tide_shown
	tide_table.size = tide_table.panel_size()
	tide_table.position = vs - Vector2(MARGIN, MARGIN) - tide_table.size
	forecast.position = Vector2(vs.x - MARGIN - forecast.size.x, TOP_PX + 8.0)
	chips_row.size = chips_row.get_combined_minimum_size()
	chips_row.position = Vector2(
		roundf((vs.x - chips_row.size.x) * 0.5), vs.y - MARGIN - chips_row.size.y
	)


func _process(delta: float) -> void:
	if not is_open:
		return
	if locked and (wheel.visible or tool != null or confirm_clear):
		wheel.close_wheel()
		set_tool(null)
		confirm_clear = false
	var z: float = InputRouter.chart_zoom()
	if absf(z) > 0.0:
		zoom_at(_cursor_px, pow(ZOOM_RATE, -z * delta))
	var s: Vector2 = InputRouter.chart_stick()
	var look: Vector2 = InputRouter.chart_look()
	if wheel.visible:
		wheel.pick(look if look.length() >= s.length() else s)
	else:
		if s != Vector2.ZERO:
			stick_move(s, delta)
		if tool != null:
			tool.turn(look.x, delta)
	var bump: int = InputRouter.chart_bumpers()
	if bump != 0 and bump != _bumpers and tool != null and not wheel.visible:
		tool.fine(bump)
	_bumpers = bump
	_refresh(delta)


func _refresh(delta: float) -> void:
	_layout()
	_shake_t = maxf(0.0, _shake_t - delta)
	wind_lines.tick(delta)
	current_arrows.tick(delta)
	chart.physics = physics
	chart.track = track
	course_line.autopilot = autopilot
	if not hovered.is_empty():
		_cursor_px = chart.world_to_view(hovered["p"])
	cursor_world = chart.view_to_world(_cursor_px)
	chart.refresh()
	_overlay.queue_redraw()
	info.queue_redraw()
	tide_table.queue_redraw()
	if forecast.visible:
		forecast.show_from(Clock.game_time)


# --- view ---


## The scale that shows the whole region: max(region w / 1280, region h / 800) at 1280 x 800.
func region_fit_m_per_px() -> float:
	var r: Rect2 = Seabed.rect()
	var vs: Vector2 = chart.size if chart.size.x > 0.0 else REF_SIZE
	if not r.has_area():
		return 10.0
	return maxf(r.size.x / vs.x, r.size.y / vs.y)


## Zooms by factor (m/px multiplier) keeping the world point under view pixel q fixed.
func zoom_at(q: Vector2, factor: float) -> void:
	var w: Vector2 = chart.view_to_world(q)
	chart.m_per_px = clampf(chart.m_per_px * factor, MIN_M_PER_PX, region_fit_m_per_px())
	chart.center = w - (q - chart.size * 0.5) * chart.m_per_px
	_clamp_center()
	cursor_world = chart.view_to_world(_cursor_px)


## Centres the view on world point p (kept inside the region).
func center_on(p: Vector2) -> void:
	chart.center = p
	_clamp_center()
	cursor_world = chart.view_to_world(_cursor_px)


## Pans the view by px screen pixels (content moves the other way).
func pan_px(px: Vector2) -> void:
	chart.center += px * chart.m_per_px
	_clamp_center()


func _clamp_center() -> void:
	var r: Rect2 = Seabed.rect()
	if r.has_area():
		chart.center = chart.center.clamp(r.position, r.end)


## Where the cursor may go: the screen below the top strip, EDGE_PX in from every edge.
func cursor_area() -> Rect2:
	var vs: Vector2 = chart.size
	var r := Rect2(Vector2(0.0, TOP_PX), Vector2(vs.x, vs.y - TOP_PX))
	return r.grow(-EDGE_PX)


# --- cursor ---


func cursor_px() -> Vector2:
	return _cursor_px


## The left stick: moves the cursor at 420 px/s; against an edge band the view pans instead
## (up to 600 px/s); a snapped cursor stays on its symbol until moved RELEASE_PX away.
func stick_move(stick: Vector2, dt: float) -> void:
	var d: Vector2 = stick * CURSOR_SPEED * dt
	var want: Vector2 = _cursor_px + d
	if not hovered.is_empty():
		_snap_off += d
		if _snap_off.length() <= RELEASE_PX:
			_edge_pan(stick, dt, want)
			return
		want = chart.world_to_view(hovered["p"]) + _snap_off
		hovered = {}
	var a: Rect2 = cursor_area()
	var clamped: Vector2 = want.clamp(a.position, a.end)
	_edge_pan(stick, dt, want)
	_cursor_px = clamped
	cursor_world = chart.view_to_world(_cursor_px)
	if hovered.is_empty():
		_try_snap(_cursor_px)


func _edge_pan(stick: Vector2, dt: float, want: Vector2) -> void:
	var a: Rect2 = cursor_area()
	var p := Vector2.ZERO
	if (want.x <= a.position.x and stick.x < 0.0) or (want.x >= a.end.x and stick.x > 0.0):
		p.x = stick.x
	if (want.y <= a.position.y and stick.y < 0.0) or (want.y >= a.end.y and stick.y > 0.0):
		p.y = stick.y
	if p != Vector2.ZERO:
		pan_px(p * PAN_SPEED * dt)


## Puts the cursor at view pixel q (the mouse; tests), snapping within SNAP_PX of a symbol and
## releasing a snap once q is more than RELEASE_PX from it.
func set_cursor_px(q: Vector2) -> void:
	if not hovered.is_empty():
		var sp: Vector2 = chart.world_to_view(hovered["p"])
		_snap_off = q - sp
		if _snap_off.length() <= RELEASE_PX:
			return
		hovered = {}
	_cursor_px = q
	cursor_world = chart.view_to_world(q)
	_try_snap(q)


## Snaps to the nearest dock, anchorage or mark symbol within SNAP_PX of q.
func _try_snap(q: Vector2) -> void:
	if chart.data == null:
		return
	var best: Dictionary = {}
	var best_d: float = SNAP_PX
	var list: Array[Dictionary] = chart.data.symbols
	if tool != null and tool.landmarks_only():
		list = landmarks()
	for e: Dictionary in list:
		var d: float = chart.world_to_view(e["p"]).distance_to(q)
		if d <= best_d:
			best_d = d
			best = e
	if best.is_empty():
		return
	hovered = best
	var sp: Vector2 = chart.world_to_view(best["p"])
	_snap_off = q - sp
	_cursor_px = sp
	cursor_world = best["p"]


## The snapped symbol as a destination: { kind, id, p, name } (kind &"point" for a free point).
func target() -> Dictionary:
	if hovered.is_empty():
		return {"kind": &"point", "id": &"", "p": cursor_world, "name": ""}
	var k: StringName = StringName(hovered["kind"])
	var id: StringName = StringName(hovered.get("id", &""))
	var r: RegionData = Seabed.region
	if k == &"peak":
		return {"kind": &"point", "id": &"", "p": hovered["p"], "name": ""}
	if k == &"dock":
		return {"kind": &"dock", "id": id, "p": dock_target(id, hovered["p"])}
	if k == &"anchorage" and r != null and r.anchorage(id) != null:
		return {"kind": &"anchorage", "id": id, "p": r.anchorage(id).position}
	return {"kind": &"mark", "id": id, "p": hovered["p"]}


## A dock's approach point (30 m off the T-head along its heading); a marina dock's entrance
## point, 60 m outside the breakwater gap (#55: auto-sail stops there and the docking
## sequence takes the boat through the gate).
static func dock_target(id: StringName, fallback: Vector2) -> Vector2:
	var r: RegionData = Seabed.region
	if r == null:
		return fallback
	for d: DockData in r.docks:
		if d.id == id:
			if d.entrance_point != Vector2.INF:
				return d.entrance_point
			if d.approach_point != Vector2.ZERO:
				return d.approach_point
			var h: float = deg_to_rad(d.heading_deg)
			return d.position + 30.0 * Vector2(sin(h), -cos(h))
	return fallback


## A (left click): sets the destination at the cursor, or clears it when the cursor is on the
## current one; a point on land is refused.
func select() -> void:
	if autopilot == null:
		return
	var t: Dictionary = target()
	var kind: StringName = t["kind"]
	var id: StringName = t["id"]
	var p: Vector2 = t["p"]
	if _is_current(kind, id):
		autopilot.clear_destination()
		Events.message.emit(tr("CHART_DEST_CLEARED"), &"info")
		return
	if kind == &"point" and Seabed.is_land(p):
		_shake_t = SHAKE_S
		Events.message.emit(tr("CHART_LAND"), &"info")
		return
	autopilot.set_destination(p, kind, id)
	Events.message.emit(tr("CHART_DEST_SET") % NavUtil.place_name(kind, id, true), &"info")


func _is_current(kind: StringName, id: StringName) -> bool:
	if autopilot.destination_kind == &"":
		return false
	if kind != &"point":
		return kind == autopilot.destination_kind and id == autopilot.destination_id
	var dq: Vector2 = chart.world_to_view(autopilot.destination)
	return dq.distance_to(_cursor_px) <= SNAP_PX


func shaking() -> bool:
	return _shake_t > 0.0


# --- mouse ---


func _on_gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	var mm := event as InputEventMouseMotion
	if mm != null:
		if mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			pan_px(-mm.relative)
		elif wheel.visible:
			wheel.pick_at(mm.position)
		else:
			set_cursor_px(mm.position)
			if tool != null:
				tool.aim(cursor_world)
		root.accept_event()
		return
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if wheel.visible:
				wheel.pick_at(mb.position)
			else:
				set_cursor_px(mb.position)
			if not locked:
				press_a()
		MOUSE_BUTTON_WHEEL_UP:
			zoom_at(mb.position, 1.0 / WHEEL_STEP)
		MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at(mb.position, WHEEL_STEP)
		_:
			return
	root.accept_event()


# --- drawing ---


func _draw_overlay() -> void:
	var o: Control = _overlay
	o.draw_rect(Rect2(0.0, 0.0, o.size.x, TOP_PX), BAND)
	var c: Vector2 = _cursor_px
	if _shake_t > 0.0:
		c.x += sin(_shake_t * 70.0) * SHAKE_PX * (_shake_t / SHAKE_S)
	var r: float = ChartStyle.CURSOR_PX * 0.5
	o.draw_arc(c, r, 0.0, TAU, 48, Color.WHITE, 5.0, true)
	o.draw_arc(c, r, 0.0, TAU, 48, ChartStyle.CURSOR, 2.5, true)
	for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		o.draw_line(c + d * (r - 6.0), c + d * (r + 7.0), Color.WHITE, 4.0, true)
		o.draw_line(c + d * (r - 5.0), c + d * (r + 6.0), ChartStyle.CURSOR, 2.0, true)
	o.draw_circle(c, 2.0, ChartStyle.CURSOR, true, -1.0, true)
	if not hovered.is_empty():
		_draw_cursor_label(o, c, hover_name())
	_draw_tool_panel(o)


## The snapped symbol's name: "Palm Cay dock", "Blue Lagoon", "Red nun 4".
func hover_name() -> String:
	if hovered.is_empty():
		return ""
	if StringName(hovered["kind"]) == &"peak":
		return tr("PLOT_PEAK") % String(hovered["label"])
	var t: Dictionary = target()
	return NavUtil.place_name(t["kind"], t["id"], true)


## The name next to the cursor: right of it, else left, else above, never over the info panel.
func _draw_cursor_label(o: Control, c: Vector2, s: String) -> void:
	var f: Font = HudStyle.font(&"bold")
	var sz := Vector2(f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX).x, LABEL_PX)
	var off: float = ChartStyle.CURSOR_PX * 0.5 + 10.0
	var cands: Array[Vector2] = [
		c + Vector2(off, -sz.y * 0.5),
		c + Vector2(-off - sz.x, -sz.y * 0.5),
		c + Vector2(-sz.x * 0.5, -off - sz.y),
		c + Vector2(-sz.x * 0.5, off),
	]
	var avoid := Rect2(info.position, info.size).grow(6.0)
	var panel: Rect2 = tool_panel_rect().grow(6.0)
	var screen := Rect2(Vector2(0.0, TOP_PX), o.size - Vector2(0.0, TOP_PX))
	var at: Vector2 = cands[0]
	for q: Vector2 in cands:
		var rr := Rect2(q, sz).grow(3.0)
		if not rr.intersects(avoid) and not rr.intersects(panel) and screen.encloses(rr):
			at = q
			break
	var base: Vector2 = at + Vector2(0.0, sz.y * 0.8)
	o.draw_string_outline(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX, 4, Color.WHITE)
	o.draw_string(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX, ChartStyle.CURSOR)


## The info panel's lines: [title, bearing, distance, ETA, SOG and COG].
func info_lines() -> Array[String]:
	var out: Array[String] = []
	var has_dest: bool = autopilot != null and autopilot.destination_kind != &""
	var p: Vector2 = cursor_world
	var title: String = tr("CHART_CURSOR")
	if has_dest:
		p = autopilot.destination
		title = NavUtil.place_name(autopilot.destination_kind, autopilot.destination_id, true)
	elif not hovered.is_empty():
		p = target()["p"]
		title = hover_name()
	out.append(title)
	if physics == null:
		return out
	var pos: Vector2 = physics.pos
	out.append(
		tr("CHART_BEARING") % NavUtil.magnetic_text(deg_to_rad(NavUtil.bearing_true_deg(pos, p)))
	)
	var dist: float = pos.distance_to(p)
	out.append(tr("CHART_DISTANCE") % NavUtil.format_distance(dist))
	var vel: Vector2 = physics.shown_world_velocity()  # #135
	var eta: float = NavUtil.eta_real_s(dist, NavUtil.vmg_to(pos, vel, p))
	if is_inf(eta):
		out.append(tr("CHART_ETA_NONE"))
	else:
		var at: String = NavUtil.format_clock(NavUtil.eta_game_time(eta))
		out.append(tr("CHART_ETA") % [NavUtil.eta_minutes(eta), at])
	var cog: float = atan2(vel.x, -vel.y)
	out.append(tr("CHART_SOG_COG") % [vel.length() / KN, NavUtil.magnetic_text(cog)])
	return out


## Issue #67: the snapped mark's light in words and its meaning (MarkInfo), wrapped to the
## panel; empty unless the cursor is snapped to a mark.
func mark_lines() -> Array[String]:
	var m: MarkData = hovered_mark()
	if m == null:
		return []
	var p: Array[String] = MarkInfo.parts(m)
	if autopilot == null or autopilot.destination_kind == &"":
		p.remove_at(0)  # the name is the panel's title
	return MarkInfo.wrap(p, HudStyle.font(&"medium"), INFO_PX, INFO_W - INFO_PAD * 2.0)


## The mark the cursor is snapped to, or null.
func hovered_mark() -> MarkData:
	if hovered.is_empty() or StringName(hovered["kind"]) in [&"dock", &"peak"]:
		return null
	return MarkInfo.find(StringName(hovered.get("id", &"")))


## #18: shows the ice zone of f (with the "Ice" label); null takes the layer off.
func set_ice_field(f: IceField) -> void:
	_ice_field = f
	if chart != null:
		ice_layer = IceLayer.attach(chart, ice_layer, f, true)


## #18: "Ice: thick" or "Ice: scattered" when the cursor is over the zone, else "".
func ice_line() -> String:
	return ice_layer.text_at(cursor_world) if ice_layer != null else ""


func info_height() -> float:
	return _info_h()


func _info_h() -> float:
	var extra: float = 0.0
	var n: int = mark_lines().size()
	var ice: int = 1 if ice_line() != "" else 0
	if n + ice > 0:
		extra = INFO_MARK_GAP + INFO_LINE * (n + ice)
	return INFO_PAD * 2.0 + INFO_TITLE_PX + 6.0 + INFO_LINE * 4.0 + extra


func _draw_info() -> void:
	var ci: Control = info
	ci.draw_style_box(HudStyle.box_panel(INFO_BG, HudStyle.RADIUS), Rect2(Vector2.ZERO, ci.size))
	var lines: Array[String] = info_lines()
	var y: float = INFO_PAD + INFO_TITLE_PX * 0.85
	var x: float = INFO_PAD
	var w: float = ci.size.x - INFO_PAD * 2.0
	var bold: Font = HudStyle.font(&"bold")
	var reg: Font = HudStyle.font(&"medium")
	for i: int in lines.size():
		var f: Font = bold if i == 0 else reg
		var px: int = INFO_TITLE_PX if i == 0 else INFO_PX
		var col: Color = Color.WHITE if i < 4 else HudStyle.MUTED
		ci.draw_string(f, Vector2(x, y), lines[i], HORIZONTAL_ALIGNMENT_LEFT, w, px, col)
		y += (INFO_TITLE_PX + 6.0) if i == 0 else INFO_LINE
	var ml: Array[String] = mark_lines()
	var ice: String = ice_line()
	if not ml.is_empty() or ice != "":
		y = INFO_PAD + INFO_TITLE_PX * 0.85 + INFO_TITLE_PX + 6.0 + INFO_LINE * 4.0 + INFO_MARK_GAP
		for s: String in ml:
			ci.draw_string(reg, Vector2(x, y), s, HORIZONTAL_ALIGNMENT_LEFT, w, INFO_PX, INFO_MARK)
			y += INFO_LINE
		if ice != "":
			ci.draw_string(reg, Vector2(x, y), ice, HORIZONTAL_ALIGNMENT_LEFT, w, INFO_PX, INFO_ICE)


# --- #68: tool wheel, tools, plot ---


func open_wheel() -> void:
	confirm_clear = false
	wheel.toggles = {
		&"wind_lines": wind_lines.enabled,
		&"forecast": forecast.visible,
		&"tide_table": tide_shown,
	}
	wheel.disabled = {}
	if not TideTable.wanted():
		wheel.disabled[&"tide_table"] = true
	if plot.is_empty():
		wheel.disabled[&"clear"] = true
	var a: Rect2 = Rect2(Vector2(0.0, TOP_PX), chart.size - Vector2(0.0, TOP_PX))
	wheel.open_wheel(a.get_center() - Vector2(0.0, ToolWheel.HINT_GAP * 0.5))


## B: closes the wheel, else drops a pending Clear plot, else ends the active tool, else closes
## the chart.
func back() -> void:
	if not is_open:
		return
	if wheel.visible:
		wheel.close_wheel()
	elif confirm_clear:
		confirm_clear = false
	elif tool != null:
		set_tool(null)
	else:
		close()


## A: chooses in the wheel, confirms Clear plot, goes to the active tool, or sets the
## destination.
func press_a() -> void:
	if wheel.visible:
		wheel.choose()
	elif confirm_clear:
		confirm_clear = false
		plot.clear()
		Events.message.emit(tr("PLOT_CLEARED"), &"info")
	elif tool != null:
		tool.press()
	else:
		select()


func _on_wheel_chosen(id: StringName) -> void:
	wheel.close_wheel()
	match id:
		&"wind_lines":
			wind_lines.enabled = not wind_lines.enabled
			current_arrows.enabled = wind_lines.enabled
		&"forecast":
			toggle_forecast()
		&"tide_table":
			tide_shown = not tide_shown
			_layout()
		&"clear":
			set_tool(null)
			confirm_clear = true
		_:
			set_tool(make_tool(id))


static func make_tool(id: StringName) -> PlotTool:
	match id:
		&"bearing":
			return BearingTool.new()
		&"fix":
			return FixTool.new()
		&"dr":
			return DrTool.new()
		&"dividers":
			return DividersTool.new()
		&"plotter":
			return PlotterTool.new()
	return null


## Makes t the active tool (null: none); the cursor lets go of its symbol.
func set_tool(t: PlotTool) -> void:
	tool = t
	if t != null:
		t.fc = self
		t.plot = plot
	hovered = {}
	if is_open and t != null and t.landmarks_only():
		_try_snap(_cursor_px)


## What the bearing tools snap to: every charted mark but moorings (buoys, beacons,
## lighthouses) and the summits of HIGH islands ({ kind: &"peak", p, label, id, height }).
func landmarks() -> Array[Dictionary]:
	if chart.data == null:
		return []
	if _landmarks_data != chart.data:
		_landmarks_data = chart.data
		_landmarks = []
		for e: Dictionary in chart.data.symbols:
			if not StringName(e["kind"]) in LANDMARK_SKIP:
				_landmarks.append(e)
		_landmarks.append_array(peaks())
	return _landmarks


## The summits of the loaded region's HIGH islands.
static func peaks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var r: RegionData = Seabed.region
	if r == null:
		return out
	for isl: IslandData in r.islands:
		if isl.type != IslandData.Type.HIGH:
			continue
		var sh: IslandShapes.HarborShape = IslandShapes.shape(isl) as IslandShapes.HarborShape
		if sh == null:
			continue
		var top: Vector3 = sh.world * Vector3(sh.hill_center.x, 0.0, sh.hill_center.y)
		(
			out
			. append(
				{
					"kind": &"peak",
					"p": Vector2(top.x, top.z),
					"label": isl.display_name,
					"id": isl.id,
					"height": sh.peak,
				}
			)
		)
	return out


## The landmark the cursor is snapped to ({} = none).
func landmark() -> Dictionary:
	if hovered.is_empty() or StringName(hovered["kind"]) in LANDMARK_SKIP:
		return {}
	return hovered


func _draw_plot(v: ChartView) -> void:
	plot.draw(v)
	if tool != null:
		tool.draw(v)


## Summits as charted: a small triangle with the height in metres.
func _draw_peaks(v: ChartView) -> void:
	var ci: Control = v.canvas()
	var f: Font = ChartStyle.font(&"medium")
	for e: Dictionary in landmarks():
		if StringName(e["kind"]) != &"peak":
			continue
		var q: Vector2 = v.world_to_view(e["p"])
		if not Rect2(Vector2.ZERO, v.size).grow(20.0).has_point(q):
			continue
		var pts := PackedVector2Array([q + Vector2(0, -5), q + Vector2(5, 4), q + Vector2(-5, 4)])
		ci.draw_colored_polygon(pts, PEAK)
		var t: String = str(roundi(float(e["height"])))
		ci.draw_string(f, q + Vector2(7.0, 4.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, PEAK_PX, PEAK)


## The tool panel's rect (bottom centre); empty without a tool or a pending Clear plot.
func tool_panel_rect() -> Rect2:
	var n: int = 0
	if tool != null:
		n = tool.lines().size() + (1 if tool.status != "" else 0)
	elif confirm_clear:
		n = 1
	else:
		return Rect2()
	var h: float = TOOL_PAD * 2.0 + TOOL_TITLE_PX + 6.0 + TOOL_LINE * n + TOOL_GLYPH_PX + 8.0
	var vs: Vector2 = chart.size
	var bottom: float = vs.y - MARGIN
	if chips_row.visible and chips_row.get_child_count() > 0:
		bottom = chips_row.position.y - 10.0  # above #80's passage chips
	return Rect2(roundf((vs.x - TOOL_W) * 0.5), bottom - h, TOOL_W, h)


func _draw_tool_panel(o: Control) -> void:
	var r: Rect2 = tool_panel_rect()
	if not r.has_area():
		return
	o.draw_style_box(HudStyle.box_panel(INFO_BG, HudStyle.RADIUS), r)
	var title: String = tool.title() if tool != null else tr("PLOT_TOOL_CLEAR")
	var ls: Array[String] = tool.lines() if tool != null else [tr("PLOT_CLEAR_ASK")]
	var hints: Array = (
		tool.hints()
		if tool != null
		else [[&"engine", tr("PLOT_HINT_CLEAR")], [&"reef_out", tr("PLOT_HINT_KEEP")]]
	)
	var w: float = r.size.x - TOOL_PAD * 2.0
	var x: float = r.position.x + TOOL_PAD
	var y: float = r.position.y + TOOL_PAD + TOOL_TITLE_PX * 0.85
	var bold: Font = HudStyle.font(&"bold")
	var reg: Font = HudStyle.font(&"medium")
	o.draw_string(
		bold, Vector2(x, y), title, HORIZONTAL_ALIGNMENT_LEFT, w, TOOL_TITLE_PX, Color.WHITE
	)
	y += TOOL_TITLE_PX + 6.0
	for s: String in ls:
		o.draw_string(reg, Vector2(x, y), s, HORIZONTAL_ALIGNMENT_LEFT, w, TOOL_PX, Color.WHITE)
		y += TOOL_LINE
	if tool != null and tool.status != "":
		o.draw_string(
			reg, Vector2(x, y), tool.status, HORIZONTAL_ALIGNMENT_LEFT, w, TOOL_PX, HudStyle.AMBER
		)
		y += TOOL_LINE
	ToolWheel.draw_hint_row(o, Vector2(x, y - TOOL_PX * 0.6), hints, TOOL_PX - 1, TOOL_GLYPH_PX)
