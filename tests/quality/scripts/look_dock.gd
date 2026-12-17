extends "res://tests/quality/scripts/docking.gd"
## look_dock: the docking run (Palm Cay), kept for its berth: stills of the boat lying at the
## T-head with the village and the palms behind, for the art style test (the clay look,
## world/clay_look.gd). The look camera aims from the boat at the island's centre, turned by
## the shot's entry in TURN_DEG (a three-quarter view).

const TURN_DEG: Dictionary = {"dock_quarter": 40.0, "dock_quarter_far": -35.0}


func look_bearing_deg(shot: String) -> float:
	var best: Island = null
	var p: Vector2 = boat.physics.pos
	for isl: Island in world.get("islands"):
		if best == null or isl.data.position.distance_to(p) < best.data.position.distance_to(p):
			best = isl
	if best == null:
		return NAN
	return rad_to_deg(bearing(p, best.data.position)) + float(TURN_DEG.get(shot, 0.0))
