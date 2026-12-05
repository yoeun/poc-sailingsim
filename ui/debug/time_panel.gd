class_name TimePanel
extends PanelContainer
## Debug F4 (ticket 67): live editor for Clock.config (the TimeConfig the Clock reads), Save /
## Revert, and "Jump to" buttons. A day-rate change is applied at once through Clock.set_mode.
## Debug tooling: its labels are not translated (excluded from release builds).

const WIDTH: float = 360.0
const JUMP_HOURS: Array[float] = [6.0, 9.0, 12.0, 17.5, 21.0]
const DAY_S: float = 86400.0
const RATE_PROPS: Array[StringName] = [&"cruise_day_rate", &"learn_day_rate"]

var editor: ResourceEditor
var status: Label


func _init() -> void:
	name = "TimePanel"
	var box: VBoxContainer = TimePanel.side_panel(self, WIDTH)
	editor = ResourceEditor.new()
	editor.name = "Editor"
	editor.edit(Clock.config, "F4 Time (time_config.tres)")
	editor.changed.connect(_on_changed)
	box.add_child(editor)
	var row := HBoxContainer.new()
	box.add_child(row)
	TimePanel.button(row, "Save to time_config.tres", _on_save)
	TimePanel.button(row, "Revert", editor.revert)
	status = Label.new()
	status.add_theme_font_size_override(&"font_size", ResourceEditor.FONT_SIZE)
	box.add_child(status)
	var jl := Label.new()
	jl.text = "Jump to"
	box.add_child(jl)
	var jumps := HBoxContainer.new()
	box.add_child(jumps)
	for h: float in JUMP_HOURS:
		TimePanel.button(jumps, TimePanel.hhmm(h), func() -> void: TimePanel.jump_to(h))


## Game time of the next hour-of-day h: today, or tomorrow if that is not after now.
static func jump_target(game_time: float, hour: float) -> float:
	var target: float = floorf(game_time / DAY_S) * DAY_S + hour * 3600.0
	if target <= game_time:
		target += DAY_S
	return target


## The first of JUMP_HOURS after time of day tod (hours), wrapping to the first one.
static func next_jump_hour(tod: float) -> float:
	for h: float in JUMP_HOURS:
		if h > tod + 1e-6:
			return h
	return JUMP_HOURS[0]


## Moves the Clock's game time forward to the next hour-of-day h.
static func jump_to(hour: float) -> void:
	TimePanel.set_game_time(jump_target(Clock.game_time, hour))


## Sets Clock.game_time; emits Clock.day_changed when the day moves on.
static func set_game_time(t: float) -> void:
	var day_before: int = Clock.day()
	Clock.game_time = maxf(t, 0.0)
	if Clock.day() > day_before:
		Clock.day_changed.emit(Clock.day())


static func hhmm(hour: float) -> String:
	var m: int = int(roundf(hour * 60.0))
	return "%02d:%02d" % [floori(m / 60.0) % 24, m % 60]


## Shared look of the right-side debug panels: a dark panel with a scrolling VBox inside.
static func side_panel(panel: PanelContainer, width: float) -> VBoxContainer:
	panel.custom_minimum_size = Vector2(width, 0.0)
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -width
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.09, 0.88)
	sb.set_content_margin_all(8.0)
	panel.add_theme_stylebox_override(&"panel", sb)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box


static func button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override(&"font_size", ResourceEditor.FONT_SIZE)
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _on_changed(property: StringName, _value: Variant) -> void:
	if property in RATE_PROPS:
		Clock.set_mode(Game.mode)


func _on_save() -> void:
	var err: Error = editor.save_back()
	status.text = "Saved" if err == OK else "Save failed (%s)" % error_string(err)
