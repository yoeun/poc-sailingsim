class_name ToolWheel
extends Control
## The full chart's tool wheel (ticket 38, spec I17): Y opens it over the chart; the right stick
## (or the left stick, or the mouse) picks an entry, A chooses, B (or Y) closes. Entries, clockwise
## from the top: the five plotting tools, the wind lines, forecast and tide table toggles, and
## Clear plot. Toggle entries show On / Off; an entry with nothing to show is greyed out.

signal chosen(id: StringName)

const ENTRIES: Array[StringName] = [
	&"bearing",
	&"fix",
	&"dr",
	&"dividers",
	&"plotter",
	&"wind_lines",
	&"forecast",
	&"tide_table",
	&"clear",
]
const TOGGLES: Array[StringName] = [&"wind_lines", &"forecast", &"tide_table"]
const R_OUT: float = 175.0
const R_IN: float = 62.0
const R_LABEL: float = 120.0
const GAP_RAD: float = 0.025
const PICK_MIN: float = 0.5  # stick deflection that picks
const BG := Color("#10202ce6")
const SECTOR := Color("#1b3344e6")
const SELECTED := Color("#2f6f9a")
const EDGE := Color(1.0, 1.0, 1.0, 0.25)
const LABEL_PX: int = 15
const SUB_PX: int = 12
const HINT_PX: int = 15
const GLYPH_PX: float = 24.0
const HINT_GAP: float = 30.0  # below the ring

var selected: int = 0
var toggles: Dictionary = {}  # toggle id -> bool (on)
var disabled: Dictionary = {}  # id -> true: greyed out, not chosen


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func open_wheel(at_center: Vector2) -> void:
	size = Vector2(R_OUT * 2.0, R_OUT * 2.0 + HINT_GAP + GLYPH_PX)
	position = (at_center - Vector2(R_OUT, R_OUT)).round()
	visible = true
	queue_redraw()


func close_wheel() -> void:
	visible = false


## The entry index a stick (or mouse offset from the centre) points at; -1 below PICK_MIN.
static func index_for(v: Vector2, min_len: float = PICK_MIN) -> int:
	if v.length() < min_len:
		return -1
	var deg: float = fposmod(rad_to_deg(atan2(v.x, -v.y)), 360.0)
	var step: float = 360.0 / ENTRIES.size()
	return roundi(deg / step) % ENTRIES.size()


func pick(v: Vector2) -> void:
	var i: int = index_for(v)
	if i >= 0 and i != selected:
		selected = i
		queue_redraw()


## The mouse at view point q (in the parent's coordinates).
func pick_at(q: Vector2) -> void:
	var v: Vector2 = q - (position + Vector2(R_OUT, R_OUT))
	var i: int = index_for(v, R_IN * 0.5)
	if i >= 0 and i != selected:
		selected = i
		queue_redraw()


func selected_id() -> StringName:
	return ENTRIES[selected]


## Chooses the selected entry (emits chosen); &"" when it is greyed out.
func choose() -> StringName:
	var id: StringName = selected_id()
	if disabled.has(id):
		return &""
	chosen.emit(id)
	return id


static func label_key(id: StringName) -> String:
	return "PLOT_TOOL_" + String(id).to_upper()


func _draw() -> void:
	var c := Vector2(R_OUT, R_OUT)
	draw_circle(c, R_OUT + 6.0, BG, true, -1.0, true)
	var n: int = ENTRIES.size()
	var step: float = TAU / n
	var bold: Font = HudStyle.font(&"bold")
	var reg: Font = HudStyle.font(&"medium")
	for i: int in n:
		var mid: float = i * step - PI * 0.5  # screen angle, 0 = right; entry 0 at the top
		var a0: float = mid - step * 0.5 + GAP_RAD
		var a1: float = mid + step * 0.5 - GAP_RAD
		var pts := PackedVector2Array()
		for k: int in 9:
			pts.append(c + Vector2.from_angle(lerpf(a0, a1, k / 8.0)) * R_OUT)
		for k: int in 9:
			pts.append(c + Vector2.from_angle(lerpf(a1, a0, k / 8.0)) * R_IN)
		draw_colored_polygon(pts, SELECTED if i == selected else SECTOR)
		var id: StringName = ENTRIES[i]
		var col: Color = HudStyle.TEXT if not disabled.has(id) else Color(HudStyle.MUTED, 0.45)
		var lp: Vector2 = c + Vector2.from_angle(mid) * R_LABEL
		var s: String = tr(label_key(id))
		var w: float = bold.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX).x
		var sub: String = ""
		if id in TOGGLES and not disabled.has(id):
			sub = tr("PLOT_ON") if bool(toggles.get(id, false)) else tr("PLOT_OFF")
		var y: float = lp.y + LABEL_PX * 0.35 - (SUB_PX * 0.5 if sub != "" else 0.0)
		draw_string(
			bold, Vector2(lp.x - w * 0.5, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX, col
		)
		if sub != "":
			var sw: float = reg.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, SUB_PX).x
			var sc: Color = HudStyle.GREEN if bool(toggles.get(id, false)) else HudStyle.MUTED
			draw_string(
				reg,
				Vector2(lp.x - sw * 0.5, y + SUB_PX + 3.0),
				sub,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				SUB_PX,
				sc
			)
	draw_arc(c, R_OUT + 6.0, 0.0, TAU, 96, EDGE, 1.0, true)
	var t: String = tr("CMD_CHART_TOOLS")
	var tw: float = bold.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX).x
	draw_string(
		bold,
		c + Vector2(-tw * 0.5, LABEL_PX * 0.35),
		t,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		LABEL_PX,
		HudStyle.MUTED
	)
	var hints: Array = [[&"engine", tr("PLOT_HINT_CHOOSE")], [&"reef_out", tr("PLOT_HINT_CLOSE")]]
	var hw: float = hint_row_width(hints, HINT_PX, GLYPH_PX)
	draw_hint_row(self, Vector2(c.x - hw * 0.5, R_OUT * 2.0 + HINT_GAP), hints, HINT_PX, GLYPH_PX)


## Width of a row of [action, text] hints (glyph, text, gap).
static func hint_row_width(hints: Array, px: int, glyph_px: float) -> float:
	var f: Font = HudStyle.font(&"medium")
	var w: float = 0.0
	for h: Array in hints:
		w += (
			glyph_px
			+ 6.0
			+ f.get_string_size(String(h[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			+ 18.0
		)
	return maxf(0.0, w - 18.0)


## Draws [action, text] hints left to right from at (the glyph's top left): the action's glyph
## for the active device (or its fallback text), then the text.
static func draw_hint_row(
	ci: CanvasItem, at: Vector2, hints: Array, px: int, glyph_px: float
) -> void:
	var f: Font = HudStyle.font(&"medium")
	var x: float = at.x
	var device: StringName = InputRouter.last_device()
	for h: Array in hints:
		var names: Array[StringName] = Glyphs.names_for_action(StringName(h[0]), device)
		if not names.is_empty():
			var tex: Texture2D = Glyphs.texture(names[0])
			if tex != null:
				ci.draw_texture_rect(
					tex, Rect2(Vector2(x, at.y), Vector2(glyph_px, glyph_px)), false
				)
			else:
				var ft: String = Glyphs.fallback_text(names[0])
				ci.draw_string(
					f,
					Vector2(x, at.y + glyph_px * 0.72),
					ft,
					HORIZONTAL_ALIGNMENT_LEFT,
					glyph_px,
					px,
					HudStyle.TEXT
				)
		x += glyph_px + 6.0
		var s: String = String(h[1])
		ci.draw_string(
			f,
			Vector2(x, at.y + glyph_px * 0.72),
			s,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			px,
			HudStyle.TEXT
		)
		x += f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 18.0
