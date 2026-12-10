class_name DebugMenu
extends PanelContainer
## Debug F2 (ticket 67): a centred list of test scenes and debug actions. Later tickets add
## theirs with DebugMenu.register(label, callable); the list is rebuilt each time it opens.
## Debug tooling: labels are not translated (excluded from release builds).

const WIDTH: float = 360.0
const TRIANGLE_SCENE := "res://tests/triangle.tscn"
const TRIANGLE_CONDITIONS: Array[String] = ["12", "06", "18", "23"]

## Items other tickets registered: [{ label: String, action: Callable }], in order.
static var _registry: Array[Dictionary] = []
static var _livery_i: int = 0  # ticket 87: the last livery preset cycled to

var world: Node  # the World (boat(), set_test_seabed())
var list: MenuList


## Adds an item (or replaces the one with the same label).
static func register(label: String, action: Callable) -> void:
	unregister(label)
	_registry.append({"label": label, "action": action})


static func unregister(label: String) -> void:
	for i: int in range(_registry.size() - 1, -1, -1):
		if _registry[i]["label"] == label:
			_registry.remove_at(i)


static func registered_labels() -> Array[String]:
	var out: Array[String] = []
	for it: Dictionary in _registry:
		out.append(String(it["label"]))
	return out


func _init() -> void:
	name = "DebugMenu"
	custom_minimum_size = Vector2(WIDTH, 0.0)
	set_anchors_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	theme_type_variation = &"MenuPanel"
	var box := VBoxContainer.new()
	add_child(box)
	var title := Label.new()
	title.text = "Debug (F2)"
	title.theme_type_variation = &"MenuTitle"
	box.add_child(title)
	list = MenuList.new()
	list.name = "List"
	box.add_child(list)


## Rebuilds the list and focuses its first item.
func open() -> void:
	rebuild()
	visible = true
	list.wire_focus()
	list.focus_first()


func close() -> void:
	var f: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f != null and is_ancestor_of(f):
		f.release_focus()
	visible = false


## Built-in items, then registered ones (invalid callables are skipped).
func rebuild() -> void:
	list.clear()
	for c: String in TRIANGLE_CONDITIONS:
		var label: String = "Triangle course (%d kn)" % int(c)
		list.add_button(StringName("triangle_" + c), label, _run.bind(open_triangle.bind(c)))
	list.add_button(&"reload", "Reload world", _run.bind(reload_world))
	for id: StringName in RegionIndex.main().ids():  # ticket 44, until the new game screen (51)
		var label: String = "Sail in region: %s" % RegionIndex.main().display_name(id)
		list.add_button(StringName("region_" + String(id)), label, _run.bind(sail_in.bind(id)))
	list.add_button(&"dest", "Toggle auto-sail destination 1 nm upwind", _run.bind(_toggle_dest))
	list.add_button(&"livery", "Cycle boat livery preset", _run.bind(cycle_livery))
	list.add_button(&"seabed_on", "Set seabed: 6 m sand everywhere", _run.bind(_seabed.bind(true)))
	list.add_button(&"seabed_off", "Clear seabed override", _run.bind(_seabed.bind(false)))
	list.add_button(&"chart_png", "Save chart base PNG (user://)", _run.bind(_save_chart))
	for id: StringName in MarineLife.MOBILE:
		var label: String = "Spawn marine life: %s" % id
		list.add_button(StringName("spawn_" + String(id)), label, _run.bind(_spawn.bind(id)))
	var i: int = 0
	for it: Dictionary in _registry:
		var action: Callable = it["action"]
		if action.is_valid():
			list.add_button(StringName("reg_%d" % i), String(it["label"]), _run.bind(action))
		i += 1


## Changes scene to the triangle course with condition "06", "12", "18" or "23".
func open_triangle(condition: String) -> void:
	TriangleCourse.next_condition = condition
	get_tree().change_scene_to_file.call_deferred(TRIANGLE_SCENE)


func reload_world() -> void:
	get_tree().reload_current_scene.call_deferred()


## Reloads the world in region id (RegionIndex.play_id; a new game in it, ticket 44).
func sail_in(id: StringName) -> void:
	RegionIndex.play_id = id
	get_tree().reload_current_scene.call_deferred()


func _run(action: Callable) -> void:
	close()
	action.call()


func _toggle_dest() -> void:
	var boat: PlayerBoat = world.call("boat") as PlayerBoat if world != null else null
	if boat != null:
		boat.toggle_debug_destination()


## Ticket 20: the baked chart base layer of the loaded region as user://chart_base.png.
func _save_chart() -> void:
	var path: String = ChartBaseBaker.save_png("user://chart_base.png", self)
	if path != "":
		print("Chart base saved: " + ProjectSettings.globalize_path(path))


## Ticket 29: a group of this species near the boat (MarineLife.force_spawn).
func _spawn(id: StringName) -> void:
	var ml: MarineLife = world.get("marine_life") as MarineLife if world != null else null
	if ml != null:
		ml.force_spawn(id)


## Ticket 87: paints the player's boat in the next livery preset (the boat keeps its name).
func cycle_livery() -> void:
	var boat: PlayerBoat = world.call("boat") as PlayerBoat if world != null else null
	if boat == null:
		return
	_livery_i += 1
	var pal: LiveryPalette = LiveryPalette.main()
	boat.apply_livery(pal.preset(_livery_i, boat.livery.name if boat.livery != null else ""))
	if not pal.presets.is_empty():
		print("Livery preset: " + pal.presets[posmod(_livery_i, pal.presets.size())].resource_name)


func _seabed(on: bool) -> void:
	if world != null:
		world.call("set_test_seabed", on)
