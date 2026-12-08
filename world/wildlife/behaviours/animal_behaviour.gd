class_name AnimalBehaviour
extends RefCounted
## Base of the marine animal behaviours (ticket 29): a small state machine per animal, stepped by
## MarineLife at the simulation rate. A behaviour moves its Animal (pos, vel, leaps), sets its
## swim beat, and sets Animal.done when the animal has left (MarineLife then despawns the group).
## Behaviours never touch the boat or the simulation.

var state: int = 0
var state_t: float = 0.0  # seconds in the current state


func start(_a: Animal, _ml: MarineLife) -> void:
	pass


func step(_a: Animal, _ml: MarineLife, _dt: float) -> void:
	pass


## Name of the current state (tests, debug).
func state_name() -> String:
	return str(state)


func _go(s: int) -> void:
	state = s
	state_t = 0.0
