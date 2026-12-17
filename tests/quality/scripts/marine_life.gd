extends QualityScript
## marine_life (#61): the Calder Islands region at 10:00, sunny, sails down throughout.
## (1) The boat lies off a reef fish school on Turtle Reef's reef flat (still "fish_reef", top
## down). (2) At 25 s it is moved into the Blue Lagoon with mantas gliding ahead; one leaps
## (still "mantas_lagoon", chase low, mid-leap). (3) At 55 s it is moved to open water north of
## the region with a humpback 130 m ahead (still "whale_blow", chase, just after its first blow).
## (4) At 90 s it motors east at full ahead in open water and a dolphin pod is spawned 150 m
## abeam; they come to the bow (still "dolphins_bow" at a leap and the clip, side camera). (5) From 240 s
## every species is forced around the boat while it motors on to 600 s: the wildlife timing.
## Markers: at_reef, at_lagoon, manta_leap, at_whale, blow, motoring, riding, dolphins_up,
## crowd.

const REEF_ISLAND: StringName = &"turtle_reef"
const REEF_BOAT_M: float = 17.0  # from the school's centre: clear of its scatter
const LAGOON := Vector2(3352.5, 497.5)  # 7 m of sand in the Blue Lagoon (layout 1: old_layout())
const LAGOON_HEADING_DEG: float = 200.0
const MANTA_AHEAD_M: float = 20.0
const MANTA_SIDE_M: float = 12.0  # to starboard: clear of the boat in the chase view
const LAGOON_AT_S: float = 25.0
const MANTAS: int = 3
const LEAP_AT_S: float = 28.0
const WHALE_AT_S: float = 55.0
const WHALE_SPOT := Vector2(-400.0, -4700.0)  # 60 m, 3 km and more from land
const WHALE_AHEAD_M: float = 130.0
const WHALE_OFF_BOW: float = 0.52  # rad: the still looks past the boat, not over it
const DOLPHIN_AT_S: float = 90.0
const DOLPHIN_SPOT := Vector2(800.0, -4700.0)
const DOLPHIN_HEADING_DEG: float = 90.0
const POD_ABEAM_M: float = 150.0
const POD_AT_S: float = 96.0
const CROWD_AT_S: float = 240.0
const FULL_AHEAD: int = 5
const DT: float = 1.0 / 60.0

var _ml: MarineLife
var _wildlife_usec := PackedInt32Array()  # one sample per frame
var _blows: int = 0
var _manta: Animal


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	_ml = world.get("marine_life") as MarineLife
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	helm_on = true
	var c: Vector3 = _reef_school()
	var off: Vector2 = Vector2(c.x, c.z) + _deep_side(Vector2(c.x, c.z)) * REEF_BOAT_M
	teleport(off, bearing(off, Vector2(c.x, c.z)) + PI * 0.5)
	mark("at_reef")


func tick(t: float) -> void:
	if runner.get("mode") == "telemetry":
		_time_wildlife()
	if t >= LAGOON_AT_S and not has_mark("at_lagoon"):
		teleport(old_layout(LAGOON), deg_to_rad(LAGOON_HEADING_DEG))
		_ml.force_spawn(&"manta", old_layout(LAGOON) + _ahead(MANTA_AHEAD_M, MANTA_SIDE_M), MANTAS)
		mark("at_lagoon")
	if t >= LEAP_AT_S and t < WHALE_AT_S - 3.0 and not has_mark("manta_leap"):
		_manta = _manta_in_view()
		if _manta != null:
			(_manta.behaviour as GlideLeap).leap_requested = true
			mark("manta_leap")
	if t >= WHALE_AT_S and not has_mark("at_whale"):
		teleport(WHALE_SPOT, 0.0)
		_ml.clear()
		var at: Vector2 = WHALE_SPOT + boat.physics.forward().rotated(WHALE_OFF_BOW) * WHALE_AHEAD_M
		_ml.force_spawn(&"humpback", at)
		_blows = _ml.fx.blow_count
		mark("at_whale")
	if has_mark("at_whale") and not has_mark("blow") and _ml.fx.blow_count > _blows:
		mark("blow")
	if t >= DOLPHIN_AT_S and not has_mark("motoring"):
		teleport(DOLPHIN_SPOT, deg_to_rad(DOLPHIN_HEADING_DEG))
		_ml.clear()
		boat.motor.cmd_toggle()
		mark("motoring")
	if has_mark("motoring") and boat.motor.state == Motor.State.RUNNING:
		if boat.motor.step_index != FULL_AHEAD:
			boat.motor.cmd_set_step(FULL_AHEAD)
	if t >= POD_AT_S and not has_mark("pod"):
		var f: Vector2 = boat.physics.forward()
		_ml.force_spawn(&"dolphin", boat.physics.pos + Vector2(-f.y, f.x) * POD_ABEAM_M)
		mark("pod")
	if has_mark("pod") and not has_mark("dolphins_up"):
		_watch_pod()
	if t >= CROWD_AT_S and not has_mark("crowd"):
		_crowd()
		mark("crowd")
	drive()


func result() -> Dictionary:
	return {
		"wildlife_ms_p999": percentile_ms(_wildlife_usec, 0.999),
		"wildlife_ms_max": percentile_ms(_wildlife_usec, 1.0),
		"fish_schools": _ml.fish.count() if _ml != null else 0,
	}


## The telemetry run has no frames: the fish schools' per-frame update runs here, and the cost
## of one frame of marine life (the last sim step + the fish update) is recorded.
func _time_wildlife() -> void:
	var cam: Vector3 = Vector3(boat.physics.pos.x, 10.0, boat.physics.pos.y)
	_ml.fish.update(DT, cam, _ml)
	_wildlife_usec.append(_ml.step_usec + _ml.fish.update_usec)


## Marks "riding" when two dolphins are at the bow, then "dolphins_up" at the first leap ahead
## of the bow (the bow camera sees it), near the top of its arc.
func _watch_pod() -> void:
	var at_bow: int = 0
	var leaping: bool = false
	var bow: Vector2 = _ml.bow()
	for a: Animal in _ml.active():
		if a.species.id != &"dolphin":
			continue
		if a.xz().distance_to(bow) < 6.0:
			at_bow += 1
		var ahead: bool = (a.xz() - bow).dot(boat.physics.forward()) > 0.5
		if a.airborne and ahead and a.vel.y < 1.0 and a.pos.y > a.surface() + 0.6:
			leaping = true
	if not has_mark("riding") and at_bow >= 2:
		mark("riding")
	if has_mark("riding") and leaping:
		mark("dolphins_up")


## A point `ahead` m forward and `side` m to starboard of the boat.
func _ahead(ahead: float, side: float) -> Vector2:
	var f: Vector2 = boat.physics.forward()
	return f * ahead + Vector2(-f.y, f.x) * side


## A manta (not in the air) where the low chase camera sees it best, clear of the boat: 10-28 m
## ahead and 6-16 m to either side; null while none is.
func _manta_in_view() -> Animal:
	var f: Vector2 = boat.physics.forward()
	var r := Vector2(-f.y, f.x)
	for a: Animal in _ml.active():
		if a.species.id != &"manta" or a.airborne:
			continue
		var rel: Vector2 = a.xz() - boat.physics.pos
		var along: float = rel.dot(f)
		var side: float = absf(rel.dot(r))
		if along >= 10.0 and along <= 28.0 and side >= 6.0 and side <= 16.0:
			return a
	return null


## Every mobile species around the boat at once (the timing's worst case).
func _crowd() -> void:
	var p: Vector2 = boat.physics.pos
	var f: Vector2 = boat.physics.forward()
	_ml.force_spawn(&"sea_turtle", p + f * 60.0)
	_ml.force_spawn(&"manta", p + f * 80.0 + Vector2(-f.y, f.x) * 30.0)
	_ml.force_spawn(&"reef_shark", p + f * 70.0 - Vector2(-f.y, f.x) * 30.0)
	_ml.force_spawn(&"humpback", p + f.rotated(0.5) * 400.0)


## The silver-blue reef fish school of 32 fish or more nearest Turtle Reef's centre (dark backs
## show best from above over the pale reef).
func _reef_school() -> Vector3:
	var c: Vector2 = island(REEF_ISLAND).data.position
	var best := Vector3.ZERO
	var best_d: float = INF
	var centres: PackedVector3Array = _ml.fish.centres()
	var variants: PackedInt32Array = _ml.fish.variants()
	var counts: PackedInt32Array = _ml.fish.fish_counts()
	for i: int in centres.size():
		var s: Vector3 = centres[i]
		var d: float = (
			Vector2(s.x, s.z).distance_to(c)
			+ (0.0 if variants[i] == 0 and counts[i] >= 32 else 1.0e5)
		)
		if d < best_d:
			best_d = d
			best = s
	return best


## Unit direction from p toward the deepest water REEF_BOAT_M away (the boat must float there).
func _deep_side(p: Vector2) -> Vector2:
	var best := Vector2.RIGHT
	var best_d: float = -INF
	for k: int in 16:
		var dir: Vector2 = Vector2.from_angle(TAU * float(k) / 16.0)
		var d: float = Seabed.depth(p + dir * REEF_BOAT_M)
		if d > best_d:
			best_d = d
			best = dir
	return best
