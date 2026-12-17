class_name SaveRegistry
extends RefCounted
## The parts of a World that SaveGame saves and loads, in order (#57). Moved out of world.gd
## (#130) to keep that file under gdlint's line limit; w is the World.


static func register_world(w: Node, boat: PlayerBoat) -> void:
	SaveGame.clear_registry()
	SaveGame.owner = w
	SaveGame.register(&"clock", Clock, true)
	SaveGame.register(&"wind", Wind.main, true)
	SaveGame.register(&"waves", WavesState.new())
	SaveGame.register(&"weather", w.get("weather"), true)
	SaveGame.register(&"squalls", w.get("squalls"), true)
	SaveGame.register(&"economy", w.get("economy"))
	SaveGame.register(&"physics", boat.physics, true)
	SaveGame.register(&"controls", boat.controls, true)
	SaveGame.register(&"motor", boat.motor, true)
	SaveGame.register(&"anchor", boat.anchor, true)
	SaveGame.register(&"autopilot", boat.autopilot, true)
	SaveGame.register(&"grounding", w.get("grounding"), true)
	SaveGame.register(&"hull", w.get("hull_state"), true)
	SaveGame.register(&"systems", w.get("boat_systems"))
	SaveGame.register(&"emergencies", w.get("emergencies"))
	SaveGame.register(&"docking", w.get("docking"))
	SaveGame.register(&"track", w.get("track"))
	SaveGame.register(&"plot", w.get("plot"))
	SaveGame.register(&"tow", w.get("tow"))
	SaveGame.register(&"contact", w.get("hull_contact"), true)
	SaveGame.register(&"ai_boats", w.get("traffic"))
	if w.get("island_flow") != null:
		SaveGame.register(&"island_flow", w.get("island_flow"))
	if w.get("ice_field") != null:
		SaveGame.register(&"ice", w.get("ice_field"), true)
