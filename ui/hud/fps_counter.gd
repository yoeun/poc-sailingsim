class_name FpsCounter
extends Control
## Always-on frame rate readout (ticket 77), top left under the mode chip: "58 fps · 17 ms", plus
## a dimmer "(worst 45)" when the worst frame of the last second is over twice the average. White
## at 90% of the target frame rate or more, amber from 60%, red below (target = Engine.max_fps
## when set, else 60). Updates twice a second. Settings hud/show_fps (default on) hides it.
## World builds it in every build, except in clean renders (clean_render).

const SECTION := "hud"
const KEY := "show_fps"
const TEXT_PX: float = 14.0
const PAD_X: float = 10.0
const PAD_Y: float = 4.0
const GAP_PX: float = 6.0
const UPDATE_S: float = 0.5
const DEFAULT_TARGET_FPS: float = 60.0
const WHITE_FRAC: float = 5.0 / 6.0  # 50 of 60 fps
const AMBER_FRAC: float = 0.5  # 30 of 60 fps
const CAP_WHITE_FRAC: float = 0.9
const CAP_AMBER_FRAC: float = 0.6
const WORST_FACTOR: float = 2.0

## Quality stills and scenario clean renders set this so World builds no counter.
static var clean_render: bool = false

var hud: Hud  # for the mode chip position; may be null
var text_main: String = ""
var text_worst: String = ""
var color: Color = HudStyle.TEXT

var _frames: Array[Vector2] = []
var _clock_s: float = 0.0
var _since_update_s: float = UPDATE_S


## "58 fps · 17 ms", or "58 fps · 17 ms (worst 45)" when worst_ms is over twice frame_ms.
static func format(fps: float, frame_ms: float, worst_ms: float) -> String:
	var s: String = "%d fps · %d ms" % [roundi(fps), roundi(frame_ms)]
	if worst_ms > frame_ms * WORST_FACTOR:
		s += " (worst %d)" % roundi(worst_ms)
	return s


## White / amber / red for an fps. max_fps > 0 (a frame cap) makes the thresholds 90% / 60% of it.
static func color_for(fps: float, max_fps: int = 0) -> Color:
	var cap: bool = max_fps > 0
	var target: float = float(max_fps) if cap else DEFAULT_TARGET_FPS
	var white: float = target * (CAP_WHITE_FRAC if cap else WHITE_FRAC)
	var amber: float = target * (CAP_AMBER_FRAC if cap else AMBER_FRAC)
	if fps >= white:
		return HudStyle.TEXT
	if fps >= amber:
		return HudStyle.AMBER
	return HudStyle.RED


static func enabled() -> bool:
	return bool(Settings.get_value(SECTION, KEY, true))


func _init() -> void:
	name = "FpsCounter"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	refresh()


func _process(delta: float) -> void:
	_clock_s += delta
	PerfPanel.push_frame(_frames, _clock_s, delta)
	_since_update_s += delta
	if _since_update_s < UPDATE_S:
		return
	_since_update_s = 0.0
	refresh()


## Re-reads the numbers and the setting now.
func refresh() -> void:
	visible = FpsCounter.enabled()
	if not visible:
		return
	var fm: Vector2 = PerfPanel.frame_avg_max(_frames)
	var fps: float = Engine.get_frames_per_second()
	var full: String = FpsCounter.format(fps, fm.x, fm.y)
	var cut: int = full.find(" (worst")
	text_main = full if cut < 0 else full.substr(0, cut)
	text_worst = "" if cut < 0 else full.substr(cut)
	color = FpsCounter.color_for(fps, Engine.max_fps)
	var font: Font = HudStyle.font(&"medium")
	var fs: int = roundi(TEXT_PX)
	var w: float = font.get_string_size(full, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	size = Vector2(w + PAD_X * 2.0, font.get_height(fs) + PAD_Y * 2.0)
	_place()
	queue_redraw()


func _place() -> void:
	var chip: Control = hud.mode_chip if hud != null else null
	if chip == null:
		position = Vector2(HudStyle.EDGE, HudStyle.EDGE)
	else:
		position = Vector2(chip.position.x, chip.position.y + chip.size.y + GAP_PX)


func _draw() -> void:
	draw_style_box(
		HudStyle.box_panel(Color(0.0, 0.0, 0.0, 0.4), int(size.y * 0.5)), Rect2(Vector2.ZERO, size)
	)
	var font: Font = HudStyle.font(&"medium")
	var fs: int = roundi(TEXT_PX)
	var y: float = PAD_Y + font.get_ascent(fs)
	draw_string(font, Vector2(PAD_X, y), text_main, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
	if text_worst != "":
		var x: float = PAD_X + font.get_string_size(text_main, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(
			font, Vector2(x, y), text_worst, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, HudStyle.MUTED
		)
