class_name AutoSailPage
extends MenuList
## Pause menu > Auto-sail (Cruise only): the assist switches, read from and written to the
## Autopilot, plus the tasks the player has taken by hand with a "Give all back" button.

## Hand task -> label key, in display order.
const TASK_KEYS: Array = [
	[&"helm", "AUTO_TASK_HELM"],  # ticket 34: the helm lock hands it over
	[&"main", "AUTO_TASK_MAIN"],
	[&"jib", "AUTO_TASK_JIB"],
	[&"reef", "AUTO_TASK_REEF"],
	[&"furl", "AUTO_TASK_FURL"],
	[&"anchor", "AUTO_TASK_ANCHOR"],
]

var autopilot: Autopilot


func _init(p: Autopilot = null) -> void:
	super()
	autopilot = p
	name = "AutoSailPage"


func title_key() -> String:
	return "PAUSE_AUTOSAIL"


## (Re)builds the rows from the autopilot's current state.
func build() -> void:
	clear()
	if autopilot == null:
		return
	add_toggle(&"auto_all", tr("AUTO_ALL"), autopilot.enabled, _on_all)
	add_toggle(&"auto_helm", tr("AUTO_HELM"), autopilot.assist_helm, _on_helm)
	add_toggle(&"auto_trim", tr("AUTO_TRIM"), autopilot.assist_trim, _on_trim)
	add_toggle(&"auto_reef", tr("AUTO_REEF"), autopilot.assist_reef, _on_reef)
	add_toggle(&"auto_anchor", tr("AUTO_ANCHOR"), autopilot.auto_anchor, _on_anchor)
	add_text(hand_tasks_text(autopilot.hand_tasks))
	add_button(&"auto_give_back", tr("AUTO_GIVE_BACK"), _on_give_back)


## "Main and jib: you", or "" when the crew has every task.
static func hand_tasks_text(tasks: Dictionary) -> String:
	var names: PackedStringArray = PackedStringArray()
	for pair: Array in TASK_KEYS:
		if tasks.has(pair[0]):
			names.append(TranslationServer.translate(String(pair[1])))
	if names.is_empty():
		return TranslationServer.translate("AUTO_HAND_NONE")
	var joined: String = names[0]
	for i: int in range(1, names.size()):
		if i == names.size() - 1:
			joined += " " + TranslationServer.translate("AUTO_AND") + " "
		else:
			joined += ", "
		joined += names[i].to_lower()
	return TranslationServer.translate("AUTO_HAND_TASKS") % joined


## Same as L3: all three assists on or off together.
func _on_all(on: bool) -> void:
	if on != autopilot.enabled:
		autopilot.toggle()
	_refresh()


func _on_helm(on: bool) -> void:
	autopilot.assist_helm = on


func _on_trim(on: bool) -> void:
	autopilot.assist_trim = on


func _on_reef(on: bool) -> void:
	autopilot.assist_reef = on


func _on_anchor(on: bool) -> void:
	autopilot.auto_anchor = on


func _on_give_back() -> void:
	autopilot.hand_tasks.clear()
	_refresh()


## Rebuilds and keeps focus on the same row.
func _refresh() -> void:
	var focused: StringName = &""
	var owner_c: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	for id: StringName in ids():
		if item(id) == owner_c:
			focused = id
	build()
	if focused != &"":
		focus_item(focused)
