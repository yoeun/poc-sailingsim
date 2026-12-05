extends QualityScript
## day_24h (tickets 14, 68): 24 game hours at day rate 12 (7,200 s), from 00:00 on day 1 in
## sunny weather. Open water; the boat lies with bare poles on a mooring at the origin (the
## script holds its position, it still swings and rolls), so only the light changes. result()
## gives tools/quality/metrics.py what it needs to compute sunrise and sunset with the latitude
## formula on its own (sun_times) and the light floor (light_curve).


func setup(parent: Node) -> void:
	open_water(parent, sc.wind_from_deg + 90.0)
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	main_aoa_deg = NAN
	jib_aoa_deg = NAN


func tick(_t: float) -> void:
	var p: BoatPhysics = boat.physics
	p.pos = Vector2.ZERO
	p.u = 0.0
	p.v = 0.0


func result() -> Dictionary:
	return {
		"lat_deg": GeoUtil.origin_lat_deg,
		"lon_deg": GeoUtil.origin_lon_deg,
		"tz_h": SunCalc.tz_hours(),
		"start_day_of_year": Clock.config.start_day_of_year,
		"day_rate": Clock.day_rate,
		"night_floor": SunCalc.NIGHT_FLOOR,
	}
