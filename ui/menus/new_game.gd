class_name NewGameScreen
extends Control
## The New game screen (#76, Cruise): region (#73's picker, left / right), start time
## (Morning 08:00, Afternoon 15:00, Sunset at the region's computed sunset on day 1, Night 21:00),
## seed (Random = the current Unix time as text, or Type a seed: any text, digits are a number,
## other text hashed; the Deck opens its on-screen keyboard), where to start (#126: Under sail
## outside the harbour, or At the dock; the pick is remembered) and Start. B goes back.

signal back_requested
signal start_requested(options: Dictionary)

const START_HOURS: Array[float] = [8.0, 15.0, NAN, 21.0]  # NAN: the region's sunset
const TIME_KEYS: Array[String] = [
	"NEWGAME_TIME_MORNING", "NEWGAME_TIME_AFTERNOON", "NEWGAME_TIME_SUNSET", "NEWGAME_TIME_NIGHT"
]
const SUNSET_INDEX: int = 2
const SEED_RANDOM: int = 0
const SEED_TYPED: int = 1
const START_AT: Array[StringName] = [&"sea", &"dock"]  # #126, the Start row's order
const START_AT_KEYS: Array[String] = ["NEWGAME_START_AT_SEA", "NEWGAME_START_AT_DOCK"]

var region_picker: RegionPicker
var time_row: OptionRow
var start_at_row: OptionRow
var seed_row: OptionRow
var seed_edit: LineEdit
var start_button: Button

var _items: Array[Control] = []

@onready var _rows: VBoxContainer = $Panel/Box/Rows
@onready var _title: Label = $Panel/Box/Title
@onready var _hint: RichTextLabel = $Panel/Box/Hint


func _ready() -> void:
	_title.text = tr("NEWGAME_TITLE")
	var region_row := PanelContainer.new()
	region_row.name = "RegionRow"
	region_row.theme_type_variation = &"MenuRow"
	_rows.add_child(region_row)
	region_picker = RegionPicker.new()
	region_picker.name = "RegionPicker"
	region_row.add_child(region_picker)
	_style_picker(region_row)
	if RegionIndex.play_id != &"":  # --region=<id> or the F2 menu's pick (#74)
		region_picker.select(RegionIndex.play_id)
	region_picker.changed.connect(func(_id: StringName) -> void: _refresh_times())
	time_row = OptionRow.new()
	time_row.name = "TimeRow"
	_rows.add_child(time_row)
	time_row.setup(tr("NEWGAME_TIME"), _time_texts(), 0)
	start_at_row = OptionRow.new()
	start_at_row.name = "StartAtRow"
	_rows.add_child(start_at_row)
	var places: Array[String] = []
	for k: String in START_AT_KEYS:
		places.append(tr(k))
	start_at_row.setup(tr("NEWGAME_START_AT"), places, START_AT.find(saved_start_at()))
	start_at_row.changed.connect(
		func(i: int) -> void:
			Settings.set_value("progress", "new_game_start_at", String(START_AT[i]))
	)
	seed_row = OptionRow.new()
	seed_row.name = "SeedRow"
	_rows.add_child(seed_row)
	var seeds: Array[String] = [tr("NEWGAME_SEED_RANDOM"), tr("NEWGAME_SEED_TYPE")]
	seed_row.setup(tr("NEWGAME_SEED"), seeds, SEED_RANDOM)
	seed_row.changed.connect(func(_i: int) -> void: _on_seed_mode())
	seed_edit = LineEdit.new()
	seed_edit.name = "SeedEdit"
	seed_edit.placeholder_text = tr("NEWGAME_SEED_PLACEHOLDER")
	seed_edit.custom_minimum_size = Vector2(0.0, 40.0)
	seed_edit.add_theme_font_size_override(&"font_size", 18)
	seed_edit.visible = false
	seed_edit.focus_entered.connect(_on_seed_edit_focus)
	seed_edit.text_submitted.connect(func(_t: String) -> void: start_button.grab_focus())
	_rows.add_child(seed_edit)
	start_button = Button.new()
	start_button.name = "Start"
	start_button.text = tr("NEWGAME_START")
	start_button.theme_type_variation = &"MainMenuItem"
	start_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	start_button.custom_minimum_size = Vector2(0.0, 48.0)
	start_button.focus_mode = Control.FOCUS_ALL
	start_button.pressed.connect(start)
	start_button.mouse_entered.connect(func() -> void: start_button.grab_focus())
	_rows.add_child(start_button)
	MainMenu.fill_hint(_hint, "HINT_SELECT_BACK")
	_wire()
	_focus_first.call_deferred()


func _focus_first() -> void:
	if is_inside_tree() and region_picker.is_visible_in_tree():
		region_picker.grab_focus()


## Focusable controls top to bottom (the seed field only while Type a seed is chosen).
func items() -> Array[Control]:
	return _items.duplicate()


## The game hour of start-time choice i in region id (Sunset computed for day 1).
static func start_hour(i: int, region_id: StringName) -> float:
	var h: float = START_HOURS[clampi(i, 0, START_HOURS.size() - 1)]
	return sunset_hour(region_id) if is_nan(h) else h


## Sunset on game day 1 at the region's latitude and longitude (SunCalc reads GeoUtil's origin,
## so it is set from the region file for the sum and put back).
static func sunset_hour(region_id: StringName) -> float:
	var lat: float = GeoUtil.origin_lat_deg
	var lon: float = GeoUtil.origin_lon_deg
	var path: String = RegionIndex.path_for(region_id)
	var r: RegionData = load(path) as RegionData if path != "" else null
	if r != null:
		GeoUtil.origin_lat_deg = r.origin_lat_deg
		GeoUtil.origin_lon_deg = r.origin_lon_deg
	var h: float = SunCalc.event_hour(1, &"sunset")
	GeoUtil.origin_lat_deg = lat
	GeoUtil.origin_lon_deg = lon
	return h


## "18:04" for 18.07 h (rounded to the minute).
static func clock_text(hour: float) -> String:
	var m: int = roundi(hour * 60.0)
	return "%02d:%02d" % [posmod(floori(float(m) / 60.0), 24), m % 60]


func _time_texts() -> Array[String]:
	var out: Array[String] = []
	for i: int in TIME_KEYS.size():
		var h: float = start_hour(i, region_picker.selected_id())
		out.append(tr(TIME_KEYS[i]).replace("{time}", clock_text(h)))
	return out


func _refresh_times() -> void:
	time_row.set_options(_time_texts())


## The remembered Start row pick (#126): &"sea" (the default) or &"dock".
static func saved_start_at() -> StringName:
	var v := StringName(str(Settings.get_value("progress", "new_game_start_at", "sea")))
	return v if START_AT.has(v) else &"sea"


## The seed text Start uses: the typed text, or the current Unix time for Random (or an empty
## typed seed).
func seed_text() -> String:
	if seed_row.index == SEED_TYPED and seed_edit.text.strip_edges() != "":
		return seed_edit.text.strip_edges()
	return str(int(Time.get_unix_time_from_system()))


## The options Start passes on (Game.new_game_options).
func options() -> Dictionary:
	var region: StringName = region_picker.selected_id()
	return {
		"start_hour": start_hour(time_row.index, region),
		"seed_text": seed_text(),
		"region": region,
		"start_at": START_AT[clampi(start_at_row.index, 0, START_AT.size() - 1)],
	}


func start() -> void:
	Cues.play(&"ui_click")
	start_requested.emit(options())


func _on_seed_mode() -> void:
	seed_edit.visible = seed_row.index == SEED_TYPED
	_wire()


func _on_seed_edit_focus() -> void:
	if seed_edit.has_method(&"edit"):
		seed_edit.call(&"edit")
	if (
		OS.has_feature("steamdeck")
		or DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD)
	):
		DisplayServer.virtual_keyboard_show(seed_edit.text)


func _style_picker(row: PanelContainer) -> void:
	region_picker.focus_entered.connect(func() -> void: row.theme_type_variation = &"MenuRowFocus")
	region_picker.focus_exited.connect(func() -> void: row.theme_type_variation = &"MenuRow")
	region_picker.mouse_filter = Control.MOUSE_FILTER_STOP
	region_picker.mouse_entered.connect(func() -> void: region_picker.grab_focus())
	region_picker.add_theme_constant_override(&"separation", 0)
	var variations: Dictionary = {
		"Title": &"MenuRowLabel", "Name": &"MenuRowValue", "Description": &"MenuReason"
	}
	for n: String in variations:
		var l: Label = region_picker.get_node(n) as Label
		l.theme_type_variation = variations[n]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	(region_picker.get_node("Title") as Label).text = tr("NEWGAME_REGION")
	var d: Label = region_picker.get_node("Description") as Label
	d.custom_minimum_size.x = 380.0


## Up / down wrap through the visible rows; left / right stay on the row (the rows use them).
func _wire() -> void:
	_items.clear()
	for c: Control in [region_picker, time_row, start_at_row, seed_row, seed_edit, start_button]:
		if c.visible:
			_items.append(c)
	var n: int = _items.size()
	for i: int in n:
		var c: Control = _items[i]
		c.focus_neighbor_top = c.get_path_to(_items[(i - 1 + n) % n])
		c.focus_neighbor_bottom = c.get_path_to(_items[(i + 1) % n])
		c.focus_neighbor_left = NodePath(".")
		c.focus_neighbor_right = NodePath(".")
		c.focus_previous = c.focus_neighbor_top
		c.focus_next = c.focus_neighbor_bottom


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_action_pressed(&"ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if get_viewport().gui_get_focus_owner() == seed_edit:
		seed_row.grab_focus()  # B or Esc while typing leaves the field first
		return
	Cues.play(&"ui_back")
	back_requested.emit()
