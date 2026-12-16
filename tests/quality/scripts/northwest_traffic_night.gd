extends "res://tests/quality/scripts/northwest_traffic_day.gd"
## northwest_traffic_night (#11): the fishing lights at night (21:30, clear sky). The fishing boats
## are home at that hour (they come in by the afternoon), so two of them are sent back to their
## grounds for the shot: fish_1 (other fishing gear: an all-round red lamp over an all-round
## white one, sidelights, stern light) and fish_3, a trawler (green over white). The player's boat
## is the camera's stand NIGHT_SIDE_M off each work line, the first marker "fisher_night"
## (fish_1), then "trawler_night" (fish_3).

const TRAWLER_ID: StringName = &"fish_3"
const NIGHT_SIDE_M: float = 150.0
const NIGHT_ALONG_M: float = 140.0
const SWITCH_S: float = 45.0
const MIN_STAND_DEPTH_M: float = 20.0

var _trawl_a: Vector2
var _trawl_dir: Vector2
var _switched: bool = false


func _stage_boats() -> void:
	for id: StringName in [FISH_ID, TRAWLER_ID]:
		var b: AiBoat = traffic.boat_by_id(id)
		b.place_working(0, Clock.game_time + 6.0 * 3600.0)
	var t: AiBoat = traffic.boat_by_id(TRAWLER_ID)
	_trawl_a = t.data.work_route[0]
	_trawl_dir = (t.data.work_route[1] - _trawl_a).normalized()


func _to_fish_view() -> void:
	_to_view(_fish_a + _fish_dir * NIGHT_ALONG_M, _fish_dir)


## The camera's stand NIGHT_SIDE_M off `at`, on the south side of the work line unless that is
## shallow or land (the trawler's ground lies by Shaw Rocks: its west side then).
func _to_view(at: Vector2, dir: Vector2) -> void:
	var side: Vector2 = _south_side(dir)
	if Seabed.depth_below_lat(at + side * NIGHT_SIDE_M) < MIN_STAND_DEPTH_M:
		side = -side
	hold_p = at + side * NIGHT_SIDE_M
	teleport(hold_p, bearing(hold_p, at))


func tick(t: float) -> void:
	var fish: AiBoat = traffic.boat_by_id(FISH_ID)
	if not has_mark("fisher_night") and (fish.pos - _fish_a).dot(_fish_dir) >= NIGHT_ALONG_M:
		mark("fisher_night")
		_view_t = t
	if _view_t >= 0.0 and not _switched and t >= _view_t + SWITCH_S:
		_switched = true
		var tr: AiBoat = traffic.boat_by_id(TRAWLER_ID)
		_to_view(tr.pos + tr.vel * 4.0, _trawl_dir)
		mark("trawler_night")
	var bp: BoatPhysics = boat.physics
	bp.pos = hold_p
	bp.u = 0.0
	bp.v = 0.0
	bp.yaw_rate = 0.0
	bp.heading = target_heading
	drive()
