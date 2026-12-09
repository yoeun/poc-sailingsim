extends EmergBot
## C13_rigging (ticket 64): beat on port tack; when the windward shroud parts, tack at once so it
## is to leeward, then tuck in reef 1. Fault "no_tack": hold on (dismasted).


func faults() -> Dictionary:
	return {&"no_tack": "MSG_EMERG_DISMASTED"}


func _drive() -> void:
	var at: float = float(cval(&"started_at"))
	trim()
	if at < 0.0 or fault == &"no_tack" or checker.elapsed - at < 2.0:
		helm_twa(-45.0)
		return
	helm_twa(48.0)
	if twa_deg() > 35.0 and not mem.has("reef"):
		mem["reef"] = true
		cmd("reef_in")
	log_every(2.0, "twa %.0f heel %.0f reef %d" % [twa_deg(), rad_to_deg(p.heel), controls.reef])
