class_name OptionRow
extends PanelContainer
## A menu row that steps through a list of choices (ticket 51's New game screen; settings, 52):
## a small caption over the choice between arrows. D-pad or arrow keys left / right step it
## (wraps); A, Enter or a click steps forward. A gold bar on the left marks focus (the menu
## theme's MenuRowFocus).

signal changed(index: int)

var caption: String = ""
var options: Array[String] = []
var index: int = 0

var _caption: Label
var _value: Label


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	theme_type_variation = &"MenuRow"
	mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.name = "Box"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 0)
	add_child(box)
	_caption = Label.new()
	_caption.name = "Caption"
	_caption.theme_type_variation = &"MenuRowLabel"
	box.add_child(_caption)
	_value = Label.new()
	_value.name = "Value"
	_value.theme_type_variation = &"MenuRowValue"
	box.add_child(_value)
	focus_entered.connect(func() -> void: theme_type_variation = &"MenuRowFocus")
	focus_exited.connect(func() -> void: theme_type_variation = &"MenuRow")
	mouse_entered.connect(
		func() -> void:
			if is_visible_in_tree():
				grab_focus()
	)


func setup(caption_text: String, choices: Array[String], at: int = 0) -> void:
	caption = caption_text
	options = choices.duplicate()
	index = clampi(at, 0, maxi(options.size() - 1, 0))
	_show()


## Replaces the choices' texts, keeping the selection (the Sunset time changes with the region).
func set_options(choices: Array[String]) -> void:
	options = choices.duplicate()
	index = clampi(index, 0, maxi(options.size() - 1, 0))
	_show()


func select(i: int) -> void:
	if i < 0 or i >= options.size() or i == index:
		return
	index = i
	_show()
	changed.emit(index)


## Steps the choice by dir (wraps around).
func step(dir: int) -> void:
	if options.size() < 2:
		return
	index = posmod(index + dir, options.size())
	_show()
	Cues.play(&"ui_click")
	changed.emit(index)


func value_text() -> String:
	return options[index] if index < options.size() else ""


func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_left"):
		step(-1)
		accept_event()
	elif event.is_action_pressed(&"ui_right") or event.is_action_pressed(&"ui_accept"):
		step(1)
		accept_event()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			step(-1 if mb.position.x < size.x * 0.25 else 1)
			accept_event()


func _show() -> void:
	_caption.text = caption
	var v: String = value_text()
	_value.text = ("‹  %s  ›" % v) if options.size() > 1 else v
