class_name SaveLoadScreen
extends Control
## The save and load screen (ticket 53, spec section 20): one panel listing the slots with their
## thumbnail, "Day 3, 15:40 · $1,240", the place ("Docked at Palm Cay") and the real date of
## saving; empty slots read "Empty", another build's or a damaged save is greyed with the reason.
## Save mode (pause menu Save): the three manual slots, then the autosave shown but not
## choosable; A on a used slot asks "Overwrite?" (A yes, B no). Load mode (main menu Load, pause
## menu Load): all four; A on a loadable slot loads (from the pause menu, after "Unsaved
## progress will be lost."). The host does the saving or loading on slot_chosen.

signal back_requested
signal slot_chosen(slot: StringName)

enum Mode { SAVE, LOAD }

const THUMB_PX := Vector2(176.0, 110.0)
const ROW_H: float = 122.0
const HINT_GLYPH_PX: int = 22
const SLOT_KEYS: Dictionary = {
	&"slot1": "SAVE_SLOT_1",
	&"slot2": "SAVE_SLOT_2",
	&"slot3": "SAVE_SLOT_3",
	&"auto": "SAVE_SLOT_AUTO",
}

var mode: Mode = Mode.LOAD
## Load mode: ask "Unsaved progress will be lost." first (from the pause menu).
var confirm_load: bool = false

var _rows: Dictionary = {}  # slot -> Button
var _infos: Dictionary = {}  # slot -> SaveSlots.info
var _pending: StringName = &""  # the slot waiting for the confirm

@onready var _title: Label = $Center/Panel/Box/Title
@onready var _slots: VBoxContainer = $Center/Panel/Box/Slots
@onready var _confirm: VBoxContainer = $Center/Panel/Box/Confirm
@onready var _confirm_text: Label = $Center/Panel/Box/Confirm/Text
@onready var _yes: Button = $Center/Panel/Box/Confirm/Yes
@onready var _no: Button = $Center/Panel/Box/Confirm/No
@onready var _hint: RichTextLabel = $Center/Panel/Box/Hint


func _ready() -> void:
	_title.text = tr("SAVE_SCREEN_SAVE" if mode == Mode.SAVE else "SAVE_SCREEN_LOAD")
	_yes.text = tr("UI_YES")
	_no.text = tr("UI_NO")
	_yes.pressed.connect(_on_yes)
	_no.pressed.connect(cancel_confirm)
	_yes.focus_neighbor_top = _yes.get_path_to(_no)
	_yes.focus_neighbor_bottom = _yes.get_path_to(_no)
	_no.focus_neighbor_top = _no.get_path_to(_yes)
	_no.focus_neighbor_bottom = _no.get_path_to(_yes)
	MainMenu.fill_hint(_hint, "HINT_SELECT_BACK")
	refresh()
	focus_default.call_deferred()


## Rebuilds the slot rows from the files.
func refresh() -> void:
	for c: Node in _slots.get_children():
		_slots.remove_child(c)
		c.queue_free()
	_rows.clear()
	_infos.clear()
	var order: Array[Button] = []
	for s: StringName in SaveSlots.SLOTS:
		var info: Dictionary = SaveSlots.info(s)
		_infos[s] = info
		var b: Button = _make_row(s, info)
		_rows[s] = b
		_slots.add_child(b)
		order.append(b)
	for i: int in order.size():
		var b: Button = order[i]
		b.focus_neighbor_top = b.get_path_to(order[(i - 1 + order.size()) % order.size()])
		b.focus_neighbor_bottom = b.get_path_to(order[(i + 1) % order.size()])
		b.focus_neighbor_left = NodePath(".")
		b.focus_neighbor_right = NodePath(".")


## Can this slot be chosen in this mode?
func choosable(slot: StringName) -> bool:
	var info: Dictionary = _infos.get(slot, {})
	if mode == Mode.SAVE:
		return slot != SaveSlots.AUTO
	return bool(info.get("exists", false)) and str(info.get("error", "")) == ""


func row(slot: StringName) -> Button:
	return _rows.get(slot) as Button


func is_confirming() -> bool:
	return _confirm.visible


## The first choosable slot (Save: the first empty manual slot, else slot 1).
func focus_default() -> void:
	if not is_inside_tree():
		return
	var target: StringName = &""
	if mode == Mode.SAVE:
		for s: StringName in SaveSlots.MANUAL:
			if not bool((_infos[s] as Dictionary)["exists"]):
				target = s
				break
		if target == &"":
			target = SaveSlots.MANUAL[0]
	else:
		for s: StringName in SaveSlots.SLOTS:
			if choosable(s):
				target = s
				break
		if target == &"":
			target = SaveSlots.SLOTS[0]
	(_rows[target] as Button).grab_focus()


## A on a slot row (also the tests' way in).
func choose(slot: StringName) -> void:
	if not choosable(slot) or is_confirming():
		return
	Cues.play(&"ui_accept")
	var used: bool = bool((_infos[slot] as Dictionary)["exists"])
	if mode == Mode.SAVE and used:
		_ask(slot, "SAVE_OVERWRITE")
	elif mode == Mode.LOAD and confirm_load:
		_ask(slot, "SAVE_LOAD_CONFIRM")
	else:
		slot_chosen.emit(slot)


func cancel_confirm() -> void:
	if not is_confirming():
		return
	var slot: StringName = _pending
	_pending = &""
	_confirm.visible = false
	_slots.visible = true
	if _rows.has(slot):
		(_rows[slot] as Button).grab_focus()


func _ask(slot: StringName, key: String) -> void:
	_pending = slot
	_confirm_text.text = tr(key)
	_slots.visible = false
	_confirm.visible = true
	_yes.grab_focus()


func _on_yes() -> void:
	var slot: StringName = _pending
	_pending = &""
	_confirm.visible = false
	_slots.visible = true
	slot_chosen.emit(slot)


func _make_row(slot: StringName, info: Dictionary) -> Button:
	var b := Button.new()
	b.name = String(slot)
	b.theme_type_variation = &"MenuItem"
	b.custom_minimum_size = Vector2(0.0, ROW_H)
	b.focus_mode = Control.FOCUS_ALL
	var ok: bool = choosable(slot)
	b.pressed.connect(choose.bind(slot))
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 6)
	b.add_child(margin)
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 16)
	margin.add_child(h)
	h.add_child(_thumb(str(info["thumb_path"]) if str(info["error"]) == "" else ""))
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	h.add_child(v)
	v.add_child(_label(tr(String(SLOT_KEYS[slot])), &"MenuText", 20))
	for line: String in row_lines(slot, info):
		v.add_child(_label(line, &"MenuReason", 15))
	if not ok:
		margin.modulate = Color(1.0, 1.0, 1.0, 0.55)
	return b


## The text lines under a slot's name.
func row_lines(slot: StringName, info: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var err: String = str(info["error"])
	if not bool(info["exists"]):
		out.append(tr("SAVE_EMPTY"))
		if mode == Mode.SAVE and slot == SaveSlots.AUTO:
			out.append(tr("SAVE_AUTO_ONLY"))
		return out
	if err != "" and int(info["day"]) == 0:
		out.append(SaveGame.error_text(err))
		return out
	var day: String = tr("SAVE_DAY_TIME").format({"day": info["day"], "time": info["time"]})
	out.append("%s  ·  %s" % [day, Economy.money_text(float(info["money"]))])
	if str(info["location"]) != "":
		out.append(str(info["location"]))
	if err != "":
		out.append(SaveGame.error_text(err))
	else:
		out.append(tr("SAVE_SAVED_AT").format({"date": date_text(int(info["saved_at_unix"]))}))
		if mode == Mode.SAVE and slot == SaveSlots.AUTO:
			out.append(tr("SAVE_AUTO_ONLY"))
	return out


## "2026-12-08 14:03" in the player's time zone (file info, not game logic).
static func date_text(unix: int) -> String:
	if unix <= 0:
		return ""
	var bias_min: int = int(Time.get_time_zone_from_system().get("bias", 0))
	var s: String = Time.get_datetime_string_from_unix_time(unix + bias_min * 60, true)
	return s.left(16)


func _thumb(p: String) -> Control:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#0e2333")
	sb.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = THUMB_PX
	if p != "":
		var img := Image.load_from_file(p)
		if img != null and not img.is_empty():
			var t := TextureRect.new()
			t.mouse_filter = Control.MOUSE_FILTER_IGNORE
			t.texture = ImageTexture.create_from_image(img)
			t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			t.custom_minimum_size = THUMB_PX
			panel.add_child(t)
	return panel


func _label(text: String, variation: StringName, px: int) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.theme_type_variation = variation
	l.add_theme_font_size_override("font_size", px)
	l.text = text
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if is_confirming():
			Cues.play(&"ui_back")
			cancel_confirm()
		else:
			Cues.play(&"ui_back")
			back_requested.emit()
