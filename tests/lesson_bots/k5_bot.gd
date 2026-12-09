extends RoadBot
## K5 Rules of the road (ticket 64): motor for the first three encounters, then sail; give way
## with a 35 degree alteration as soon as the roles begin. Faults: "hold" holds course on the
## crossing (give-way failure), "stand" stops the engine before the crossing (so the player
## stands on as a sailing boat) and turns anyway, "close" alters early when overtaking then
## comes back to pass 40 m off
## the boat it overtakes.


func faults() -> Dictionary:
	return {
		&"hold": "LESSON_ROAD_FAIL_GIVE_WAY",
		&"stand": "LESSON_ROAD_FAIL_STAND_ON",
		&"close": "LESSON_ROAD_FAIL_TOO_CLOSE",
	}


func _drive() -> void:
	var i: int = encounter_index()
	var j: EncounterJudge = judge()
	trim()
	if fault == &"stand" and i >= 1:
		engine(-1)
	elif i < 3:
		engine(4)
	else:
		engine(-1)
	var h: float = road_heading()
	if i == 1 and j != null:
		if fault == &"hold":
			h = deg_to_rad(base_deg)
		elif fault == &"stand" and j.is_stand_on():
			h = deg_to_rad(base_deg + 40.0)
	var ahead: bool = j != null and (j.other.pos - p.pos).dot(p.forward()) > 0.0
	if i == 2 and j != null and fault == &"close" and j.acted and ahead:
		# Overtaking: after an early alteration, come back to pass 40 m off her side.
		var o: AiBoat = j.other
		var side: Vector2 = Vector2(cos(o.heading), sin(o.heading))  # her starboard side
		h = bearing_to(o.pos + side * 40.0 + Vector2(sin(o.heading), -cos(o.heading)) * 20.0)
	elif i == 2 and j != null and fault == &"close" and j.acted:
		h = deg_to_rad(base_deg)
	helm(h)
	if j != null:
		log_every(
			5.0,
			(
				"i %d role %d tcpa %.0f d %.0f hd %.0f stw %.1f"
				% [i, j.role, j.tcpa_s, j.distance(p), rad_to_deg(p.heading), stw_kn()]
			)
		)
	else:
		log_every(
			10.0,
			"i %d wait hd %.0f stw %.1f eng %d" % [i, rad_to_deg(p.heading), stw_kn(), motor.state]
		)
