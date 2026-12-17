extends QualityScript
## big_seas (#118): the sea of four kinds of weather in the open north-east of the Calder Islands,
## Sunny, Rain, Stormy and the largest Hurricane, each settled; then Port Calder's entrance in Stormy.
## The weather is forced (the long waves are there at once) and locked; the boat lies with bare
## poles. KIND_S each: the bow comes round to the weather before the stills at the end.

const KIND_S: float = 40.0
const SEQUENCE: Array[StringName] = [&"sunny", &"rain", &"stormy", &"hurricane", &"stormy"]
const OPEN_SEA := Vector2(2600.0, -2500.0)
const HARBOUR := Vector2(-567.8, 202.2)
const HARBOUR_HEADING_DEG: float = 70.0

var _next: int = 0


func setup(parent: Node) -> void:
	big_seas = true
	open_water(parent, sc.wind_from_deg + 60.0, true)
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	teleport(OPEN_SEA, deg_to_rad(sc.wind_from_deg + 60.0))


func tick(t: float) -> void:
	if _next < SEQUENCE.size() and t >= float(_next) * KIND_S - 1e-6:
		var weather: Weather = world.get("weather") as Weather
		weather.set_kind_now(SEQUENCE[_next], sc.wind_from_deg)
		set_wind(weather.target.wind_kn, sc.wind_from_deg, weather.target.gustiness)
		if _next == SEQUENCE.size() - 1:
			teleport(HARBOUR, deg_to_rad(HARBOUR_HEADING_DEG))
		mark("sea_%d" % _next)
		_next += 1
	if _next == SEQUENCE.size():
		boat.physics.pos = HARBOUR
		boat.physics.u = 0.0
		boat.physics.v = 0.0
