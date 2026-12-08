extends QualityScript
## northwest_tour (ticket 44): auto-sail round the Northern Sound's four harbours: from the
## start off Port Harlow to Cedar Island's dock, through Cedar Pass and back, to Otter Island's
## dock, past Shaw Rocks (its seals) and up Glacier Inlet through the narrows to the Ice Bay
## dock, ending 250 m off the glacier's face, heading at it. northwest_tour (the stills) has
## the real tide; northwest_tour_low and _high hold it at the lowest astronomical tide (chart
## datum) and the highest, while the tidal current keeps running. The game clock runs at real
## time (the whole tour is daylight). Markers: stop_<name> as auto-sail arrives at each named
## stop; the run ends at the glacier.

const REGION: StringName = &"northwest"
## [x, z, name]: name "" = a turning point, otherwise a stop with a marker. Checked against the
## depth map at chart datum (warned under MIN_DEPTH_M).
const ROUTE: Array = [
	[-500.0, 950.0, "harlow_view"],
	[-1300.0, -100.0, ""],
	[-2200.0, -420.0, "cedar"],
	[-1200.0, -500.0, ""],
	[-700.0, -1300.0, ""],
	[-800.0, -1980.0, ""],
	[-1057.0, -2235.0, "cedar_pass"],
	[-1300.0, -2480.0, ""],
	[-800.0, -1980.0, ""],
	[-558.0, -1970.0, "otter"],
	[950.0, -700.0, ""],
	[850.0, 900.0, ""],
	[1050.0, 1410.0, "shaw"],
	[900.0, 1150.0, ""],
	[1700.0, 1150.0, ""],
	[2250.0, 2250.0, ""],
	[2533.0, 2557.0, "narrows"],
	[3517.0, 3483.0, "inlet"],
	[4038.0, 4164.0, "ice_bay"],
	[4184.0, 4244.0, "glacier"],
]
const MIN_DEPTH_M: float = 4.0

var _leg: int = 0
var _next: bool = false
var _tide_m: float = NAN  # held tide (m above MSL), NAN = the real one


func setup(parent: Node) -> void:
	RegionIndex.play_id = REGION
	open_water(parent, 0.0, true)
	RegionIndex.play_id = &""
	Clock.day_rate = 1.0  # game time runs at real time: the tour stays in the morning light
	var sid: String = String(sc.id)
	if sid.ends_with("_low") or sid.ends_with("_high"):
		_tide_m = Tide.datum() if sid.ends_with("_high") else -Tide.datum()
		var held: float = _tide_m
		Seabed.tide_fn = func(_t: float) -> float: return held
		Waves.tide_m = held
	else:
		_tide_m = NAN  # the real tide
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	var a: Vector2 = boat.physics.pos
	for w: Array in ROUTE:
		var b := Vector2(float(w[0]), float(w[1]))
		var d: float = min_depth(a, b)
		if d < MIN_DEPTH_M:
			push_warning("northwest_tour: leg to %s is only %.1f m deep" % [b, d])
		a = b
	mark("start")
	boat.autopilot.toggle()
	boat.autopilot.arrived.connect(_on_arrived)
	_go()


func tick(_t: float) -> void:
	if _next:
		_next = false
		_go()


func result() -> Dictionary:
	var missed: int = 0
	for i: int in range(_leg, ROUTE.size()):
		if String(ROUTE[i][2]) != "":
			missed += 1
	return {"tide_m": _tide_m, "legs_done": _leg, "stops_missed": missed}


func _go() -> void:
	var w: Array = ROUTE[_leg]
	boat.autopilot.set_destination(Vector2(float(w[0]), float(w[1])), &"point", &"tour")


func _on_arrived(_kind: StringName, _id: StringName) -> void:
	var name: String = String(ROUTE[_leg][2])
	if name != "":
		mark("stop_" + name)
	if name == "otter":  # seals in the water near Shaw Rocks for the next still
		var ml: MarineLife = world.get("marine_life") as MarineLife
		if ml != null:
			ml.force_spawn(&"harbor_seal", Vector2(1080.0, 1480.0))
	_leg += 1
	if _leg >= ROUTE.size():
		finish()
		return
	_next = true
