class_name Captions
extends HudBox
## Sound captions (ticket 26, spec I27): "[Thunder]", "[Sails flogging]", "[Shallow alarm]" at
## the bottom centre above the engine pill, 16 px with a shadow, each for 2.5 s, at most two
## lines (the newest at the bottom; a repeat of a line showing restarts its time). Fed by
## Cues.caption_shown; Cues drops captions when the accessibility setting is off.

const TEXT_PX: float = 16.0
const SHOW_S: float = 2.5
const MAX_LINES: int = 2
const LINE_GAP: float = 4.0

var lines: Array[String] = []
var _left: Array[float] = []


func _ready() -> void:
	if not Cues.caption_shown.is_connected(show_caption):
		Cues.caption_shown.connect(show_caption)


func _exit_tree() -> void:
	if Cues.caption_shown.is_connected(show_caption):
		Cues.caption_shown.disconnect(show_caption)


func show_caption(text: String) -> void:
	var i: int = lines.find(text)
	if i >= 0:
		lines.remove_at(i)
		_left.remove_at(i)
	lines.append(text)
	_left.append(SHOW_S)
	while lines.size() > MAX_LINES:
		lines.pop_front()
		_left.pop_front()
	queue_redraw()


## Ages the lines by dt real seconds (the HUD calls it every frame).
func advance(dt: float) -> void:
	var i: int = 0
	var changed: bool = false
	while i < lines.size():
		_left[i] -= dt
		if _left[i] <= 0.0:
			lines.remove_at(i)
			_left.remove_at(i)
			changed = true
		else:
			i += 1
	if changed:
		queue_redraw()


func box_size() -> Vector2:
	if lines.is_empty():
		return Vector2.ZERO
	var w: float = 0.0
	for s: String in lines:
		w = maxf(w, text_w(s, &"semibold", TEXT_PX))
	return Vector2(w + 4.0, lines.size() * (px(TEXT_PX) + LINE_GAP) + 2.0)


func _draw() -> void:
	var h: float = px(TEXT_PX) + LINE_GAP
	for i in lines.size():
		var bl: float = baseline(i * h, h, &"semibold", TEXT_PX)
		var w: float = size.x - 2.0
		text(
			lines[i],
			Vector2(2.0, bl + 1.0),
			&"semibold",
			TEXT_PX,
			HudStyle.SHADOW,
			HORIZONTAL_ALIGNMENT_CENTER,
			w
		)
		text(
			lines[i],
			Vector2(1.0, bl),
			&"semibold",
			TEXT_PX,
			HudStyle.TEXT,
			HORIZONTAL_ALIGNMENT_CENTER,
			w
		)
