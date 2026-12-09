extends Node
## Global game state: seed and mode. The Clock is advanced by World.sim_step.

const RNG_WIND: int = 101
const RNG_WEATHER: int = 202
const RNG_ISLANDS: int = 303
const RNG_MARKET: int = 404
const RNG_TRAFFIC: int = 505
const RNG_WILDLIFE: int = 606
const RNG_SQUALLS: int = 707
const RNG_PLOT: int = 808  # ticket 38: hand-bearing compass errors
const RNG_BREAKDOWNS: int = 909  # ticket 61: Cruise random breakdowns

var seed_text: String = "1234"
var seed: int = 1234
var mode: StringName = &"cruise"
## Debug tools on (F2-F5 panels, T, the [ ] , . F8 F9 keys): OS.is_debug_build(). Tests set it
## false to check that a release build creates none of them (ticket 67).
var debug_build: bool = OS.is_debug_build()
## Ticket 25: a save (SaveGame.read) for the next World to load; World._ready restores it and
## clears this. The main menu (51) and the slots (53) set it, then change to the World scene.
var pending_load: Dictionary = {}
## Ticket 51: the New game screen's choices for the next World (World._enter_tree and _ready
## apply them, then clear this): { "start_hour": float, "seed_text": String, "region": StringName
## (a RegionIndex id),
## "message": String (optional tr key shown once the game starts) }.
var new_game_options: Dictionary = {}
## Ticket 57: the Learn lesson the next World sets up (Game.mode &"learn"; LearnProgress.open_lesson
## sets it, a Retry keeps it). World reads it in Learn mode only.
var pending_lesson: StringName = &""
## True until the first Cruise game has been started once (Settings progress/first_cruise_done).
var first_cruise: bool:
	get:
		return not bool(Settings.get_value("progress", "first_cruise_done", false))
	set(v):
		Settings.set_value("progress", "first_cruise_done", not v)


func _ready() -> void:
	InputSetup.apply_defaults()
	InputSetup.apply_overrides()


func set_seed(text: String) -> void:
	seed_text = text
	if text.is_valid_int() and not text.begins_with("-") and not text.begins_with("+"):
		seed = int(text)
	else:
		seed = hash(text)


func rng_seed(offset: int) -> int:
	return seed + offset
