extends QualityScript
## dive_patch (ticket 43): the boat held still (sails down) in Turtle Reef's lagoon near the east
## edge of the reef-wall dive site (a 0.5 m seabed patch with extra coral heads), bow north, so
## the top-down still shows the patch's coral heads and its east edge, where it meets the
## region's 5 m seabed. Markers: hold.

const PATCH: StringName = &"turtle_reef_wall"
const FROM_EAST_EDGE_M: float = 25.0
const HOLD_AT_S: float = 5.0

var _p: Vector2
var _heading: float = 0.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	set_wind(sc.wind_kn, sc.wind_from_deg, 0.0)
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	var r: RegionData = world.get("region")
	for sp: SeabedPatch in r.patches:
		if sp.id == PATCH:
			_p = Vector2(sp.rect.end.x - FROM_EAST_EDGE_M, sp.rect.get_center().y)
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
