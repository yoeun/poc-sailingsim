extends Node
## Global game state: seed, mode, and the physics tick that drives the Clock.

const RNG_WIND: int = 101
const RNG_WEATHER: int = 202
const RNG_ISLANDS: int = 303
const RNG_MARKET: int = 404
const RNG_TRAFFIC: int = 505
const RNG_WILDLIFE: int = 606
const RNG_SQUALLS: int = 707
const MAX_DELTA: float = 0.1

var seed_text: String = "1234"
var seed: int = 1234
var mode: StringName = &"cruise"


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


func _physics_process(delta: float) -> void:
	Clock.advance(minf(delta, MAX_DELTA))
