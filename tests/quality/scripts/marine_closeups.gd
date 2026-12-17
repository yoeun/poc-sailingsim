extends QualityScript
## marine_closeups (#27): the Northern Sound in summer (day 180), 10:00, partly cloudy, the
## boat stopped (sails down). Each northern marine mammal at its encounter distance, placed by
## MarineLife.force_spawn. The look camera's bearing is fixed per still, so at each marker the
## boat is moved (at rest) to put the subject at that bearing and distance from the camera (the
## look camera sits LOOK_AHEAD_M ahead of the boat, back_m -8).
## (1) 0 s: 98 m off Shaw Rocks' south shore, looking at a group of hauled-out seals
## ("seal_rocks"). (2) 15 s: 4 harbour seals 28 m ahead, 200 m off that shore, sent up to breathe
## ("seal_heads" when 3 are breathing). (3) 40 s: open water west of the islands, an orca pod
## 120 m west ("orca_near" just after the first blow, and the clip). (4) 80 s: a pod 300 m west
## ("orca_far"). (5) 110 s: a humpback 300 m west blows, the camera low ("blow_sky").
## (6) 135 s: a humpback 150 m west blows once ("humpback_back"), swims shallow and fluke-dives
## 200 m off ("humpback_fluke"). (7) 185 s: 40 m off the weather buoy with its hauled-out seal
## (#17, "seal_buoy"). Markers: at_rocks, seals, seals_up, orcas, orca_blow, orcas_far,
## orca_far_blow, sky_whale, sky_blow, whale, whale_blow, fluke, at_buoy.

const REGION: StringName = &"northwest"
const SUMMER_DAYS: float = 120.0  # day 60 + 120: day 180
const SHAW: StringName = &"shaw"
const ROCKS_CAM_M: float = 90.0  # #115: was 150
const ROCKS_BEARING_DEG: float = 35.0  # the look camera's bearing at Shaw Rocks (stills 1, 2)
const CLUSTER_M: float = 80.0
const SEALS_AT_S: float = 15.0
const SEALS_OFF_M: float = 200.0  # off the seals' shore
const SEALS_CAM_M: float = 28.0
const SEALS: int = 4
const SEALS_UP: int = 4
const OPEN := Vector2(-2600.0, -2500.0)  # 60 m, open water west of the islands
const WEST: float = 270.0  # the look bearing over open water (the sun behind the camera)
const ORCA_AT_S: float = 40.0
const ORCA_NEAR_M: float = 120.0
const ORCAS: int = 5
const ORCA_FAR_AT_S: float = 80.0
const ORCA_FAR_M: float = 300.0
const SKY_AT_S: float = 110.0
const SKY_M: float = 300.0
const WHALE_AT_S: float = 135.0
const WHALE_M: float = 155.0  # just outside WhaleCycle.AVOID_NEAR_M: it keeps crossing the view
const POD_GAP_M: float = 14.0  # the pod strung out along its course (no clump in the telephoto)
const FLUKE_M: float = 200.0
const FLUKE_AWAY_DEG: float = 35.0
const BUOY_AT_S: float = 185.0
const BUOY_CAM_M: float = 40.0
const LOOK_AHEAD_M: float = 8.0  # the stills' back_m -8

var _ml: MarineLife
var _blows: int = 0
var _whale: Animal
var _seals_seen: PackedStringArray = []


func result() -> Dictionary:
	return {"seals_at_seals_up": _seals_seen}


func setup(parent: Node) -> void:
	RegionIndex.play_id = REGION
	open_water(parent, 0.0, true)
	RegionIndex.play_id = &""
	Clock.game_time += SUMMER_DAYS * 86400.0
	_ml = world.get("marine_life") as MarineLife
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	helm_on = true
	_ml.clear()
	_place_for(_shaw(), ROCKS_BEARING_DEG, ROCKS_CAM_M + LOOK_AHEAD_M)
	mark("at_rocks")


func tick(t: float) -> void:
	if t >= SEALS_AT_S and not has_mark("seals"):
		_seals()
	var up_n: int = SEALS_UP if t < SEALS_AT_S + 12.0 else SEALS_UP - 1  # all up, or most later
	if has_mark("seals") and not has_mark("seals_up") and _breathing() >= up_n:
		mark("seals_up")
		for a: Animal in _ml.active():
			_seals_seen.append(
				(
					"%s %.1f m %s y %.2f"
					% [
						a.behaviour.state_name(),
						a.xz().distance_to(boat.physics.pos),
						a.done,
						a.pos.y
					]
				)
			)
	if t >= ORCA_AT_S and not has_mark("orcas"):
		_line_up(_spawn(&"orca", ORCA_NEAR_M, ORCAS))
		mark("orcas")
	if has_mark("orcas") and not has_mark("orca_blow") and _blew():
		_recentre(&"orca", ORCA_NEAR_M)
		mark("orca_blow")
	if t >= ORCA_FAR_AT_S and not has_mark("orcas_far"):
		_line_up(_spawn(&"orca", ORCA_FAR_M, ORCAS))
		mark("orcas_far")
	if has_mark("orcas_far") and not has_mark("orca_far_blow") and _blew():
		_recentre(&"orca", ORCA_FAR_M)
		mark("orca_far_blow")
	if t >= SKY_AT_S and not has_mark("sky_whale"):
		_spawn(&"humpback", SKY_M, 1)
		mark("sky_whale")
	if has_mark("sky_whale") and not has_mark("sky_blow") and _blew():
		_recentre(&"humpback", SKY_M)
		mark("sky_blow")
	if t >= WHALE_AT_S and not has_mark("whale"):
		_whale = _spawn(&"humpback", WHALE_M, 1)[0]
		_whale.leaps = 1  # no breach: this one fluke-dives
		_whale.behaviour.set("_blows_left", 1)
		mark("whale")
	if has_mark("whale") and not has_mark("whale_blow") and _blew():
		_recentre(&"humpback", WHALE_M)
		# Then it swims away at FLUKE_AWAY_DEG off the line of sight: the fluke-dive is seen from
		# three-quarters behind (the flukes' span, not their edge).
		var b: float = deg_to_rad(WEST + FLUKE_AWAY_DEG)
		_whale.behaviour.set("_course", Vector2(sin(b), -cos(b)))
		mark("whale_blow")
	if has_mark("whale_blow") and not has_mark("fluke") and not has_mark("at_buoy"):
		if _whale.behaviour.state == WhaleCycle.State.FLUKE:
			_recentre(&"humpback", FLUKE_M)
			mark("fluke")
	if t >= BUOY_AT_S and not has_mark("at_buoy"):
		_at_buoy()
	drive()


## The hauled-out seals on Shaw Rocks' shore facing the camera (seen along ROCKS_BEARING_DEG):
## the centre (x, z) of the largest group within CLUSTER_M of one another.
func _shaw() -> Vector2:
	var isl: Island = island(SHAW)
	var centre: Vector2 = isl.data.position
	var b: float = deg_to_rad(ROCKS_BEARING_DEG)
	var toward_cam := -Vector2(sin(b), -cos(b))
	var seals: Array[Vector2] = []
	for ch: Node in isl.get_children():
		if ch is Node3D and String(ch.name).begins_with("Seal"):
			var p: Vector3 = (ch as Node3D).global_position
			if (Vector2(p.x, p.z) - centre).normalized().dot(toward_cam) > 0.5:
				seals.append(Vector2(p.x, p.z))
	var best := centre
	var best_n: int = 0
	for a: Vector2 in seals:
		var c := Vector2.ZERO
		var n: int = 0
		for q: Vector2 in seals:
			if q.distance_to(a) < CLUSTER_M:
				c += q
				n += 1
		if n > best_n:
			best_n = n
			best = c / float(n)
	return best


## 40 m off the weather buoy, clear of animals (its seal slides in only within 30 m).
func _at_buoy() -> void:
	_ml.clear()
	for m: MarkData in (world.get("region") as RegionData).marks:
		if m.kind == MarkData.Kind.SPECIAL:
			_place_for(m.position, WEST, BUOY_CAM_M + LOOK_AHEAD_M)
	mark("at_buoy")


## Moves the boat (heading north) so `at` lies on compass bearing `bearing_deg`, `dist` m off.
func _place_for(at: Vector2, bearing_deg: float, dist: float) -> void:
	var b: float = deg_to_rad(bearing_deg)
	teleport(at - Vector2(sin(b), -cos(b)) * dist, 0.0)


func _seals() -> void:
	_ml.clear()
	var b: float = deg_to_rad(ROCKS_BEARING_DEG)
	var dir := Vector2(sin(b), -cos(b))
	var p: Vector2 = _shaw() - dir * SEALS_OFF_M
	teleport(p, 0.0)
	var got: Array[Animal] = _ml.force_spawn(
		&"harbor_seal", p + dir * (SEALS_CAM_M + LOOK_AHEAD_M), SEALS
	)
	for i: int in got.size():
		got[i].behaviour.set("_breathe_at", _ml.time + 0.2 * float(i))
		got[i].face(dir.orthogonal() * (1.0 if i % 2 == 0 else -1.0))  # in profile
	mark("seals")


func _breathing() -> int:
	var n: int = 0
	for a: Animal in _ml.active():
		if a.species.id == &"harbor_seal" and a.behaviour.state == SurfaceBreathe.State.BREATHE:
			n += 1
	return n


## A group of `species` `dist` m west of the camera (the boat in open water, heading north).
func _spawn(species: StringName, dist: float, count: int) -> Array[Animal]:
	_ml.clear()
	teleport(OPEN, 0.0)
	_blows = _ml.fx.blow_count
	var dir: Vector2 = Vector2(sin(deg_to_rad(WEST)), -cos(deg_to_rad(WEST)))
	return _ml.force_spawn(species, OPEN + dir * (dist + LOOK_AHEAD_M), count)


## Strings a pod out along its course, POD_GAP_M apart, alternately a little to either side.
func _line_up(pod: Array[Animal]) -> void:
	if pod.is_empty():
		return
	var c: Vector3 = pod[0].pos
	var along: Vector2 = pod[0].heading_dir()
	var side: Vector2 = along.orthogonal()
	for i: int in pod.size():
		var off: Vector2 = (
			along * (float(i) - float(pod.size() - 1) * 0.5) * POD_GAP_M
			+ side * (3.0 if i % 2 == 0 else -3.0)
		)
		pod[i].pos = Vector3(c.x + off.x, pod[i].pos.y, c.z + off.y)


func _blew() -> bool:
	if _ml.fx.blow_count > _blows:
		_blows = _ml.fx.blow_count
		return true
	return false


## Moves the boat so the group's centre is `dist` m west of the camera.
func _recentre(species: StringName, dist: float) -> void:
	var c := Vector2.ZERO
	var n: int = 0
	for a: Animal in _ml.active():
		if a.species.id == species:
			c += a.xz()
			n += 1
	if n == 0:
		return
	_place_for(c / float(n), WEST, dist + LOOK_AHEAD_M)
