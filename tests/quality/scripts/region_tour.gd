extends QualityScript
## region_tour (tickets 54, 68): auto-sail in the Calder Islands region from the start off Port Calder
## to Palm Cay, to off Blue Lagoon's pass, to Saltwind, through deep-water waypoints. Markers:
## stop_<n> when auto-sail arrives at each named stop, over_lagoon when the boat is closest to
## the atoll's pass. The run ends at Saltwind. Ticket 37: result() reports the lateral marks
## passed (the World's ChannelChecker) and how many went by on the wrong side.

## [x, z, name]: name "" = a turning point, otherwise a stop with stills. Ticket 100: written for
## the layout before the islands moved closer, mapped with old_layout() (LayoutMap).
## Checked against the depth map (min depth along each leg 7-20 m); with the wind from 220 deg
## every leg is a reach or a run, so auto-sail does not tack off the line.
const ROUTE: Array = [
	[-700.0, -800.0, ""],
	[1000.0, -1500.0, ""],
	[1916.7, -2166.7, "palm_cay"],  # ticket 100: maps to 460 m NW of Palm Cay, the island ahead to port
	[2500.0, -300.0, ""],
	[2650.0, 300.0, "blue_lagoon_pass"],
	[2250.0, 1500.0, ""],
	[2300.0, 2350.0, "saltwind"],
]
const MIN_DEPTH_M: float = 4.0

var _leg: int = 0
var _next: bool = false  # arrived: the next leg starts on the next tick (auto-sail clears it first)


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	var a: Vector2 = boat.physics.pos
	for w: Array in ROUTE:
		var b: Vector2 = old_layout(Vector2(float(w[0]), float(w[1])))
		var d: float = min_depth(a, b)
		if d < MIN_DEPTH_M:
			push_warning("region_tour: leg to %s is only %.1f m deep" % [b, d])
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
	var lb: Logbook = world.get("logbook") as Logbook
	var ch: ChannelChecker = lb.checker(&"channel") as ChannelChecker if lb != null else null
	if ch == null:
		return {}
	var list: Array = []
	for p: Dictionary in ch.passes:
		(
			list
			. append(
				{
					"id": str(p["id"]),
					"correct": bool(p["correct"]),
					"returning": bool(p["returning"]),
					"t": snappedf(float(p["t"]), 0.1),
				}
			)
		)
	return {"channel_passes": ch.passes.size(), "channel_wrong": ch.wrong, "channel_list": list}


func _go() -> void:
	var w: Array = ROUTE[_leg]
	var p: Vector2 = old_layout(Vector2(float(w[0]), float(w[1])))
	boat.autopilot.set_destination(p, &"point", &"tour")


func _on_arrived(_kind: StringName, _id: StringName) -> void:
	var name: String = String(ROUTE[_leg][2])
	if name != "":
		mark("stop_" + name)
	_leg += 1
	if _leg >= ROUTE.size():
		finish()
		return
	_next = true
