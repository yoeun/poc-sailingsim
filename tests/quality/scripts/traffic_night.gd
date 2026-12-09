extends "res://tests/quality/scripts/traffic_harbor.gd"
## traffic_night (ticket 36): traffic_harbor at night (the scenario's 21:30): the freighter
## (two white masthead lights, the aft one higher, red and green sidelights, a stern light) and
## motor_1 (sidelights and a steaming light) come out of Port Calder, and at SLOOP_T a sloop
## under sail (sidelights and stern light only) is sent at the player's boat from SLOOP_M away
## (Traffic.spawn_encounter, starboard tack); it keeps clear of the stopped boat.

const SLOOP_T: float = 30.0
const SLOOP_M: float = 170.0

var _sloop: AiBoat


func tick(t: float) -> void:
	super.tick(t)
	if t >= SLOOP_T and _sloop == null and not has_mark("sloop"):
		mark("sloop")
		_sloop = traffic.spawn_encounter(&"sail_port_starboard", {"distance_m": SLOOP_M})


func result() -> Dictionary:
	var r: Dictionary = super.result()
	if _sloop != null and is_instance_valid(_sloop):
		r["sloop_lamps"] = _sloop.lights().lit_ids.map(func(s: StringName) -> String: return str(s))
	return r
