extends QualityScript
## leg_encounters_nw (#17): the Northern Sound in summer (day 180), 10:00, sunny. The boat
## lies 60 m off the weather buoy (a harbour seal hauled out on it), then 40 m off a crab-pot
## float string, then sails the Harlow - Ice Bay route where the leg planner sends orcas
## (LegPlanner.force with EncounterConfig.whales set to orca for this run: in summer the planner
## would pick a humpback). Markers: at_seal_buoy, at_pots, orca_blow.

const REGION: StringName = &"northwest"
const SUMMER_DAYS: float = 120.0  # day 60 + 120: day 180
const SEAL_OFF_M: float = 60.0
const POTS_AT_S: float = 20.0
const POTS_OFF_M: float = 14.0
const POTS_END_M: float = 22.0
const ORCA_AT_S: float = 40.0
const ORCA_FORCE_S: float = 8.0
const ROUTE_F: float = 0.55  # along Harlow - Ice Bay
const FALLBACK_S: float = 60.0

var lp: LegPlanner
var _ml: MarineLife
var _buoy: MarkData
var _pots: Array[MarkData] = []
var _orca: Animal
var _blows: int = 0
var _to: Vector2


func setup(parent: Node) -> void:
	RegionIndex.play_id = REGION
	open_water(parent, 0.0, true)
	RegionIndex.play_id = &""
	Clock.game_time += SUMMER_DAYS * 86400.0
	lp = world.get("leg_planner") as LegPlanner
	_ml = world.get("marine_life") as MarineLife
	var r: RegionData = world.get("region")
	for m: MarkData in r.marks:
		if m.kind == MarkData.Kind.SPECIAL:
			_buoy = m
		elif m.kind == MarkData.Kind.FLOAT and m.label == "2":
			_pots.append(m)
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	_stop()
	var p: Vector2 = _buoy.position + Vector2(0.0, 1.0).rotated(0.5) * SEAL_OFF_M
	teleport(p, bearing(p, _buoy.position) + 0.3)
	mark("at_seal_buoy")


func tick(t: float) -> void:
	if t >= POTS_AT_S and not has_mark("at_pots"):
		var c: Vector2 = _centre(_pots)
		var along: Vector2 = (_pots[_pots.size() - 1].position - _pots[0].position).normalized()
		# Beyond one end and to the side: the whole string in the frame, running away.
		var half: float = _pots[0].position.distance_to(_pots[_pots.size() - 1].position) * 0.5
		var p: Vector2 = c - along * (half + POTS_END_M) + along.orthogonal() * POTS_OFF_M
		teleport(p, bearing(p, c) + 0.3)
		mark("at_pots")
	if t >= ORCA_AT_S and not has_mark("leg"):
		var e: Dictionary = RouteMarks.dock_entrances(world.get("region"))
		var a: Vector2 = e[&"harlow_cargo"][0]
		_to = e[&"ice_bay_dock"][0]
		var p: Vector2 = a.lerp(_to, ROUTE_F)
		teleport(p, bearing(p, _to))
		boat.controls.main_state = BoatControls.MainState.UP
		boat.autopilot.toggle()
		boat.autopilot.set_destination(_to, &"point")
		mark("leg")
	if has_mark("leg") and not has_mark("orca") and t >= ORCA_AT_S + ORCA_FORCE_S:
		_force_orcas()
	if _orca != null and not has_mark("orca_blow") and _ml.fx.blow_count > _blows:
		mark("orca_blow")
	if has_mark("orca") and not has_mark("orca_blow") and t >= ORCA_AT_S + FALLBACK_S:
		push_warning("leg_encounters_nw: no orca blow seen, marked anyway")
		mark("orca_blow")
	if has_mark("orca_blow") and t >= float(_marks["orca_blow"]) + 15.0:
		finish()
	drive()


func look_bearing_deg(shot: String) -> float:
	var at := Vector2.INF
	match shot:
		"enc_seal_buoy":
			at = _buoy.position
		"enc_crab_pots":
			at = _centre(_pots)
		"enc_orca":
			if _orca != null and is_instance_valid(_orca):
				at = _orca.xz()
	if not at.is_finite():
		return NAN
	return rad_to_deg(bearing(boat.physics.pos, at))


func result() -> Dictionary:
	var m: Mark = (world.get("marks_layer") as MarksLayer).mark(_buoy.id)
	return {"seal_out": m != null and m.seal_out(), "pots": _pots.size()}


func _force_orcas() -> void:
	mark("orca")
	_blows = _ml.fx.blow_count
	var cfg: EncounterConfig = lp.config.duplicate()
	cfg.whales = PackedStringArray(["orca"])
	cfg.whale_ring_m = Vector2(240.0, 270.0)  # nearer than the planner's 350-700 m
	var keep: EncounterConfig = lp.config
	lp.config = cfg
	if lp.force(&"whale"):
		var animals: Array = lp.current.get("animals", [])
		if not animals.is_empty():
			_orca = animals[0]
	lp.config = keep


func _stop() -> void:
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	helm_on = true


static func _centre(ms: Array[MarkData]) -> Vector2:
	var c := Vector2.ZERO
	for m: MarkData in ms:
		c += m.position / float(ms.size())
	return c
