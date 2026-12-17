class_name VariedWind
extends RefCounted
## Issue #120: the World's side of the wind that varies across the map. Attaches the islands'
## bends and swirls and the pattern, starts an older save's flow in the loaded wind, and moves both
## on once after a skip.


## Attaches the islands' flow (with every island's harbour buoys) and the pattern to w; returns
## the flow. Call before the weather gives the pattern its kind.
static func attach(w: Wind, islands: Array[Island]) -> IslandFlow:
	var flow: IslandFlow = RegionLoader.attach_island_flow(w)
	for isl: Island in islands:
		for p: Vector2 in isl.mooring_points():
			flow.add_harbour(p)
	w.attach_pattern(WindPattern.new(w.config, Game.rng_seed(Game.RNG_WIND) + 20))
	return flow


## After loading save: a save from before the flow was saved starts it in the loaded wind.
static func after_load(flow: IslandFlow, save: Dictionary) -> void:
	var systems: Dictionary = save.get("systems", {})
	if flow != null and not systems.has("island_flow"):
		flow.from_dict({})


## After a skip that moved the clock, so the map looks new afterwards.
static func after_skip(w: Wind, flow: IslandFlow) -> void:
	if w.pattern != null:
		w.pattern.skip_ahead()
	if flow != null:
		flow.skip_ahead()
