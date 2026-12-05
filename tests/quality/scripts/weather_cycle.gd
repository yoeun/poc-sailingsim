extends QualityScript
## weather_cycle (tickets 13, 68): sunny, partly cloudy, cloudy, rain, stormy, hurricane, sunny,
## 10 min each. The weather is locked (no plan steps); each kind starts with Weather.set_kind, so
## the wind ramps (WindConfig.ramp_time_s) and the visuals blend (visual_blend_per_s) exactly as
## a plan step does. Open water; the boat lies with bare poles (main down, jib rolled away) on
## a mooring at the origin: the script holds its position (it still heaves, rolls, pitches and
## swings; pinning the heading beam on capsized it in the hurricane, see ticket 13), so
## the sea is measured at a still point (no Doppler shift of the wave period). Markers kind_0
## ... kind_6 at each change; result() lists each kind's targets for tools/quality/metrics.py.

const KIND_S: float = 600.0
const SEQUENCE: Array[StringName] = [
	&"sunny", &"partly_cloudy", &"cloudy", &"rain", &"stormy", &"hurricane", &"sunny"
]

var weather: Weather
var _next: int = 0


func setup(parent: Node) -> void:
	open_water(parent, sc.wind_from_deg + 90.0)
	weather = world.get("weather") as Weather
	weather.set_kind_now(SEQUENCE[0], sc.wind_from_deg)
	set_wind(weather.target.wind_kn, sc.wind_from_deg, weather.target.gustiness)
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	mark("kind_0")
	_next = 1


func tick(t: float) -> void:
	if _next < SEQUENCE.size() and t >= float(_next) * KIND_S - 1e-6:
		weather.set_kind(SEQUENCE[_next])
		mark("kind_%d" % _next)
		_next += 1
	var p: BoatPhysics = boat.physics
	p.pos = Vector2.ZERO
	p.u = 0.0
	p.v = 0.0


func result() -> Dictionary:
	var kinds: Array = []
	for i in SEQUENCE.size():
		var k: WeatherKind = weather.kind(SEQUENCE[i])
		(
			kinds
			. append(
				{
					"id": String(k.id),
					"t": float(i) * KIND_S,
					"wind_kn": k.wind_kn,
					"cloud": k.cloud_cover,
					"overcast": k.overcast,
					"dark": k.darkness,
					"rain": k.rain,
					"fog": k.fog_density,
					"light": 1.0 - Weather.AMBIENT_DARKEN * k.darkness,
				}
			)
		)
	var wc: WaterConfig = Waves.cfg()
	return {
		"kind_s": KIND_S,
		"kinds": kinds,
		"wind_ramp_s": Wind.main.config.ramp_time_s,
		"blend_per_s": weather.config.visual_blend_per_s,
		"sea_tau_s": wc.sea_scale_tau_s,
		"sea_ref_wind_mps": wc.ref_wind_mps,
		"sea_wind_exponent": wc.wind_exponent,
		"sea_scale_min": wc.sea_scale_min,
		"sea_scale_max": wc.sea_scale_max,
	}
