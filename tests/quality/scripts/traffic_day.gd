extends QualityScript
## traffic_day (ticket 36): the Calder Islands with all 8 AI boats for 2 game hours (10 real
## minutes at x1, from 07:55): the freighter leaves Port Calder at 08:00, the motorboats and
## sloops through the morning. The player's boat lies at a visitor berth (out of the rules).
## Reports AI-AI hull contacts, AI groundings, every finished encounter with both roles (one
## gives way and the other stands on, or both give way head-on) and the trips started.

var _traffic: Traffic


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	var w: Node = world
	var dk: DockingSequence = w.get("docking") as DockingSequence
	var d: DockData = dk.dock_by_id(&"port_calder_visitor")
	if d != null:
		var free: Array[int] = dk.free_berths(d)
		if not free.is_empty():
			dk.dock_now(d, free[free.size() - 1], false)
	_traffic = w.get("traffic") as Traffic
	_traffic.spawn_fleet()
	main_aoa_deg = NAN
	jib_aoa_deg = NAN


func tick(_t: float) -> void:
	pass


func result() -> Dictionary:
	var list: Array = []
	var wrong: int = 0
	for e: Dictionary in _traffic.encounter_log:
		var ok: bool = bool(e.get("ok", false))
		wrong += 0 if ok else 1
		(
			list
			. append(
				{
					"a": str(e["a"]),
					"b": str(e["b"]),
					"role_a": Colregs.Role.keys()[int(e["role_a"])],
					"role_b": Colregs.Role.keys()[int(e["role_b"])],
					"min_m": snappedf(float(e["min_m"]), 0.1),
					"t": snappedf(float(e["t"]), 0.1),
					"ok": ok,
				}
			)
		)
	var trips: int = 0
	var states: Dictionary = {}
	for b: AiBoat in _traffic.boats():
		trips += b.trips
		states[str(b.id)] = (
			"%s trips %d at %s" % [AiBoat.State.keys()[b.state], b.trips, b.pos.round()]
		)
	return {
		"ai_contacts": _traffic.ai_contacts,
		"ai_groundings": _traffic.ai_groundings,
		"encounters": list.size(),
		"encounters_wrong": wrong,
		"encounter_list": list,
		"trips": trips,
		"boats": states,
	}
