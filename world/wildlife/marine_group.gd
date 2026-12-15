class_name MarineGroup
extends RefCounted
## One group of marine animals of a species (#61): a dolphin pod, a pair of turtles, a
## whale and her calf. MarineLife spawns and despawns whole groups; the behaviours share pod
## timing (ride end, leaps) through `shared`.

var species: SpeciesData
var animals: Array[Animal] = []
var home := Vector2.ZERO  # where the group was spawned (x, z)
var t0: float = 0.0  # MarineLife.time at spawn
var shared: Dictionary = {}
## Issue #17: &"" for a natural group; else the tag of the planned spawn that made it (&"leg").
var tag: StringName = &""


## True when every animal has finished its behaviour.
func finished() -> bool:
	for a: Animal in animals:
		if not a.done:
			return false
	return true
