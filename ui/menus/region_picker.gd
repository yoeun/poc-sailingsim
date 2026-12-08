class_name RegionPicker
extends VBoxContainer
## The new game screen's region choice (ticket 43; ticket 51 puts it on its screen): the region's
## name between arrows and its one-line description under it. D-pad or arrow keys left/right
## (ui_left / ui_right) step through the unlocked regions of data/regions/index.tres.

signal changed(id: StringName)

var index: RegionIndex  # null: RegionIndex.main()

var _ids: Array[StringName] = []
var _at: int = 0
var _title: Label
var _name: Label
var _desc: Label


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	_title = _label("Title", tr("REGION_PICK_TITLE"))
	_name = _label("Name", "")
	_desc = _label("Description", "")
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	refresh()


func _label(node_name: String, text: String) -> Label:
	var l := Label.new()
	l.name = node_name
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(l)
	return l


## Re-reads the index (keeps the selection when it is still listed).
func refresh() -> void:
	if index == null:
		index = RegionIndex.main()
	var was: StringName = selected_id()
	_ids = index.unlocked_ids()
	_at = maxi(_ids.find(was), 0)
	_show()


## Region ids the picker offers, in order.
func region_ids() -> Array[StringName]:
	return _ids


func selected_id() -> StringName:
	return _ids[_at] if _at < _ids.size() else &""


## The selected region's file (RegionIndex.path_for), for World.region_path.
func selected_path() -> String:
	var id: StringName = selected_id()
	return RegionIndex.path_for(id) if id != &"" else ""


func select(id: StringName) -> void:
	var i: int = _ids.find(id)
	if i >= 0 and i != _at:
		_at = i
		_show()
		changed.emit(id)


## Steps the selection by dir (wraps around).
func step(dir: int) -> void:
	if _ids.size() < 2:
		return
	_at = posmod(_at + dir, _ids.size())
	_show()
	changed.emit(selected_id())


func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_left"):
		step(-1)
		accept_event()
	elif event.is_action_pressed(&"ui_right"):
		step(1)
		accept_event()


func _show() -> void:
	if _name == null:
		return
	var id: StringName = selected_id()
	var arrows: bool = _ids.size() > 1
	var title: String = index.display_name(id) if id != &"" else ""
	_name.text = ("‹  %s  ›" % title) if arrows else title
	_desc.text = index.description(id) if id != &"" else ""
