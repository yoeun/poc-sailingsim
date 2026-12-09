extends EmergBot
## C13_grounding (ticket 64): gently aground bow-in on sand: wait for her to settle, then back off
## the way she came at full astern with the helm amidships. Fault "stay": never move (time).


func faults() -> Dictionary:
	return {&"stay": "LEARN_FAIL_TIME"}


func test_limit_s() -> float:
	return 60.0 if fault == &"stay" else 0.0


func _drive() -> void:
	rudder(0.0)
	var g: Grounding = world.get(&"grounding") as Grounding
	log_every(2.0, "state %d pen %.2f u %.2f" % [g.state, g.penetration, p.u])
	if fault == &"stay" or t < 3.0:
		return
	throttle_to(0)  # full astern: a gentle sand grounding lets go
