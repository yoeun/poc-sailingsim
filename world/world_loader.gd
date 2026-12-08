class_name WorldLoader
extends RefCounted
## Builds a World in steps for the loading screen (ticket 53, spec section 20): the World is
## added staged (World.staged), then World.build_next runs one step per frame, so the bar moves:
## region data and Seabed (10%), the islands one by one (to 60%), the sea floor mesh (75%, waits
## for its worker), the chart bake (85%), marks, docks and every system (90%), the save if any
## (95%), then live: the first sim step and one rendered frame of every material behind the
## screen (100%). progress fires in increasing order and ends at 1.0; done hands over the World.

signal progress(fraction: float, label: String)
signal done(world: Node)

const WORLD_SCENE := "res://world/world.tscn"
const WARMUP_FRAMES: int = 2  # the first sim step and a rendered frame of every material

## Where the World goes (default: the tree's root, as the game's scene).
var parent: Node
var world: Node
var fraction: float = 0.0
var steps: int = 0


## options: the New game screen's choices (Game.new_game_options) or {}; pending_save: a save
## to continue (SaveGame.read) or {}. Runs over several frames; await done or this call.
func load_world(options: Dictionary, pending_save: Dictionary = {}) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if parent == null:
		parent = tree.root
	Game.new_game_options = options.duplicate()
	Game.pending_load = pending_save
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("staged", true)
	parent.add_child(world)
	await tree.process_frame
	while true:
		var st: Dictionary = world.call("build_next")
		steps += 1
		var wait: Callable = st["wait"]
		while wait.is_valid() and not bool(wait.call()):
			await tree.process_frame
		_report(float(st["fraction"]), str(st["label"]))
		if bool(st["done"]):
			break
		await tree.process_frame
	for i: int in WARMUP_FRAMES:
		await tree.process_frame
	done.emit(world)


func _report(f: float, label: String) -> void:
	f = maxf(f, fraction)
	fraction = f
	progress.emit(f, TranslationServer.translate(label))
