class_name SystemsOverlay
extends Control
## The Systems overlay (#85): one panel over the HUD's left column with the boat's
## switches in groups (Electrical, Radio, Water, Seacocks, Engine, Steering, Safety). Menu held
## 0.6 s (`systems_overlay`) or the pause menu's "Systems" opens it in Cruise and Learn; B or
## Menu closes it. Time keeps running and the boat keeps its sticks, triggers and bumpers
## (InputRouter's SYSTEMS context): the D-pad moves and changes rows, A toggles (held on the
## manual pump), arrows / Enter / Esc and mouse clicks on the keyboard. World adds it to the HUD.

signal opened
signal closed

const PANEL_POS := Vector2(24.0, 90.0)
const PANEL_SIZE := Vector2(480.0, 620.0)
const BG := Color("#10202cee")
const GOLD := Color("#e2b33c")
const TEXT := Color("#f2f5f7")
const GREY := Color("#9fb0bc")
const ON := Color("#9ee6a6")
const OFF := Color("#b8c7d1")
const WARN := Color("#e0463a")
const CHIP_BG := Color("#23394a")
const SEL_BG := Color(0.886, 0.702, 0.235, 0.16)
const PAD: float = 18.0
const TITLE_H: float = 46.0
const HINT_H: float = 34.0
const HEADER_H: float = 30.0
const ROW_H: float = 32.0
const EXPL_GAP: float = 4.0
const TITLE_PX: int = 22
const HEADER_PX: int = 13
const ROW_PX: int = 16
const CHIP_PX: int = 14
const EXPL_PX: int = 13
const CHIP_W: float = 118.0
const CHIP_H: float = 22.0
const GLYPH_PX: float = 20.0
const STROKE_HZ: float = 1.5  # the manual pump's stroke animation
const GROUPS: Array[StringName] = [
	&"electrical", &"radio", &"water", &"seacocks", &"engine", &"steering", &"safety"
]

var systems: BoatSystems
var hud: Hud  # its left column hides while open
var pause_menu: PauseMenu  # the "Systems" item closes it first
var is_open: bool = false
var selected: int = 0  # index into rows() of a selectable row
var scroll: float = 0.0
## The manual pump row's hold is polled from the devices (off in tests that drive it).
var poll_pump_keys: bool = true

var _rows: Array[Dictionary] = []  # { kind: &"header" / &"row", id, group }
var _anim_t: float = 0.0


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	position = PANEL_POS
	size = PANEL_SIZE
	_rows = build_rows()
	selected = _first_selectable()
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)
	PauseMenu.register_item(
		&"systems",
		"PAUSE_SYSTEMS",
		15,
		open_from_pause,
		Callable(),
		Callable(),
		Callable(),
		PauseMenu.PAGE_BOAT
	)


func _exit_tree() -> void:
	if InputRouter.command.is_connected(_on_command):
		InputRouter.command.disconnect(_on_command)
	PauseMenu.unregister_item(&"systems")
	if is_open:
		_release_pump()
		InputRouter.request_context(InputRouter.Context.SYSTEMS, false)


## Every line of the list in order: group headers and their rows.
static func build_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var electrical: Array = [&"battery"]
	electrical.append_array(BoatSystems.BREAKERS)
	var ids: Dictionary = {
		&"electrical": electrical,
		&"radio": [&"vhf_channel", &"radio_check"],
		&"water": [&"bilge", &"electric_pump", &"manual_pump"],
		&"seacocks": BoatSystems.SEACOCKS.duplicate(),
		&"engine": [&"fuel"],
		&"steering": [&"tiller"],
		&"safety": [&"extinguisher_b", &"extinguisher_abc"],
	}
	for g: StringName in GROUPS:
		out.append({"kind": &"header", "id": g, "group": g})
		for id: Variant in ids[g]:
			out.append({"kind": &"row", "id": StringName(id), "group": g})
	return out


func rows() -> Array[Dictionary]:
	return _rows


func selected_id() -> StringName:
	return _rows[selected]["id"] if selected >= 0 and selected < _rows.size() else &""


# --- open and close ---


func open() -> void:
	if is_open or systems == null:
		return
	is_open = true
	visible = true
	InputRouter.request_context(InputRouter.Context.SYSTEMS, true)
	if hud != null:
		hud.systems_open = true
	_keep_visible()
	queue_redraw()
	opened.emit()


func close() -> void:
	if not is_open:
		return
	_release_pump()
	is_open = false
	visible = false
	InputRouter.request_context(InputRouter.Context.SYSTEMS, false)
	if hud != null:
		hud.systems_open = false
	Cues.play(&"ui_back")
	closed.emit()


## The pause menu's "Systems": closes the menu, then opens the overlay.
func open_from_pause() -> void:
	if pause_menu != null:
		pause_menu.close()
	open()


## Selects the first row of a group (and scrolls it into view).
func select_group(group: StringName) -> void:
	for i: int in _rows.size():
		if _rows[i]["kind"] == &"header" and _rows[i]["id"] == group:
			selected = i + 1
			scroll = _row_top(i)
			_keep_visible()
			queue_redraw()
			return


# --- input ---


func _on_command(name: StringName) -> void:
	if name == &"systems_overlay":
		open()
		return
	if not is_open:
		return
	match name:
		&"systems_close":
			close()
		&"systems_up":
			move(-1)
		&"systems_down":
			move(1)
		&"systems_left":
			change(-1)
		&"systems_right":
			change(1)
		&"systems_accept":
			activate()


## Moves the selection by dir selectable rows.
func move(dir: int) -> void:
	var i: int = selected
	while true:
		i += dir
		if i < 0 or i >= _rows.size():
			return
		if _rows[i]["kind"] == &"row":
			break
	_release_pump()
	selected = i
	Cues.play(&"ui_click")
	_keep_visible()
	queue_redraw()


## D-pad left / right on the selected row: steps a value (switches: left off, right on).
func change(dir: int) -> void:
	var id: StringName = selected_id()
	var s: BoatSystems = systems
	if s == null:
		return
	if id == &"battery":
		s.set_battery(
			clampi(int(s.battery) + dir, 0, BoatSystems.Battery.BOTH) as BoatSystems.Battery
		)
	elif id == &"vhf_channel":
		s.step_vhf_channel(dir)
	elif BoatSystems.BREAKERS.has(id):
		s.set_breaker(id, dir > 0)
	elif BoatSystems.SEACOCKS.has(id):
		s.set_seacock(id, dir > 0)
	elif id == &"fuel":
		s.set_fuel(dir > 0)
	elif id == &"electric_pump":
		s.set_electric_pump(dir > 0)
	else:
		return
	Cues.play(&"ui_click")
	queue_redraw()


## A on the selected row: toggles, cycles, calls, rigs or discharges; on the manual pump it
## pumps while A stays held.
func activate() -> void:
	var id: StringName = selected_id()
	var s: BoatSystems = systems
	if s == null:
		return
	match id:
		&"battery":
			s.set_battery(((int(s.battery) + 1) % 4) as BoatSystems.Battery)
		&"vhf_channel":
			var chs: PackedInt32Array = s.cfg.vhf_channels
			s.set_vhf_channel(chs[(chs.find(s.vhf_channel) + 1) % chs.size()])
		&"radio_check":
			s.radio_check()
		&"bilge":
			return
		&"electric_pump":
			s.set_electric_pump(not s.electric_pump_auto)
		&"manual_pump":
			s.manual_pump_held = true
		&"fuel":
			s.set_fuel(not s.fuel_open)
		&"tiller":
			s.rig_emergency_tiller()
		&"extinguisher_b", &"extinguisher_abc":
			s.use_extinguisher(id)
		_:
			if BoatSystems.BREAKERS.has(id):
				s.set_breaker(id, not bool(s.breakers[id]))
			elif BoatSystems.SEACOCKS.has(id):
				s.set_seacock(id, not bool(s.seacocks[id]))
	Cues.play(&"ui_click")
	queue_redraw()


func _release_pump() -> void:
	if systems != null:
		systems.manual_pump_held = false


func _input(event: InputEvent) -> void:
	if not is_open:
		return
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_LEFT:
			change(-1)
		KEY_RIGHT:
			change(1)
		KEY_ENTER, KEY_KP_ENTER:
			activate()
			get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or not is_open:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		var d: float = -ROW_H if mb.button_index == MOUSE_BUTTON_WHEEL_UP else ROW_H
		scroll = clampf(scroll + d, 0.0, _max_scroll())
		queue_redraw()
	elif mb.button_index == MOUSE_BUTTON_LEFT:
		var i: int = row_at(mb.position)
		if i >= 0:
			if i != selected:
				_release_pump()
				selected = i
			activate()
	accept_event()


## The selectable row under a panel-local point, or -1.
func row_at(p: Vector2) -> int:
	if p.y < TITLE_H or p.y > PANEL_SIZE.y - HINT_H:
		return -1
	var y: float = TITLE_H - scroll
	for i: int in _rows.size():
		var h: float = _row_h(i)
		if p.y >= y and p.y < y + h:
			return i if _rows[i]["kind"] == &"row" else -1
		y += h
	return -1


func _process(delta: float) -> void:
	if not is_open:
		return
	_anim_t += delta
	if systems != null and systems.manual_pump_held and poll_pump_keys:
		var held: bool = (
			Input.is_action_pressed(&"engine")
			or Input.is_key_pressed(KEY_ENTER)
			or Input.is_key_pressed(KEY_KP_ENTER)
			or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		)
		if not held or selected_id() != &"manual_pump":
			_release_pump()
	queue_redraw()


# --- layout ---


func _first_selectable() -> int:
	for i: int in _rows.size():
		if _rows[i]["kind"] == &"row":
			return i
	return -1


func _row_h(i: int) -> float:
	if _rows[i]["kind"] == &"header":
		return HEADER_H
	var h: float = ROW_H
	if i == selected or _extra_line(i) != "":
		h += _expl_h(i)
	return h


func _expl_h(i: int) -> float:
	var t: String = _expl_text(i)
	if t == "":
		return 0.0
	var f: Font = HudStyle.font(&"regular")
	var w: float = PANEL_SIZE.x - PAD * 2.0 - 12.0
	return f.get_multiline_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, w, EXPL_PX).y + EXPL_GAP


## The grey line under a row: its explanation when selected, plus the radio reply.
func _expl_text(i: int) -> String:
	var parts: Array[String] = []
	if i == selected:
		parts.append(tr("SYS_EXPL_" + String(_rows[i]["id"]).to_upper()))
	var extra: String = _extra_line(i)
	if extra != "":
		parts.append(extra)
	return "\n".join(parts)


func _extra_line(i: int) -> String:
	if systems != null and _rows[i]["id"] == &"radio_check" and systems.radio_reply != "":
		return systems.radio_reply
	return ""


func _row_top(index: int) -> float:
	var y: float = 0.0
	for i: int in index:
		y += _row_h(i)
	return y


func _list_h() -> float:
	return PANEL_SIZE.y - TITLE_H - HINT_H


func _max_scroll() -> float:
	return maxf(0.0, _row_top(_rows.size()) - _list_h())


## Scrolls so the selected row (and its group header when it is the group's first row) shows.
func _keep_visible() -> void:
	if selected < 0:
		return
	var top: float = _row_top(selected)
	if selected > 0 and _rows[selected - 1]["kind"] == &"header":
		top -= HEADER_H
	var bottom: float = _row_top(selected) + _row_h(selected)
	if top < scroll:
		scroll = top
	elif bottom > scroll + _list_h():
		scroll = bottom - _list_h()
	scroll = clampf(scroll, 0.0, _max_scroll())


# --- values ---


## [chip text, colour] for a row.
func value_of(id: StringName) -> Array:
	var s: BoatSystems = systems
	if s == null:
		return ["", OFF]
	if BoatSystems.BREAKERS.has(id):
		return _switch(bool(s.breakers[id]), "SYS_ON", "SYS_OFF")
	if BoatSystems.SEACOCKS.has(id):
		return _switch(bool(s.seacocks[id]), "SYS_OPEN", "SYS_CLOSED")
	if id == &"tiller" or String(id).begins_with("extinguisher_"):
		return _safety_value(id)
	var out: Array = ["", OFF]
	match id:
		&"battery":
			var keys: Array[String] = [
				"SYS_OFF", "SYS_BATTERY_1", "SYS_BATTERY_2", "SYS_BATTERY_BOTH"
			]
			out = [tr(keys[int(s.battery)]), ON if s.battery_on else OFF]
		&"vhf_channel":
			out = [tr("SYS_CHANNEL") % BoatSystems.channel_text(s.vhf_channel), TEXT]
		&"radio_check":
			out = [tr("SYS_CALLING") if s.radio_pending else tr("SYS_CALL"), TEXT]
		&"bilge":
			var f: float = bilge_fraction()
			out = ["%d%%" % roundi(f * 100.0), WARN if f > 0.5 else TEXT]
		&"electric_pump":
			out = _switch(s.electric_pump_auto, "SYS_AUTO", "SYS_OFF")
		&"manual_pump":
			out = [tr("SYS_PUMPING") if s.manual_pump_held else tr("SYS_HOLD_A"), TEXT]
		&"fuel":
			out = _switch(s.fuel_open, "SYS_OPEN", "SYS_CLOSED")
	return out


## The tiller and extinguisher chips.
func _safety_value(id: StringName) -> Array:
	var s: BoatSystems = systems
	if id == &"tiller":
		match s.tiller:
			BoatSystems.Tiller.RIGGING:
				return [tr("SYS_RIGGING") % ceili(s.tiller_left_s() - 1e-6), GOLD]
			BoatSystems.Tiller.RIGGED:
				return [tr("SYS_RIGGED"), ON]
		return [tr("SYS_STOWED"), OFF]
	var k := StringName(String(id).trim_prefix("extinguisher_"))
	if s.discharging(k):
		return [tr("SYS_DISCHARGING"), GOLD]
	var full: bool = bool(s.extinguishers[k])
	return [tr("SYS_FULL") if full else tr("SYS_EMPTY"), ON if full else WARN]


func _switch(on: bool, on_key: String, off_key: String) -> Array:
	return [tr(on_key) if on else tr(off_key), _c(on)]


static func _c(on: bool) -> Color:
	return ON if on else OFF


func bilge_fraction() -> float:
	if systems == null or systems.hull == null:
		return 0.0
	return clampf(systems.hull.water_l / HullState.WATER_CAP_L, 0.0, 1.0)


# --- drawing ---


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, PANEL_SIZE)
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	sb.border_color = GOLD
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	draw_style_box(sb, r)
	var bold: Font = HudStyle.font(&"semibold")
	var title_base: float = PAD + bold.get_ascent(TITLE_PX) - 4.0
	draw_string(
		bold,
		Vector2(PAD, title_base),
		tr("SYS_TITLE"),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		TITLE_PX,
		GOLD
	)
	draw_line(
		Vector2(PAD, TITLE_H - 4.0), Vector2(PANEL_SIZE.x - PAD, TITLE_H - 4.0), Color(GOLD, 0.35)
	)
	var y: float = TITLE_H - scroll
	var top: float = TITLE_H
	var bottom: float = PANEL_SIZE.y - HINT_H
	for i: int in _rows.size():
		var h: float = _row_h(i)
		if y >= top - 2.0 and y + h <= bottom + 2.0:
			if _rows[i]["kind"] == &"header":
				_draw_header(i, y)
			else:
				_draw_row(i, y, h)
		y += h
	_draw_scrollbar()
	_draw_hint()


func _draw_header(i: int, y: float) -> void:
	var f: Font = HudStyle.font(&"semibold")
	var t: String = tr("SYS_GROUP_" + String(_rows[i]["id"]).to_upper()).to_upper()
	var base: float = y + HEADER_H - 9.0
	draw_string(f, Vector2(PAD, base), t, HORIZONTAL_ALIGNMENT_LEFT, -1, HEADER_PX, GOLD)
	var tw: float = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, HEADER_PX).x
	var ly: float = base - 4.0
	draw_line(Vector2(PAD + tw + 8.0, ly), Vector2(PANEL_SIZE.x - PAD, ly), Color(GOLD, 0.25))


func _draw_row(i: int, y: float, h: float) -> void:
	var id: StringName = _rows[i]["id"]
	if i == selected:
		draw_rect(Rect2(PAD - 8.0, y + 1.0, PANEL_SIZE.x - PAD * 2.0 + 16.0, h - 2.0), SEL_BG)
		draw_rect(Rect2(PAD - 8.0, y + 1.0, 3.0, h - 2.0), GOLD)
	var f: Font = HudStyle.font(&"medium")
	var base: float = y + (ROW_H + f.get_ascent(ROW_PX) - f.get_descent(ROW_PX)) * 0.5
	var name_t: String = tr("SYS_ROW_" + String(id).to_upper())
	draw_string(f, Vector2(PAD + 4.0, base), name_t, HORIZONTAL_ALIGNMENT_LEFT, -1, ROW_PX, TEXT)
	var chip := Rect2(PANEL_SIZE.x - PAD - CHIP_W, y + (ROW_H - CHIP_H) * 0.5, CHIP_W, CHIP_H)
	if id == &"bilge":
		_draw_bilge(chip)
	else:
		_draw_chip(id, chip)
	var expl: String = _expl_text(i) if h > ROW_H else ""
	if expl != "":
		var rf: Font = HudStyle.font(&"regular")
		var w: float = PANEL_SIZE.x - PAD * 2.0 - 12.0
		var ey: float = y + ROW_H - 4.0 + rf.get_ascent(EXPL_PX)
		draw_multiline_string(
			rf, Vector2(PAD + 4.0, ey), expl, HORIZONTAL_ALIGNMENT_LEFT, w, EXPL_PX, -1, GREY
		)


func _draw_chip(id: StringName, chip: Rect2) -> void:
	var v: Array = value_of(id)
	var col: Color = v[1]
	var sb := StyleBoxFlat.new()
	sb.bg_color = CHIP_BG
	sb.set_corner_radius_all(HudStyle.CHIP_RADIUS)
	sb.border_color = Color(col, 0.6)
	sb.set_border_width_all(1)
	draw_style_box(sb, chip)
	var fill: float = -1.0
	if id == &"tiller" and systems.tiller == BoatSystems.Tiller.RIGGING:
		fill = systems.tiller_progress_s / maxf(systems.cfg.tiller_rig_s, 1e-3)
	elif id == &"manual_pump" and systems.manual_pump_held:
		fill = 0.5 + 0.5 * sin(_anim_t * TAU * STROKE_HZ)  # the pump handle's strokes
	if fill >= 0.0:
		var bar := Rect2(
			chip.position + Vector2(2.0, chip.size.y - 5.0),
			Vector2((chip.size.x - 4.0) * fill, 3.0)
		)
		draw_rect(bar, GOLD)
	var f: Font = HudStyle.font(&"semibold")
	var t: String = v[0]
	var tw: float = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, CHIP_PX).x
	var base: float = (
		chip.position.y + (chip.size.y + f.get_ascent(CHIP_PX) - f.get_descent(CHIP_PX)) * 0.5
	)
	draw_string(
		f,
		Vector2(chip.position.x + (chip.size.x - tw) * 0.5, base),
		t,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		CHIP_PX,
		col
	)


func _draw_bilge(chip: Rect2) -> void:
	var frac: float = bilge_fraction()
	var col: Color = WARN if frac > 0.5 else Color("#4fa3d9")
	var bar := Rect2(
		chip.position + Vector2(0.0, 6.0), Vector2(chip.size.x - 40.0, chip.size.y - 12.0)
	)
	draw_rect(bar, CHIP_BG)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), col)
	draw_rect(bar, Color(GREY, 0.6), false, 1.0)
	var v: Array = value_of(&"bilge")
	var f: Font = HudStyle.font(&"semibold")
	var base: float = (
		chip.position.y + (chip.size.y + f.get_ascent(CHIP_PX) - f.get_descent(CHIP_PX)) * 0.5
	)
	draw_string(
		f, Vector2(bar.end.x + 6.0, base), v[0], HORIZONTAL_ALIGNMENT_LEFT, -1, CHIP_PX, v[1]
	)


func _draw_scrollbar() -> void:
	var total: float = _row_top(_rows.size())
	var lh: float = _list_h()
	if total <= lh:
		return
	var x: float = PANEL_SIZE.x - 6.0
	var h: float = lh * lh / total
	var y: float = TITLE_H + (lh - h) * scroll / maxf(total - lh, 1.0)
	draw_rect(Rect2(x, y, 3.0, h), Color(GOLD, 0.5))


## The bottom hint: glyphs for toggle, select, change and close on the active device.
func _draw_hint() -> void:
	var y: float = PANEL_SIZE.y - HINT_H
	draw_line(Vector2(PAD, y), Vector2(PANEL_SIZE.x - PAD, y), Color(GOLD, 0.25))
	var kb: bool = InputRouter.last_device() == Glyphs.DEVICE_KEYBOARD
	var dev: StringName = InputRouter.last_device()
	var items: Array = [
		[_hint(kb, [&"key_enter"], [&"engine"], dev), "SYS_HINT_TOGGLE"],
		[
			_hint(kb, [&"key_up", &"key_down"], [&"throttle_up", &"throttle_down"], dev),
			"SYS_HINT_SELECT"
		],
		[_hint(kb, [&"key_left", &"key_right"], [&"anchor", &"helm_lock"], dev), "SYS_HINT_CHANGE"],
		[_hint(kb, [&"key_escape"], [&"reef_out"], dev), "SYS_HINT_CLOSE"],
	]
	var f: Font = HudStyle.font(&"regular")
	var x: float = PAD
	var cy: float = y + HINT_H * 0.5
	for it: Array in items:
		for tex: Texture2D in it[0]:
			draw_texture_rect(tex, Rect2(x, cy - GLYPH_PX * 0.5, GLYPH_PX, GLYPH_PX), false)
			x += GLYPH_PX + 2.0
		var t: String = tr(String(it[1]))
		draw_string(
			f,
			Vector2(x + 3.0, cy + f.get_ascent(EXPL_PX) * 0.5 - 1.0),
			t,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			EXPL_PX,
			GREY
		)
		x += f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, EXPL_PX).x + 16.0


## The glyph textures of a hint: keyboard glyph names, or the pad glyphs of these actions.
static func _hint(
	kb: bool, keys: Array[StringName], actions: Array[StringName], dev: StringName
) -> Array[Texture2D]:
	var names: Array[StringName] = []
	if kb:
		names = keys
	else:
		for a: StringName in actions:
			names.append_array(Glyphs.names_for_action(a, dev))
	var out: Array[Texture2D] = []
	for n: StringName in names:
		var t: Texture2D = Glyphs.texture(n)
		if t != null:
			out.append(t)
	return out
