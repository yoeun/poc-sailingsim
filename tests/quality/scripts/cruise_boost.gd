extends QualityScript
## cruise_boost (#135): a Cruise game's ground boost. Auto-sail toward Palm Cay's dock from
## 3 km off with World.ground_boost_on, as in the player's game: the boat covers 2x the ground
## (boost_ground_ratio: ground covered / the physics' own SOG run, open water) while its speed
## through the water stays real; the stills show the speed (bow wave, wake and the foam sliding
## past the hull from the lowered chase camera) and the warp chip with its keys at ×1.
## Markers: start, measured (the ratio's run ends), end.

const PALM: StringName = &"palm_cay_dock"
const LEG_M: float = 3000.0
const BEARINGS_DEG: Array[float] = [340.0, 350.0, 330.0, 10.0, 235.0, 250.0, 220.0]
const MEASURE_FROM_S: float = 20.0
const MEASURE_TO_S: float = 60.0
const RUN_S: float = 90.0

var _from: Vector2 = Vector2.INF
var _sog_run: float = 0.0
var _last_t: float = -1.0
var _ratio: float = -1.0
var _shown_kn: float = 0.0
var _stw_kn: float = 0.0


func setup(parent: Node) -> void:
	ground_boost = true
	open_water(parent, 0.0, true)
	var dest: Vector2 = FullChart.dock_target(PALM, Vector2.ZERO)
	var start: Vector2 = dest + Vector2(0.0, -LEG_M)
	for b: float in BEARINGS_DEG:
		var r: float = deg_to_rad(b)
		var p: Vector2 = dest + Vector2(sin(r), -cos(r)) * LEG_M
		if not Passage.shallow_near(p, Clock.config.passage_stop_shoal_m):
			start = p
			break
	teleport(start, bearing(start, dest))
	boat.physics.u = 3.0
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	var ap: Autopilot = boat.autopilot
	if not ap.enabled:
		ap.toggle()
	ap.set_destination(dest, &"dock", PALM)
	mark("start")


func tick(t: float) -> void:
	var p: BoatPhysics = boat.physics
	if t >= MEASURE_FROM_S and _from == Vector2.INF:
		_from = p.pos
		_last_t = t
	elif _from != Vector2.INF and _ratio < 0.0:
		_sog_run += p.sog * (t - _last_t)
		_last_t = t
		if t >= MEASURE_TO_S:
			_ratio = p.pos.distance_to(_from) / maxf(_sog_run, 1e-6)
			_shown_kn = p.shown_sog / KN
			_stw_kn = p.stw / KN
			mark("measured")
	if t >= RUN_S and not has_mark("end"):
		mark("end")
		finish()


func result() -> Dictionary:
	print(
		"CRUISE BOOST: ground ratio %.3f, shown %.1f kn, STW %.1f kn" % [_ratio, _shown_kn, _stw_kn]
	)
	return {
		"boost_ground_ratio": _ratio,
		"boost_shown_kn": _shown_kn,
		"boost_stw_kn": _stw_kn,
	}
