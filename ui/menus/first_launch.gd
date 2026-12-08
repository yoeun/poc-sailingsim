class_name FirstLaunchCard
extends Control
## The first-launch card (ticket 51, spec I26): "New to sailing?" with "Yes, teach me" and "No,
## let me cruise". Shown once: either choice sets Settings progress/first_launch_done. The
## graphics preset is picked here: Steam Deck on a Deck, High on the Mac (ticket 52).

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


## On first launch: the Deck graphics preset and a 40 fps cap on a Deck (ticket 52), else the
## High preset unless the player already has one.
static func pick_deck_preset(deck: bool) -> void:
	if deck:
		Settings.apply_preset(&"deck")
		Settings.set_value("display", "frame_cap", 40)
	elif not Settings.cfg.has_section_key("graphics", "preset"):
		Settings.apply_preset(&"high")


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
