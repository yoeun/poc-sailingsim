extends QualityScript
## logbook_screen (ticket 42): the Cruise skills logbook screen over a sailing game. The boat
## sails a beam reach in the home region; five skills were ticked earlier on different game
## days (a scratch learn.json, never the player's); at OPEN_AT_S the screen opens over the World
## as the pause menu shows it (its own dim, the HUD hidden by the still). No lesson files exist
## yet (ticket 64), so every available row reads "Lesson K2 coming later". Marker: logbook.

const PROGRESS: String = "user://quality/logbook_learn.json"
const OPEN_AT_S: float = 8.0
const SCREEN_SCENE: String = "res://ui/menus/logbook_screen.tscn"
const LAYER: int = 50  # the pause menu's layer
## skill id -> [game day, hour]: the ticks shown.
const TICKS: Dictionary = {
	&"points_of_sail": [1, 11.25],
	&"tack_jibe": [1, 14.6],
	&"reefing": [2, 9.4],
	&"channel": [3, 16.1],
	&"heave_to": [4, 10.75],
}

var screen: LogbookScreen


func setup(parent: Node) -> void:
	DirAccess.make_dir_recursive_absolute(PROGRESS.get_base_dir())
	DirAccess.remove_absolute(PROGRESS)
	LearnProgress.path = PROGRESS
	LearnProgress.load_file()
	var now: float = Clock.game_time
	for id: StringName in TICKS:
		var at: Array = TICKS[id]
		Clock.game_time = (int(at[0]) - 1) * 86400.0 + float(at[1]) * 3600.0
		LearnProgress.tick_skill(id)
	Clock.game_time = now
	open_water(parent, sc.wind_from_deg + 90.0, true)
	target_heading = heading_for_twa(90.0)
	boat.physics.u = 3.0
	boat.snap_visual()
	helm_on = true


func tick(t: float) -> void:
	if t >= OPEN_AT_S and screen == null:
		var lb: Logbook = world.get("logbook")
		var layer := CanvasLayer.new()
		layer.layer = LAYER
		world.add_child(layer)
		screen = (load(SCREEN_SCENE) as PackedScene).instantiate() as LogbookScreen
		screen.rows = lb.rows()
		layer.add_child(screen)
		mark("logbook")
	drive()
