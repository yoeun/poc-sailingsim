class_name LoadingScreen
extends CanvasLayer
## The loading screen (ticket 53, spec section 20): the region at sunset (the main menu's scene,
## rendered once into user://loading_bg.png; else flat #0e2333), the region's name, a random tip
## (data/tips.csv through tr()) and a progress bar with the step's label. It is the scene the
## menus change to for a new game or a load: it runs a WorldLoader with Game.new_game_options /
## Game.pending_load, then makes the World the current scene and frees itself.

const SCENE_PATH := "res://ui/menus/loading_screen.tscn"
const BG_PATH := "user://loading_bg.png"
const BG_COLOR := Color("#0e2333")
const TIPS_PATH := "res://data/tips.en.translation"

## Start loading in _ready (the quality still turns it off and shows a fixed progress).
var auto_start: bool = true
var loader: WorldLoader
var bg_path: String = BG_PATH

@onready var _bg: TextureRect = $Root/Background
@onready var _fill: ColorRect = $Root/Fill
@onready var _region: Label = $Root/Bottom/Box/Region
@onready var _tip: Label = $Root/Bottom/Box/Tip
@onready var _bar: ProgressBar = $Root/Bottom/Box/Bar
@onready var _step: Label = $Root/Bottom/Box/Step


func _ready() -> void:
	_fill.color = BG_COLOR
	show_background()
	_tip.text = random_tip()
	var opts: Dictionary = Game.new_game_options
	var save: Dictionary = Game.pending_load
	_region.text = region_name(save, opts)
	var lesson: LessonData = LearnSetup.pending()  # ticket 57: a lesson shows its id and title
	if lesson != null:
		_region.text = "%s  %s" % [lesson.id, tr(lesson.title_key)]
	show_progress(0.0, "")
	if auto_start:
		start.call_deferred(opts, save)


func start(opts: Dictionary, save: Dictionary) -> void:
	loader = WorldLoader.new()
	loader.progress.connect(show_progress)
	loader.done.connect(_on_done)
	loader.load_world(opts, save)


func show_progress(fraction: float, label: String) -> void:
	_bar.value = clampf(fraction, 0.0, 1.0) * 100.0
	_step.text = label


func show_tip(text: String) -> void:
	_tip.text = text


func show_background() -> void:
	_bg.texture = null
	if FileAccess.file_exists(bg_path):
		var img := Image.load_from_file(bg_path)
		if img != null and not img.is_empty():
			_bg.texture = ImageTexture.create_from_image(img)


## The region's name from the index ("Calder Islands").
static func region_name(save: Dictionary, opts: Dictionary) -> String:
	var id: String = str(save.get("region", "")) if not save.is_empty() else ""
	if id == "":
		id = str(opts.get("region", RegionIndex.default_id()))
	var e: Dictionary = RegionIndex.main().entry(StringName(id))
	var key: String = str(e.get("name_key", ""))
	return TranslationServer.translate(key) if key != "" else ""


## Every tip key in data/tips.csv.
static func tip_keys() -> Array[String]:
	var out: Array[String] = []
	var t := load(TIPS_PATH) as Translation
	if t == null:
		return out
	for k: String in t.get_message_list():
		out.append(k)
	out.sort()
	return out


static func random_tip() -> String:
	var keys: Array[String] = tip_keys()
	if keys.is_empty():
		return ""
	return TranslationServer.translate(keys[randi() % keys.size()])


func _on_done(world: Node) -> void:
	var tree: SceneTree = get_tree()
	tree.current_scene = world
	queue_free()
