class_name FirstLaunchCard
extends Control
## The first-launch card (ticket 51, spec I26): "New to sailing?" with "Yes, teach me" and "No,
## let me cruise". Shown once: either choice sets Settings progress/first_launch_done. On a Steam
## Deck the Deck graphics preset is picked here (ticket 52 owns presets; until then the name is
## only stored).

signal chosen(teach: bool)

const SECTION := "progress"
const KEY := "first_launch_done"
const DECK_GPU_NAMES: Array[String] = ["Custom GPU 0405", "VanGogh"]

var list: MenuList

@onready var _title: Label = $Center/Panel/Box/Title
@onready var _body: Label = $Center/Panel/Box/Body
@onready var _host: VBoxContainer = $Center/Panel/Box/Items


## Has the first-launch question been answered?
static func done() -> bool:
	return bool(Settings.get_value(SECTION, KEY, false))


## A Steam Deck (the steamdeck feature tag or its GPU's name).
static func is_deck() -> bool:
	if OS.has_feature("steamdeck"):
		return true
	var gpu: String = RenderingServer.get_video_adapter_name()
	for n: String in DECK_GPU_NAMES:
		if gpu.contains(n):
			return true
	return false


## On first launch on a Deck: the Deck graphics preset (Settings.apply_preset once ticket 52
## adds it; until then only Settings graphics/preset).
static func pick_deck_preset(deck: bool) -> void:
	if not deck:
		return
	if Settings.has_method(&"apply_preset"):
		Settings.call(&"apply_preset", &"deck")
	else:
		Settings.set_value("graphics", "preset", "deck")


func _ready() -> void:
	_title.text = tr("FIRST_LAUNCH_TITLE")
	_body.text = tr("FIRST_LAUNCH_BODY")
	list = MenuList.new()
	list.name = "Choices"
	list.item_variation = &"MainMenuItem"
	list.add_button(&"teach", tr("FIRST_LAUNCH_TEACH"), choose.bind(true))
	list.add_button(&"cruise", tr("FIRST_LAUNCH_CRUISE"), choose.bind(false))
	_host.add_child(list)
	list.wire_focus()
	list.focus_first.call_deferred()  # MenuList.focus_first checks it is still in the tree


func choose(teach: bool) -> void:
	Settings.set_value(SECTION, KEY, true)
	chosen.emit(teach)
