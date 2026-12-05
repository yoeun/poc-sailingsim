class_name DebugTimePage
extends MenuList
## Pause menu > Debug time of day (ticket 67, debug builds): a 0-24 h slider that sets the
## time of day today, and the F4 jump buttons (06:00, 09:00, 12:00, 17:30, 21:00).

const DAY_S: float = 86400.0

var hour: HSlider


func _init() -> void:
	super()
	name = "DebugTimePage"


func title_key() -> String:
	return "DEBUG_TIME"


func build() -> void:
	clear()
	hour = add_slider(&"hour", "", 0.0, 24.0, 0.25, Clock.time_of_day(), _on_hour)
	_label()
	for h: float in TimePanel.JUMP_HOURS:
		var id := StringName("jump_%d" % int(h * 100.0))
		add_button(id, tr("DEBUG_JUMP_TO") % TimePanel.hhmm(h), _on_jump.bind(h))


## Sets the time of day today to h hours (may move the clock back; debug only).
static func set_hour(h: float) -> void:
	var day_start: float = floorf(Clock.game_time / DAY_S) * DAY_S
	TimePanel.set_game_time(day_start + clampf(h, 0.0, 24.0) * 3600.0)


func _on_hour(h: float) -> void:
	set_hour(h)
	_label()


func _on_jump(h: float) -> void:
	TimePanel.jump_to(h)
	hour.set_value_no_signal(Clock.time_of_day())
	_label()


func _label() -> void:
	var l: Label = hour.get_parent().get_node("Label") as Label
	l.text = tr("DEBUG_TIME_OF_DAY") % TimePanel.hhmm(Clock.time_of_day())
