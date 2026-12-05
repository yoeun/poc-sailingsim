## Instruments: speed, wind, heel, sail trim, a wind rose and event messages.
extends CanvasLayer

var boat  # boat.gd
var wind  # wind.gd
var weather  # weather.gd

var _info: Label
var _msg: Label
var _help: Label
var _rose: WindRose
var _msg_left := 0.0
var _menu: PanelContainer
var _time_btn: Button
var _weather_btn: Button
var _clock_btn: Button
var _auto_btn: Button
var _help_btn: Button
var _resume_btn: Button

const HELP := """CONTROLS            Keyboard        Steam Deck
Auto mode on / off  P               Click left stick
Helm                A / D           Left stick
Trim / ease main    W / S           R2 / R1
Trim / ease jib     E / Q           L2 / L1
Furl / unfurl jib   J               Y
Reef / shake out    R / F           X / B
Engine on / off     M               A
Throttle step       Up / Down       D-pad up / down
Drop / raise anchor N               D-pad left
Orbit / tilt camera right drag     Right stick
Reset camera        C / mid click   Click right stick
Zoom                - / = / wheel   Right stick up / down
Boat-up / north-up  Tab             View
Wind speed (test)   [ / ]
Wind direction      , / .
Weather (cycle)     K               Menu > Weather
Time of day (skip)  T               Menu > Time of day
Pause menu          Esc             Menu
  (time speed, weather, time of day, auto mode, controls)
Help                H               Menu > Controls"""


func _ready() -> void:
	_info = _label(18)
	_info.position = Vector2(16, 12)
	_msg = _label(26)
	_msg.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_msg.position.y = 60
	_help = _label(15)
	_help.text = HELP
	_help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	_rose = WindRose.new()
	_rose.boat = boat
	_rose.custom_minimum_size = Vector2(240, 240)
	add_child(_rose)
	_rose.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_rose.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_rose.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	boat.event_message.connect(_on_message)
	_build_menu()
	process_mode = Node.PROCESS_MODE_ALWAYS  # the pause menu works while the world is paused


## Pause menu: time speed, auto mode and the controls overlay. Navigate with the
## D-pad or arrow keys, A or Enter to choose, Menu or Esc to close.
func _build_menu() -> void:
	_menu = PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.03, 0.1, 0.15, 0.9)
	bg.set_corner_radius_all(16)
	bg.set_content_margin_all(24)
	_menu.add_theme_stylebox_override("panel", bg)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_menu.add_child(box)
	var title := Label.new()
	title.text = "Paused"
	title.add_theme_font_size_override("font_size", 32)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_resume_btn = _menu_button(box, "Resume", _toggle_menu)
	_time_btn = _menu_button(box, "", _cycle_time)
	_weather_btn = _menu_button(box, "", _cycle_weather)
	_clock_btn = _menu_button(box, "", _skip_clock)
	_auto_btn = _menu_button(box, "", _toggle_auto)
	_help_btn = _menu_button(box, "", _toggle_help)
	add_child(_menu)
	_menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_menu.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	_menu.visible = false


func _menu_button(box: VBoxContainer, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(340, 52)
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(action)
	box.add_child(b)
	return b


func _refresh_menu() -> void:
	_time_btn.text = "Time speed: x%d" % int(Engine.time_scale)
	_weather_btn.text = "Weather: %s" % weather.mode_text()
	_clock_btn.text = "Time of day: %s  (skip ahead)" % weather.clock_text()
	_auto_btn.text = "Auto mode: %s" % ("on" if boat.autopilot.active else "off")
	_help_btn.text = "Controls: %s" % ("shown" if _help.visible else "hidden")
	_menu.reset_size()


func _toggle_menu() -> void:
	var open := not _menu.visible
	_menu.visible = open
	get_tree().paused = open
	if open:
		_refresh_menu()
		_resume_btn.grab_focus()


func _cycle_time() -> void:
	Engine.time_scale = 1.0 if Engine.time_scale >= 8.0 else Engine.time_scale * 2.0
	_refresh_menu()


func _cycle_weather() -> void:
	weather.cycle_mode()
	_refresh_menu()


func _skip_clock() -> void:
	weather.skip_time()
	_refresh_menu()


func _toggle_auto() -> void:
	boat.autopilot.toggle()
	_refresh_menu()


func _toggle_help() -> void:
	_help.visible = not _help.visible
	_refresh_menu()


func _label(font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", Color(1, 1, 1))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 6)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Menlo", "DejaVu Sans Mono", "Consolas", "monospace"])
	l.add_theme_font_override("font", mono)
	add_child(l)
	return l


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu"):
		_toggle_menu()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_help") and not _menu.visible:
		_help.visible = not _help.visible


func _on_message(text: String) -> void:
	_msg.text = text
	_msg_left = 3.5


func _process(delta: float) -> void:
	_msg_left -= delta
	_msg.modulate.a = clampf(_msg_left, 0.0, 1.0)
	_info.text = _info_text()
	_rose.queue_redraw()


static func _side(a: float) -> String:
	if absf(a) < 0.01:
		return ""
	return "stbd" if a > 0.0 else "port"


static func _point_of_sail(twa: float) -> String:
	var a := absf(rad_to_deg(twa))
	if a < 38.0:
		return "No-go zone"
	if a < 55.0:
		return "Close hauled"
	if a < 75.0:
		return "Close reach"
	if a < 110.0:
		return "Beam reach"
	if a < 155.0:
		return "Broad reach"
	return "Running"


static func _trim(alpha: float, furled: bool) -> String:
	if furled:
		return "furled"
	var a := rad_to_deg(alpha)
	if a < 3.0:
		return "LUFFING - trim in"
	if a > 28.0:
		return "STALLED - ease out"
	if a > 20.0:
		return "a bit tight"
	return "drawing well"


func _info_text() -> String:
	var b = boat
	var reefs: Array[String] = ["full", "reef 1", "reef 2"]
	var auto_line := "MANUAL  (P / L3 for auto mode)"
	if b.autopilot != null and b.autopilot.active:
		auto_line = "AUTO  course %03d  %s  (steer to change course)" % [int(rad_to_deg(b.autopilot.course)) % 360, b.autopilot.mode]
	var lines: Array[String] = [
		auto_line,
		"SOG %4.1f kn   HDG %03d   VMG %4.1f kn" % [b.sog_kn, int(rad_to_deg(b.heading)) % 360, b.vmg_kn],
		"TWS %4.1f kn   TWA %3d %s  (%s)" % [b.tws, int(absf(rad_to_deg(b.twa))), _side(b.twa), _point_of_sail(b.twa)],
		"AWS %4.1f kn   AWA %3d %s" % [b.aws, int(absf(rad_to_deg(b.awa))), _side(b.awa)],
		"Heel %2d %s   Leeway %3.1f   Rudder %2d %s" % [int(absf(rad_to_deg(b.heel))), _side(b.heel), absf(rad_to_deg(b.leeway)), int(absf(rad_to_deg(b.rudder))), _side(b.rudder)],
		"Main  sheet %3d%%  %-6s  %s" % [int(b.main_sheet * 100.0), reefs[b.reef_level], _trim(b.main_alpha, false)],
		"Jib   sheet %3d%%  out %3d%%  %s" % [int(b.jib_sheet * 100.0), int(b.jib_furl * 100.0), _trim(b.jib_alpha, b.jib_furl < 0.05)],
		"Engine %s" % (b.throttle_name() if b.engine_on else "off"),
		"Anchor %s" % _anchor_text(b),
		"Wind %4.1f kn from %03d   time x%d" % [wind.base_speed * 1.94384, int(wind.base_from_deg), int(Engine.time_scale)],
		"%s   %s" % [weather.clock_text(), weather.weather_name()],
	]
	return "\n".join(lines)


static func _anchor_text(b) -> String:
	var state: int = b.anchor_state
	if state == 0:
		return "up"
	if state == 1:
		return "going down, %d m out" % int(b.rode)
	if state == 3:
		return "coming up, %d m out" % int(b.rode)
	var t := "set, %d m out, scope %.1f:1" % [int(b.rode), b.rode / b.depth]
	if b.anchor_dragging:
		t += "  DRAGGING"
	return t


## Boat-up instrument: true and apparent wind, no-go zone, boom and jib.
class WindRose extends Control:
	var boat

	func _draw() -> void:
		if boat == null:
			return
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.4
		draw_circle(c, r + 14.0, Color(0, 0, 0, 0.4))
		draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.5), 2.0)
		# No-go zone around the true wind
		var nogo := PackedVector2Array([c])
		for i in 9:
			var a: float = boat.twa + deg_to_rad(-40.0 + 10.0 * i)
			nogo.append(c + Vector2(sin(a), -cos(a)) * r)
		draw_colored_polygon(nogo, Color(1.0, 0.3, 0.3, 0.18))
		# Hull
		var hull := PackedVector2Array([
			c + Vector2(0, -r * 0.45), c + Vector2(r * 0.13, -r * 0.05), c + Vector2(r * 0.11, r * 0.4),
			c + Vector2(-r * 0.11, r * 0.4), c + Vector2(-r * 0.13, -r * 0.05),
		])
		draw_colored_polygon(hull, Color(0.95, 0.95, 0.95, 0.9))
		# Boom and jib
		var mast := c + Vector2(0, -r * 0.06)
		draw_line(mast, mast + Vector2(sin(boat.boom), cos(boat.boom)) * r * 0.42, Color(0.95, 0.35, 0.2), 3.0)
		if boat.jib_furl > 0.03:
			var bow := c + Vector2(0, -r * 0.45)
			draw_line(bow, bow + Vector2(sin(boat.jib_angle), cos(boat.jib_angle)) * r * 0.48 * boat.jib_furl, Color(0.3, 0.9, 0.95), 3.0)
		_arrow(c, r, boat.twa, Color(0.45, 0.7, 1.0), "TW")
		_arrow(c, r * 0.82, boat.awa, Color(1.0, 0.85, 0.3), "AW")

	func _arrow(c: Vector2, r: float, ang: float, col: Color, txt: String) -> void:
		var dir := Vector2(sin(ang), -cos(ang))
		var perp := Vector2(-dir.y, dir.x)
		var tail := c + dir * r * 1.05
		var tip := c + dir * r * 0.62
		draw_line(tail, tip, col, 3.0)
		draw_colored_polygon(PackedVector2Array([
			tip, tip + (dir * 0.14 + perp * 0.07) * r, tip + (dir * 0.14 - perp * 0.07) * r,
		]), col)
		draw_string(ThemeDB.fallback_font, tail + dir * 14.0 + Vector2(-9, 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
