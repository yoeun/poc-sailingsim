extends QualityScript
## tides (ticket 39): the boat held still (sails down) just off Turtle Reef's south-west reef
## flat, bow toward the atoll, so the top-down stills show the flat ahead of it at low and high
## water (the stills set the game time). Markers: hold.

const ISLAND: StringName = &"turtle_reef"
const BEARING_DEG: float = 200.0  # from the atoll centre to the boat
const OFF_RING_M: float = 16.0  # boat outside the reef ring line (the flat is 10 m wide outside)
const HOLD_AT_S: float = 5.0

var _p: Vector2
var _heading: float


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	set_wind(sc.wind_kn, sc.wind_from_deg, 0.0)
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	var d: IslandData = world.get("region").island(ISLAND)
	var s := IslandShapes.shape(d) as IslandShapes.AtollShape
	var b: float = deg_to_rad(BEARING_DEG)
	var dir := Vector2(sin(b), -cos(b))
	var l: Vector2 = s.to_local(d.position + dir)
	var ring: float = s.radius_at(atan2(l.y, l.x))
	_p = d.position + dir * (ring + OFF_RING_M)
	_heading = bearing(_p, d.position)
	boat.controls.cmd_furl_tap()  # jib rolled away
	boat.controls.cmd_hoist_or_drop()  # main down
	teleport(_p, _heading)


func tick(t: float) -> void:
	var bp: BoatPhysics = boat.physics
	bp.pos = _p
	bp.heading = _heading
	bp.u = 0.0
	bp.v = 0.0
	bp.yaw_rate = 0.0
	if t >= HOLD_AT_S and not has_mark("hold"):
		mark("hold")


func result() -> Dictionary:
	return {"x": _p.x, "z": _p.y, "depth_now_m": Seabed.depth(_p)}
