class_name PhysicsPanel
extends PanelContainer
## Debug F5 (ticket 67): one tab per config resource (Boat, Water, Wind, Motor, Anchor, Auto),
## each a ResourceEditor on the live instance the systems read every step, with Save (writes
## the .tres) and Revert (reloads it). Later tickets add tabs with add_tab().

const WIDTH: float = 400.0

var tabs: TabContainer
var status: Label
var _editors: Dictionary = {}  # tab name -> ResourceEditor


func _init() -> void:
	name = "PhysicsPanel"
	var box: VBoxContainer = TimePanel.side_panel(self, WIDTH)
	var scroll: ScrollContainer = get_node("Scroll") as ScrollContainer
	# The tabs scroll inside themselves; the outer scroll only holds them.
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs = TabContainer.new()
	tabs.name = "Tabs"
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.add_theme_font_size_override(&"font_size", ResourceEditor.FONT_SIZE)
	box.add_child(tabs)
	status = Label.new()
	status.add_theme_font_size_override(&"font_size", ResourceEditor.FONT_SIZE)
	box.add_child(status)


## The six standard tabs for this boat (configs already loaded by its systems).
func setup(boat: PlayerBoat) -> void:
	if boat != null:
		add_tab("Boat", boat.physics.cfg)
	add_tab("Water", Waves.cfg())
	if Wind.main != null:
		add_tab("Wind", Wind.main.config)
	if boat != null:
		add_tab("Motor", boat.motor.cfg)
		add_tab("Anchor", boat.anchor.cfg)
		add_tab("Auto", boat.autopilot.cfg)


## Adds (or replaces) a tab editing res live, with Save and Revert buttons.
func add_tab(tab_name: String, res: Resource) -> ResourceEditor:
	if res == null:
		return null
	if _editors.has(tab_name):
		var old: Node = tabs.get_node(tab_name)
		tabs.remove_child(old)
		old.queue_free()
	var scroll := ScrollContainer.new()
	scroll.name = tab_name
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	var row := HBoxContainer.new()
	box.add_child(row)
	var ed := ResourceEditor.new()
	ed.name = "Editor"
	ed.edit(res, res.resource_path.get_file())
	var save_label: String = "Save to %s" % res.resource_path.get_file()
	TimePanel.button(row, save_label, func() -> void: _save(ed))
	TimePanel.button(row, "Revert", ed.revert)
	box.add_child(ed)
	tabs.add_child(scroll)
	_editors[tab_name] = ed
	return ed


## The editor of a tab ("Boat", "Water", …), or null.
func editor(tab_name: String) -> ResourceEditor:
	return _editors.get(tab_name) as ResourceEditor


func tab_names() -> Array[String]:
	var out: Array[String] = []
	for k: String in _editors.keys():
		out.append(k)
	return out


func _save(ed: ResourceEditor) -> void:
	var err: Error = ed.save_back()
	var file: String = ed.resource.resource_path.get_file()
	status.text = (
		"Saved %s" % file if err == OK else "Save failed %s (%s)" % [file, error_string(err)]
	)
