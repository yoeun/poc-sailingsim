class_name EventBar
extends HudBox
## Event messages under the objective slot: at most 3 lines, newest on top, each shown 4 s then
## fading over 0.3 s; the same message at most once every 6 s. Info is white, warning amber,
## alarm red. Any input hides a showing alarm (the sender re-sends it when it re-arms).

const MAX_LINES: int = 3
const SHOW_S: float = 4.0
const FADE_S: float = 0.3
const REPEAT_S: float = 6.0
const TEXT_PX: float = 15.0
const PAD_X: float = 14.0
const LINE_GAP: float = 4.0
const AXIS_ACK: float = 0.5

var enabled: bool = true
## Showing lines, newest first: { text, kind, age }.
var lines: Array[Dictionary] = []
var _now: float = 0.0
var _last_shown: Dictionary = {}  # text -> _now when last shown


func _ready() -> void:
	if not Events.message.is_connected(push):
		Events.message.connect(push)


func _exit_tree() -> void:
	if Events.message.is_connected(push):
		Events.message.disconnect(push)


func push(msg: String, kind: StringName = &"info") -> void:
	if not enabled or msg == "":
		return
	if _last_shown.has(msg) and _now - float(_last_shown[msg]) < REPEAT_S:
		return
	_last_shown[msg] = _now
	lines.push_front({"text": msg, "kind": kind, "age": 0.0})
	while lines.size() > MAX_LINES:
		lines.pop_back()
	queue_redraw()


func advance(dt: float) -> void:
	_now += dt
	if lines.is_empty():
		return
	for l: Dictionary in lines:
		l["age"] = float(l["age"]) + dt
	lines = lines.filter(func(l: Dictionary) -> bool: return float(l["age"]) < SHOW_S + FADE_S)
	queue_redraw()


## The texts showing, newest first (tests).
func texts() -> Array[String]:
	var out: Array[String] = []
	for l: Dictionary in lines:
		out.append(String(l["text"]))
	return out


## Any input acknowledges a showing alarm: it hides.
func handle_input(ev: InputEvent) -> void:
	var any: bool = false
	if ev is InputEventKey or ev is InputEventJoypadButton or ev is InputEventMouseButton:
		any = ev.is_pressed()
	elif ev is InputEventJoypadMotion:
		any = absf((ev as InputEventJoypadMotion).axis_value) >= AXIS_ACK
	if not any:
		return
	var before: int = lines.size()
	lines = lines.filter(func(l: Dictionary) -> bool: return l["kind"] != &"alarm")
	if lines.size() != before:
		queue_redraw()


func clear() -> void:
	lines.clear()
	queue_redraw()


func _line_h() -> float:
	return px(TEXT_PX) + 12.0


func box_size() -> Vector2:
	if lines.is_empty():
		return Vector2.ZERO
	var w: float = 0.0
	for l: Dictionary in lines:
		w = maxf(w, text_w(_shown(l["text"]), &"semibold", TEXT_PX) + PAD_X * 2.0)
	return Vector2(w, lines.size() * (_line_h() + LINE_GAP) - LINE_GAP)


## A line shortened to fit max_w (ticket 93).
func _shown(t: String) -> String:
	return fit(t, &"semibold", TEXT_PX, max_w - PAD_X * 2.0 if max_w != INF else INF)


static func kind_color(kind: StringName) -> Color:
	match kind:
		&"warning":
			return HudStyle.AMBER
		&"alarm":
			return HudStyle.RED
	return HudStyle.TEXT


func _draw() -> void:
	var y: float = 0.0
	var h: float = _line_h()
	for l: Dictionary in lines:
		var age: float = l["age"]
		var alpha: float = 1.0 - clampf((age - SHOW_S) / FADE_S, 0.0, 1.0)
		var t: String = _shown(l["text"])
		var w: float = text_w(t, &"semibold", TEXT_PX) + PAD_X * 2.0
		var r := Rect2(roundf((size.x - w) * 0.5), y, w, h)
		var bg: Color = HudStyle.PANEL
		bg.a *= alpha
		draw_style_box(HudStyle.box_panel(bg, int(h * 0.5)), r)
		var col: Color = kind_color(l["kind"])
		col.a *= alpha
		text(
			t,
			Vector2(r.position.x + PAD_X, baseline(y, h, &"semibold", TEXT_PX)),
			&"semibold",
			TEXT_PX,
			col
		)
		y += h + LINE_GAP
