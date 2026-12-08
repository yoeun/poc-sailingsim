class_name TowPrompt
extends CanvasLayer
## The tow offer (ticket 56): "Call for a tow to Palm Cay? $34" with A Call the tow / B Not now.
## Modal: pauses the Clock and takes the MENUS input context while open.

const HINT_GLYPH_PX: int = 22

var _open: bool = false
var _was_paused: bool = false
var _on_answer: Callable = Callable()
var _list: MenuList

@onready var _question: Label = $Root/Center/Panel/Box/Question
@onready var _buttons: VBoxContainer = $Root/Center/Panel/Box/Buttons
@onready var _hint: RichTextLabel = $Root/Center/Panel/Box/Hint


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


func _exit_tree() -> void:
	if _open:
		_finish(false)


## Shows the question; on_answer(accepted: bool) is called once when the player answers.
func open(question: String, on_answer: Callable) -> void:
	if _open:
		return
	_open = true
	_on_answer = on_answer
	_was_paused = Clock.paused
	Clock.paused = true
	InputRouter.request_context(InputRouter.Context.MENUS, true)
	_question.text = question
	for c: Node in _buttons.get_children():
		_buttons.remove_child(c)
		c.queue_free()
	_list = MenuList.new()
	_list.name = "List"
	_list.add_button(&"accept", tr("TOW_ACCEPT"), accept)
	_list.add_button(&"decline", tr("TOW_DECLINE"), decline)
	_buttons.add_child(_list)
	_list.wire_focus()
	_list.focus_first()
	_update_hint()
	visible = true


func is_open() -> bool:
	return _open


func question() -> String:
	return _question.text if _question != null else ""


func accept() -> void:
	_finish(true)


func decline() -> void:
	Cues.play(&"ui_back")
	_finish(false)


## Closes without an answer to the caller (a tow started some other way).
func close() -> void:
	if not _open:
		return
	_on_answer = Callable()
	_finish(false)


func _finish(accepted: bool) -> void:
	if not _open:
		return
	_open = false
	visible = false
	var f: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f != null and is_ancestor_of(f):
		f.release_focus()
	InputRouter.request_context(InputRouter.Context.MENUS, false)
	Clock.paused = _was_paused
	var cb: Callable = _on_answer
	_on_answer = Callable()
	if cb.is_valid():
		cb.call(accepted)


func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		decline()


## "A Call the tow · B Not now" with the glyphs of the active device.
func _update_hint() -> void:
	_hint.clear()
	var device: StringName = InputRouter.last_device()
	var parts: PackedStringArray = (
		tr("TOW_PROMPT_HINT")
		. replace("{cancel}", "\u0001{cancel}\u0001")
		. replace("{accept}", "\u0001{accept}\u0001")
		. split("\u0001")
	)
	_hint.push_paragraph(HORIZONTAL_ALIGNMENT_CENTER)
	for part: String in parts:
		if part == "{accept}" or part == "{cancel}":
			var action: StringName = &"ui_accept" if part == "{accept}" else &"ui_cancel"
			var names: Array[StringName] = Glyphs.names_for_action(action, device)
			if names.is_empty():
				continue
			var tex: Texture2D = Glyphs.texture(names[0])
			if tex != null:
				_hint.add_image(
					tex, HINT_GLYPH_PX, HINT_GLYPH_PX, Color.WHITE, INLINE_ALIGNMENT_CENTER
				)
			else:
				_hint.add_text(Glyphs.fallback_text(names[0]))
		elif part != "":
			_hint.add_text(part)
	_hint.pop()
