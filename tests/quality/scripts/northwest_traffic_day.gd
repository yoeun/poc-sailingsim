extends QualityScript
## northwest_traffic_day (#11): the Northern Sound's traffic by day (11:57, sunny). The player's boat
## is only the camera's stand, held in place. First it lies FISH_SIDE_M off the work line of fish_1
## (a gillnetter working its ground at 3 kn: the day shape, two black cones, up its mast), the
## marker "fish_view" when the fisher has run FISH_ALONG_M along its line; then it is moved to
## FERRY_SIDE_M off the ferry's track FERRY_ALONG_M beyond the harbour's outer route point (the
## ferry leaves Port Harlow at 12:00), the marker "ferry_before" when the ferry is 40 m short of
## the abeam point. Reports AI contacts and groundings, the ferry's lateness and the fishing boats'
## states.

const REGION: StringName = &"northwest"
const FERRY_ID: StringName = &"harlow_ferry"
const FISH_ID: StringName = &"fish_1"
const FERRY_ALONG_M: float = 350.0
const FERRY_SIDE_M: float = 130.0
const OUT_INDEX: int = 4  # the ferry route's point 60 m outside the harbour gap
const FISH_ALONG_M: float = 140.0
const FISH_SIDE_M: float = 130.0
const MOVE_AFTER_S: float = 40.0  # the fisher still is taken after "fish_view" + its settle time

var traffic: Traffic
var hold_p: Vector2
var _ferry_track: Vector2
var _ferry_dir: Vector2
var _fish_a: Vector2
var _fish_dir: Vector2
var _moved: bool = false
var _view_t: float = -1.0


func setup(parent: Node) -> void:
	RegionIndex.play_id = REGION
	open_water(parent, 0.0, true)
	RegionIndex.play_id = &""
	traffic = world.get("traffic") as Traffic
	traffic.spawn_fleet()
	traffic.play_sounds = false
	_stage_boats()
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.controls.cmd_furl_tap()
	boat.physics.main_sheet = 1.0
	var ferry: AiBoat = traffic.boat_by_id(FERRY_ID)
	var r: PackedVector2Array = ferry.data.routes[0]
	_ferry_dir = (r[OUT_INDEX + 1] - r[OUT_INDEX]).normalized()
	_ferry_track = r[OUT_INDEX] + _ferry_dir * FERRY_ALONG_M
	var fish: AiBoat = traffic.boat_by_id(FISH_ID)
	_fish_a = fish.data.work_route[0]
	_fish_dir = (fish.data.work_route[1] - _fish_a).normalized()
	_to_fish_view()
	helm_on = true


## Day: every fishing boat is on its ground already (the game started at 11:57, Traffic
## places them). Night overrides this.
func _stage_boats() -> void:
	pass


func _to_fish_view() -> void:
	var at: Vector2 = _fish_a + _fish_dir * FISH_ALONG_M
	var side: Vector2 = _south_side(_fish_dir)
	hold_p = at + side * FISH_SIDE_M
	teleport(hold_p, bearing(hold_p, at))


## The unit normal of dir that points toward the south (+z): the sun is behind the camera, which
## looks north.
static func _south_side(dir: Vector2) -> Vector2:
	var n := Vector2(-dir.y, dir.x)
	return n if n.y > 0.0 else -n


func tick(t: float) -> void:
	var fish: AiBoat = traffic.boat_by_id(FISH_ID)
	if not has_mark("fish_view") and (fish.pos - _fish_a).dot(_fish_dir) >= FISH_ALONG_M:
		mark("fish_view")
		_view_t = t
	if _view_t >= 0.0 and not _moved and t >= _view_t + MOVE_AFTER_S:
		_moved = true
		var side := Vector2(-_ferry_dir.y, _ferry_dir.x)
		if side.y > 0.0:
			side = -side  # the north side: the sun is behind the camera
		hold_p = _ferry_track + side * FERRY_SIDE_M
		teleport(hold_p, bearing(hold_p, _ferry_track))
	var ferry: AiBoat = traffic.boat_by_id(FERRY_ID)
	if (
		_moved
		and not has_mark("ferry_before")
		and ferry.is_moving()
		and (ferry.pos - _ferry_track).dot(_ferry_dir) > -40.0
	):
		mark("ferry_before")
	# The boat is only the camera's stand: held where it is.
	var bp: BoatPhysics = boat.physics
	bp.pos = hold_p
	bp.u = 0.0
	bp.v = 0.0
	bp.yaw_rate = 0.0
	bp.heading = target_heading
	drive()


func result() -> Dictionary:
	var states: Dictionary = {}
	var max_late: float = 0.0
	var departures: int = 0
	for b: AiBoat in traffic.boats():
		states[str(b.id)] = (
			"%s trips %d at %s" % [AiBoat.State.keys()[b.state], b.trips, b.pos.round()]
		)
		if b.id == FERRY_ID:
			max_late = b.late_s
			departures = b.trips
	return {
		"ai_contacts": traffic.ai_contacts,
		"ai_groundings": traffic.ai_groundings,
		"ferry_late_s": snappedf(max_late, 1.0),
		"ferry_departures": departures,
		"boats": states,
		"fish_view_bearing_deg":
		snappedf(rad_to_deg(bearing(hold_p, _fish_a + _fish_dir * FISH_ALONG_M)), 1.0),
		"ferry_view_bearing_deg": snappedf(rad_to_deg(bearing(hold_p, _ferry_track)), 1.0),
	}
