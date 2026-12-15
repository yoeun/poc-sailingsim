class_name BoatyardTab
extends TradePage
## The Boatyard tab (#9), shown at marina docks only (Boatyard.is_yard). Left: a turntable of the
## boat being looked at (BoatPreview) and its particulars. Right: three modes switched with the
## top buttons: Boats (one row per type with its price after the trade-in; the first press
## arms, the second buys), Repaint (a button per livery slot cycles the palette colour, the
## preview follows live, "Repaint: $X" charges the items changed) and Rename (a text field for
## the keyboard, an on-screen keyboard of buttons for the controller; 16 characters).

enum Mode { BOATS, REPAINT, RENAME }

const KEYS: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -'"
const KEY_COLUMNS: int = 10
const SLOT_KEYS: Dictionary = {
	&"hull": "BOATYARD_SLOT_HULL",
	&"boot_stripe": "BOATYARD_SLOT_BOOT",
	&"sheer_stripe": "BOATYARD_SLOT_SHEER",
	&"cove_line": "BOATYARD_SLOT_COVE",
	&"sail_cloth": "BOATYARD_SLOT_SAILS",
	&"sail_cover": "BOATYARD_SLOT_COVER",
}

var preview: BoatPreview
var mode: Mode = Mode.BOATS
var mode_buttons: Array[Button] = []
var type_buttons: Dictionary = {}  # type id -> Button
var slot_buttons: Dictionary = {}  # slot -> Button
var repaint_button: Button
var rename_button: Button
var name_edit: LineEdit
var key_buttons: Array[Button] = []
## The livery being designed (Repaint and Rename show it live on the preview).
var draft: Livery
var armed: StringName = &""  # the type whose purchase awaits a second press

var _info: Label
var _panels: Array[Control] = []
var _viewed: BoatType


func applies_to(d: DockData) -> bool:
	return Economy.main != null and Boatyard.is_yard(d)


func set_mode(m: Mode) -> void:
	mode = m
	for i: int in _panels.size():
		_panels[i].visible = i == int(m)
	for i: int in mode_buttons.size():
		mode_buttons[i].button_pressed = i == int(m)
	armed = &""
	if m != Mode.BOATS:
		draft = Boatyard.current_livery() if draft == null else draft
		_viewed = Boatyard.current_type()
	_show()
	refresh()


## Choice of colour for a slot: step through the palette ids the slot may use (delta +1 / -1).
func cycle_slot(slot: StringName, delta: int) -> void:
	var ids: Array[StringName] = slot_ids(slot)
	if ids.is_empty():
		return
	var pal: LiveryPalette = LiveryPalette.main()
	var i: int = ids.find(pal.id_of(draft.get(slot) as Color))
	i = 0 if i < 0 and delta > 0 else (ids.size() - 1 if i < 0 else posmod(i + delta, ids.size()))
	draft.set(slot, pal.color(ids[i]))
	_show()
	refresh()


static func slot_ids(slot: StringName) -> Array[StringName]:
	var pal: LiveryPalette = LiveryPalette.main()
	match slot:
		&"hull":
			return pal.hull_ids
		&"sail_cloth":
			return pal.sail_cloth_ids
		&"sail_cover":
			return pal.sail_cover_ids
	return pal.stripe_ids()


func colour_name(c: Color) -> String:
	var id: StringName = LiveryPalette.main().id_of(c)
	return tr("BOATYARD_CUSTOM") if id == &"" else tr("LIVERY_COLOR_" + String(id).to_upper())


func repaint() -> void:
	var why: String = Boatyard.repaint(draft)
	show_result(why)
	if why == "":
		draft = Boatyard.current_livery()
		_show()
	refresh()


func rename() -> void:
	var why: String = Boatyard.rename(name_edit.text)
	show_result(why)
	if why == "":
		draft = Boatyard.current_livery()
		name_edit.text = draft.name
		_show()
	refresh()


## Types the key (or "" = delete the last character) into the name field.
func type_key(ch: String) -> void:
	var s: String = name_edit.text
	s = s.left(s.length() - 1) if ch == "" else s + ch
	name_edit.text = s.left(Livery.NAME_MAX)
	_on_name_changed(name_edit.text)


## Press on a boat row: the first arms the purchase (and shows its price), the second buys.
func press_type(id: StringName) -> void:
	var why: String = Boatyard.can_buy(id)
	if why != "":
		armed = &""
		show_result(why)
		refresh()
		return
	if armed != id:
		armed = id
		show_result("")
		refresh()
		return
	armed = &""
	show_result(Boatyard.buy(id))


func _build() -> void:
	draft = Boatyard.current_livery()
	_viewed = Boatyard.current_type()
	var root := HBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 16)
	add_child(root)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(300.0, 0.0)
	left.add_theme_constant_override(&"separation", 6)
	root.add_child(left)
	preview = BoatPreview.new()
	left.add_child(preview)
	_info = label("", SMALL_PX, HudStyle.MUTED)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_info)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override(&"separation", 8)
	root.add_child(right)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 8)
	right.add_child(bar)
	for i: int in 3:
		var b := button(
			tr(["BOATYARD_MODE_BOATS", "BOATYARD_MODE_REPAINT", "BOATYARD_MODE_RENAME"][i])
		)
		b.toggle_mode = true
		b.name = ["ModeBoats", "ModeRepaint", "ModeRename"][i]
		b.pressed.connect(set_mode.bind(i as Mode))
		bar.add_child(b)
		mode_buttons.append(b)
	_panels.append(_build_boats())
	_panels.append(_build_repaint())
	_panels.append(_build_rename())
	for p: Control in _panels:
		right.add_child(p)
	right.add_child(make_status())
	set_mode(Mode.BOATS)


func _build_boats() -> Control:
	var box := VBoxContainer.new()
	box.name = "Boats"
	box.add_theme_constant_override(&"separation", 6)
	for t: BoatType in BoatTypes.all():
		var b := button("", 0.0)
		b.name = "Buy_" + String(t.id)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(press_type.bind(t.id))
		b.focus_entered.connect(_view_type.bind(t))
		box.add_child(b)
		type_buttons[t.id] = b
	return box


func _build_repaint() -> Control:
	var box := VBoxContainer.new()
	box.name = "Repaint"
	box.add_theme_constant_override(&"separation", 4)
	for slot: StringName in Boatyard.SLOTS:
		var b := button("", 0.0)
		b.name = "Slot_" + String(slot)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(cycle_slot.bind(slot, 1))
		b.gui_input.connect(_slot_input.bind(slot))
		box.add_child(b)
		slot_buttons[slot] = b
	repaint_button = button("")
	repaint_button.name = "RepaintButton"
	repaint_button.pressed.connect(repaint)
	box.add_child(repaint_button)
	return box


func _build_rename() -> Control:
	var box := VBoxContainer.new()
	box.name = "Rename"
	box.add_theme_constant_override(&"separation", 6)
	name_edit = LineEdit.new()
	name_edit.name = "NameEdit"
	name_edit.max_length = Livery.NAME_MAX
	name_edit.text = draft.name
	name_edit.add_theme_font_size_override(&"font_size", FONT_PX)
	name_edit.text_changed.connect(_on_name_changed)
	box.add_child(name_edit)
	var grid := GridContainer.new()
	grid.columns = KEY_COLUMNS
	grid.add_theme_constant_override(&"h_separation", 3)
	grid.add_theme_constant_override(&"v_separation", 3)
	box.add_child(grid)
	for i: int in KEYS.length():
		var ch: String = KEYS[i]
		var k := button("␣" if ch == " " else ch, 38.0)
		k.name = "Key_" + ("space" if ch == " " else ch)
		k.pressed.connect(type_key.bind(ch))
		grid.add_child(k)
		key_buttons.append(k)
	var del := button("⌫", 38.0)
	del.name = "Key_back"
	del.pressed.connect(type_key.bind(""))
	grid.add_child(del)
	key_buttons.append(del)
	rename_button = button("")
	rename_button.name = "RenameButton"
	rename_button.pressed.connect(rename)
	box.add_child(rename_button)
	return box


func _slot_input(event: InputEvent, slot: StringName) -> void:
	if event.is_action_pressed(&"ui_left"):
		cycle_slot(slot, -1)
		accept_event()
	elif event.is_action_pressed(&"ui_right"):
		cycle_slot(slot, 1)
		accept_event()


func _on_name_changed(text: String) -> void:
	draft.name = Livery.clean_name(text) if Livery.is_valid_name(text.strip_edges()) else text
	_show()
	refresh()


func _view_type(t: BoatType) -> void:
	_viewed = t
	_show()
	refresh()


func _show() -> void:
	if preview != null and _viewed != null:
		preview.show_boat(_viewed, draft)


func refresh() -> void:
	if econ == null or draft == null:
		return
	_refresh_boats()
	if mode == Mode.REPAINT or slot_buttons.size() > 0:
		_refresh_repaint()
	_refresh_rename()
	_refresh_info()


func _refresh_boats() -> void:
	var own: StringName = Boatyard.current_type().id
	for t: BoatType in BoatTypes.all():
		var b: Button = type_buttons[t.id]
		var s: String = tr(t.name_key)
		if t.id == own:
			b.text = (
				tr("BOATYARD_YOURS") % [s, Economy.money_text(float(Boatyard.trade_in_value()))]
			)
			b.disabled = true
		else:
			var net: int = Boatyard.net_price(t)
			var back: bool = net < 0
			var shown: String = Economy.money_text(float(absi(net)))
			if armed == t.id:
				b.text = tr("BOATYARD_CONFIRM_BACK" if back else "BOATYARD_CONFIRM") % [s, shown]
			else:
				b.text = tr("BOATYARD_ROW_BACK" if back else "BOATYARD_ROW") % [s, shown]
			b.disabled = false


func _refresh_repaint() -> void:
	var cur: Livery = Boatyard.current_livery()
	for slot: StringName in Boatyard.SLOTS:
		var b: Button = slot_buttons[slot]
		var c: Color = draft.get(slot)
		var price: String = ""
		if not (cur.get(slot) as Color).is_equal_approx(c):
			price = "  " + Economy.money_text(Boatyard.slot_price(econ.cfg, slot))
		b.text = "%s:  < %s >%s" % [tr(SLOT_KEYS[slot]), colour_name(c), price]
		b.icon = _swatch(c)
	var cost: int = Boatyard.repaint_cost(cur, draft)
	repaint_button.text = tr("BOATYARD_REPAINT") % Economy.money_text(float(cost))
	repaint_button.disabled = cost <= 0


func _refresh_rename() -> void:
	var valid: bool = (
		Livery.is_valid_name(name_edit.text) and name_edit.text != Boatyard.current_livery().name
	)
	rename_button.text = tr("BOATYARD_RENAME") % Economy.money_text(float(Boatyard.rename_cost()))
	rename_button.disabled = not valid


func _refresh_info() -> void:
	var t: BoatType = _viewed if _viewed != null else Boatyard.current_type()
	var cap: Vector2 = _capacity(t)
	var lines: Array[String] = [
		"%s  ·  %s" % [tr(t.name_key), Economy.money_text(float(t.price))],
		tr("BOATYARD_SPECS") % [t.physics.loa_m, t.physics.draft_m, cap.x, cap.y],
		tr("BOAT_DESC_" + String(t.id).to_upper()),
	]
	_info.text = "\n".join(lines)


func _capacity(t: BoatType) -> Vector2:
	var out := Vector2(econ.cfg.hold_kg, econ.cfg.hold_m3)
	if t.cargo_capacity_kg > 0.0:
		out.x = t.cargo_capacity_kg
	if t.cargo_capacity_m3 > 0.0:
		out.y = t.cargo_capacity_m3
	return out


static func _swatch(c: Color) -> Texture2D:
	var img := Image.create(18, 18, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)
