class_name CommandWheel
extends Control
## The crew command wheel (ticket 59, Learn only; World adds it over the HUD). L3 (Z on the
## keyboard) held opens it; the right stick (or the mouse) highlights a wedge; releasing gives the
## call. The direct keys 1-9, 0, minus and equal give slots 0-11 with no wheel. Horn and Use
## extinguisher open their page in place: pick with the stick and A (or L3 again), 1-6 / 1-2 or
## a click; B goes back, and B on the main page closes it. While it is open (InputRouter's
## COMMAND_WHEEL context) the boat keeps steering and trimming and time runs.
##
## A call emits Events.crew_command (a horn pattern Events.sound_signal), shows its caption, plays
## the chime (the horn its pattern) and does its effect: Let go drops the anchor; the emergency
## tiller and the extinguishers call World.boat_systems (ticket 60) when it exists.

signal given(id: StringName)  # after Events.crew_command / Events.sound_signal were emitted

const AnchorScript := preload("res://boat/anchor.gd")  # "Anchor" is Control.Anchor in here
const RING_D: float = 360.0
const R_OUT: float = RING_D * 0.5
const R_IN: float = 60.0  # the centre circle, 120 px
const R_LABEL: float = 120.0
const R_NUMBER: float = 166.0
const GAP_PX: float = 1.0
const PANEL := Color("#10202ccc")
const GOLD := Color("#e2b33c")
const DARK := Color("#10202c")
const CENTRE := Color("#0a1620e6")
const LABEL_PX: int = 16
const NUMBER_PX: int = 11
const CENTRE_PX: int = 15
const HINT_PX: int = 15
const GLYPH_PX: float = 24.0
const HINT_GAP: float = 22.0  # ring to the hint row
const PICK_MIN: float = 0.5  # stick deflection that highlights
const MOUSE_DEAD_PX: float = 40.0
const ANIM_S: float = 0.1
const CLOSED_SCALE: float = 0.85
## The direct key's text per slot (1-9, 0, minus, equal).
const KEY_TEXT: Array[String] = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "="]
const LABEL_W: Dictionary = {12: 64.0, 7: 96.0, 6: 108.0, 2: 220.0}  # wedge count -> label wrap width

var open: bool = false
var page: StringName = &"main"  # &"main", &"horn", &"extinguisher"
var highlighted: int = -1
var boat: PlayerBoat  # World sets it (Let go drops its anchor)
var world: Node  # World (boat_systems, ticket 60)
var caption: CommandCaption
var horn: HornPlayer
var _held: bool = false  # opened by holding L3 / Z: releasing gives
var _mouse: bool = false  # the mouse moved last: it, not the stick, highlights
var _anim: float = 0.0  # 0 closed .. 1 open


func _enter_tree() -> void:
	InputRouter.wheel_enabled = true
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)
	if not InputRouter.context_changed.is_connected(_on_context_changed):
		InputRouter.context_changed.connect(_on_context_changed)


func _exit_tree() -> void:
	InputRouter.wheel_enabled = false
	if InputRouter.command.is_connected(_on_command):
		InputRouter.command.disconnect(_on_command)
	if InputRouter.context_changed.is_connected(_on_context_changed):
		InputRouter.context_changed.disconnect(_on_context_changed)
	if open:
		InputRouter.request_context(InputRouter.Context.COMMAND_WHEEL, false)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


# --- giving ---


## Gives a call by id, the same path as a wheel pick or a direct key: a main slot, a horn pattern
## or an extinguisher. Horn and Use extinguisher open their page instead.
func give(id: StringName) -> void:
	if CrewCommands.PAGES.has(id):
		_open(CrewCommands.PAGES[id], false)
		return
	if CrewCommands.is_horn(id):
		Events.sound_signal.emit(id)
		if horn != null:
			horn.play(id)
		if caption != null:
			caption.show_horn(CrewCommands.PATTERNS[id])
	else:
		Events.crew_command.emit(id)
		if caption != null:
			caption.show_call(tr(CrewCommands.caption_key(id)))
		Cues.play(&"crew_call")
		_effect(id)
	close()
	given.emit(id)


func _effect(id: StringName) -> void:
	match id:
		&"let_go":
			var a: AnchorScript = boat.anchor if boat != null else null
			if a != null and a.state == AnchorScript.State.UP:
				a.cmd_tap()
		&"rig_emergency_tiller":
			var s: Object = _systems()
			if s != null and s.has_method(&"rig_emergency_tiller"):
				s.call(&"rig_emergency_tiller")
		&"extinguisher_b", &"extinguisher_abc":
			var s: Object = _systems()
			if s != null and s.has_method(&"use_extinguisher"):
				s.call(&"use_extinguisher", id)


## Ticket 60's BoatSystems (World.boat_systems), or null before it exists.
func _systems() -> Object:
	if world == null or not &"boat_systems" in world:
		return null
	return world.get(&"boat_systems") as Object


# --- opening and picking ---


func _open(pg: StringName, held: bool) -> void:
	page = pg
	highlighted = -1
	_held = held
	_mouse = false
	if not open:
		open = true
		InputRouter.request_context(InputRouter.Context.COMMAND_WHEEL, true)
	visible = true
	queue_redraw()


## Closes the wheel with nothing (more) given.
func close() -> void:
	var was: bool = open
	open = false
	page = &"main"
	highlighted = -1
	_held = false
	if was:
		InputRouter.request_context(InputRouter.Context.COMMAND_WHEEL, false)
	queue_redraw()


func ids() -> Array[StringName]:
	return CrewCommands.page_ids(page)


## The wedge a direction points at (0 = up, clockwise) among n wedges; -1 under min_len.
static func index_for(v: Vector2, n: int, min_len: float = PICK_MIN) -> int:
	if v.length() < min_len or n <= 0:
		return -1
	var deg: float = fposmod(rad_to_deg(atan2(v.x, -v.y)), 360.0)
	return roundi(deg / (360.0 / n)) % n


## Gives the highlighted wedge of the open page; false when none is highlighted.
func pick() -> bool:
	if not open or highlighted < 0 or highlighted >= ids().size():
		return false
	give(ids()[highlighted])
	return true


func _on_command(name: StringName) -> void:
	match name:
		&"wheel_open":
			if not open:
				_open(&"main", true)
			else:
				_held = true  # L3 again on a page: its release picks
		&"wheel_release":
			if not open:
				return
			var was_held: bool = _held
			_held = false
			if not pick() and page == &"main" and was_held:
				close()  # "Release to cancel"
		&"wheel_accept":
			if open and (page != &"main" or not _held):
				pick()
		&"wheel_back":
			if not open:
				return
			if page != &"main":
				page = &"main"
				highlighted = -1
				queue_redraw()
			else:
				close()
		_:
			if String(name).begins_with("command_"):
				_direct(int(String(name).trim_prefix("command_")) - 1)


## A direct key: slot n of the main page, or option n of an open horn / extinguisher page.
func _direct(n: int) -> void:
	if open and page != &"main":
		if n >= 0 and n < ids().size():
			give(ids()[n])
		return
	if n >= 0 and n < CrewCommands.IDS.size():
		give(CrewCommands.IDS[n])


func _on_context_changed(ctx: InputRouter.Context) -> void:
	if open and ctx == InputRouter.Context.MENUS:
		close()  # the pause menu (or help) took over: nothing given


func _input(event: InputEvent) -> void:
	if not open:
		return
	var mm := event as InputEventMouseMotion
	if mm != null:
		_mouse = true
		_set_highlight(index_for(mm.position - _centre(), ids().size(), MOUSE_DEAD_PX))
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		_set_highlight(index_for(mb.position - _centre(), ids().size(), MOUSE_DEAD_PX))
		pick()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	step(delta)


## Reads the right stick into the highlight and runs the open / close animation.
func step(dt: float) -> void:
	if open:
		var stick: Vector2 = InputRouter.wheel_stick()
		if stick.length() >= 0.2:
			_mouse = false
		if not _mouse:
			_set_highlight(index_for(stick, ids().size()))
	var target: float = 1.0 if open else 0.0
	_anim = move_toward(_anim, target, dt / ANIM_S)
	visible = _anim > 0.0 or open
	modulate.a = _anim
	pivot_offset = size * 0.5
	scale = Vector2.ONE * lerpf(CLOSED_SCALE, 1.0, _anim)


func _set_highlight(i: int) -> void:
	if i != highlighted:
		highlighted = i
		queue_redraw()


func _centre() -> Vector2:
	return size * 0.5


# --- drawing ---


func _draw() -> void:
	var c: Vector2 = _centre()
	var list: Array[StringName] = ids()
	var n: int = list.size()
	var step_a: float = TAU / n
	var keys: bool = InputRouter.last_device() == Glyphs.DEVICE_KEYBOARD
	for i: int in n:
		var mid: float = i * step_a - PI * 0.5  # screen angle; slot 0 at the top
		var hi: bool = i == highlighted
		draw_colored_polygon(_wedge(c, mid, step_a), GOLD if hi else PANEL)
		_draw_label(c + Vector2.from_angle(mid) * _label_r(n), list[i], n, hi)
		if keys:
			var kt: String = KEY_TEXT[i] if page == &"main" else str(i + 1)
			var na: float = mid if n > 6 else mid - step_a * 0.35  # pages: beside the label
			var kp: Vector2 = c + Vector2.from_angle(na) * R_NUMBER
			_text_c(kt, kp, &"bold", NUMBER_PX, DARK if hi else HudStyle.MUTED)
	draw_circle(c, R_IN - GAP_PX, CENTRE, true, -1.0, true)
	_draw_centre(c)
	_draw_hints(c)


func _label_r(n: int) -> float:
	return R_LABEL if n > 2 else (R_IN + R_OUT) * 0.5


## One wedge as a polygon, with a 1 px gap to its neighbours at every radius.
func _wedge(c: Vector2, mid: float, step_a: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var seg: int = maxi(6, ceili(step_a / 0.05))
	var go: float = GAP_PX * 0.5 / R_OUT
	var gi: float = GAP_PX * 0.5 / R_IN
	for k: int in seg + 1:
		var a: float = lerpf(mid - step_a * 0.5 + go, mid + step_a * 0.5 - go, float(k) / seg)
		pts.append(c + Vector2.from_angle(a) * R_OUT)
	for k: int in seg + 1:
		var a: float = lerpf(mid + step_a * 0.5 - gi, mid - step_a * 0.5 + gi, float(k) / seg)
		pts.append(c + Vector2.from_angle(a) * R_IN)
	return pts


func _draw_label(at: Vector2, id: StringName, n: int, hi: bool) -> void:
	var col: Color = DARK if hi else HudStyle.TEXT
	var lines: Array[String] = wrap_text(
		tr(CrewCommands.label_key(id)), float(LABEL_W.get(n, 74.0))
	)
	var lh: float = LABEL_PX + 2.0
	var marks: bool = CrewCommands.is_horn(id)
	var h: float = lines.size() * lh + (12.0 if marks else 0.0)
	var y: float = at.y - h * 0.5 + lh * 0.5
	for s: String in lines:
		_text_c(s, Vector2(at.x, y), &"bold", LABEL_PX, col)
		y += lh
	if marks:
		_draw_pattern(Vector2(at.x, y + 1.0), CrewCommands.PATTERNS[id], col)


## A horn pattern centred on at: a bar per prolonged blast, a dot per short one.
func _draw_pattern(at: Vector2, blasts: Array, col: Color) -> void:
	var w: float = 0.0
	for b: Variant in blasts:
		w += (16.0 if bool(b) else 7.0) + 4.0
	var x: float = at.x - (w - 4.0) * 0.5
	for b: Variant in blasts:
		if bool(b):
			draw_rect(Rect2(x, at.y - 2.5, 16.0, 5.0), col)
			x += 20.0
		else:
			draw_circle(Vector2(x + 3.5, at.y), 3.5, col, true, -1.0, true)
			x += 11.0


func _draw_centre(c: Vector2) -> void:
	var t: String
	if highlighted >= 0 and highlighted < ids().size():
		t = tr(CrewCommands.name_key(ids()[highlighted]))
	elif page == &"main":
		t = tr("CREW_RELEASE_CANCEL") if _held else tr("CREW_WHEEL_TITLE")
	else:
		t = tr("CREW_PAGE_" + String(page).to_upper())
	var lines: Array[String] = wrap_text(t, R_IN * 2.0 - 18.0, CENTRE_PX, &"semibold")
	var lh: float = CENTRE_PX + 2.0
	var y: float = c.y - (lines.size() - 1) * lh * 0.5
	for s: String in lines:
		_text_c(s, Vector2(c.x, y), &"semibold", CENTRE_PX, HudStyle.TEXT)
		y += lh


## Under the ring: the horn page's meaning line, then the controls.
func _draw_hints(c: Vector2) -> void:
	var y: float = c.y + R_OUT + HINT_GAP
	var m: String = ""
	if page == &"horn" and highlighted >= 0:
		m = tr(CrewCommands.meaning_key(ids()[highlighted]))
	var hints: Array = []
	if page == &"main" and _held:
		hints = [[&"command_wheel", tr("CREW_HINT_RELEASE")]]
	elif page == &"main":
		hints = [[&"engine", tr("CREW_HINT_CHOOSE")], [&"reef_out", tr("CREW_HINT_CLOSE")]]
	else:
		hints = [[&"engine", tr("CREW_HINT_CHOOSE")], [&"reef_out", tr("CREW_HINT_BACK")]]
	var hw: float = ToolWheel.hint_row_width(hints, HINT_PX, GLYPH_PX)
	var f: Font = HudStyle.font(&"medium")
	var mw: float = f.get_string_size(m, HORIZONTAL_ALIGNMENT_LEFT, -1, HINT_PX).x
	var line_h: float = HINT_PX + 12.0
	var h: float = GLYPH_PX + 12.0 + (line_h if m != "" else 0.0)
	var w: float = maxf(hw, mw) + 28.0
	var box := Rect2(c.x - w * 0.5, y - GLYPH_PX * 0.5 - 6.0, w, h)
	draw_style_box(HudStyle.panel(PANEL, 10), box)  # readable over a white deck or sail
	if m != "":
		_text_c(m, Vector2(c.x, y), &"medium", HINT_PX, HudStyle.TEXT)
		y += line_h
	ToolWheel.draw_hint_row(
		self, Vector2(c.x - hw * 0.5, y - GLYPH_PX * 0.5), hints, HINT_PX, GLYPH_PX
	)


## Text centred on at (at.y is the line's middle).
func _text_c(s: String, at: Vector2, kind: StringName, px: int, col: Color) -> void:
	var f: Font = HudStyle.font(kind)
	var w: float = f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var base: float = at.y + (f.get_ascent(px) - f.get_descent(px)) * 0.5
	draw_string(f, Vector2(at.x - w * 0.5, base), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


## Greedy word wrap to max_w pixels.
static func wrap_text(
	s: String, max_w: float, px: int = LABEL_PX, kind: StringName = &"bold"
) -> Array[String]:
	var f: Font = HudStyle.font(kind)
	var out: Array[String] = []
	var line: String = ""
	for word: String in s.split(" ", false):
		var tryl: String = word if line == "" else line + " " + word
		if line != "" and f.get_string_size(tryl, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > max_w:
			out.append(line)
			line = word
		else:
			line = tryl
	if line != "":
		out.append(line)
	return out
