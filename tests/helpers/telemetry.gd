class_name Telemetry
extends RefCounted
## 10 Hz CSV recorder of a World's boat and weather (ticket 12); ticket 68 turns it into metrics.
## "light" is the day/night light level 0..1 (ticket 14, SunCalc.light_level).

const COLUMNS := [
	"t",
	"x",
	"z",
	"heading_deg",
	"sog_kn",
	"stw_kn",
	"heel_deg",
	"pitch_deg",
	"roll_rate_dps",
	"rudder_deg",
	"main_sheet",
	"jib_sheet",
	"reef",
	"furl",
	"tws_kn",
	"twa_deg",
	"aws_kn",
	"awa_deg",
	"gust",
	"wave_h_m",
	"weather",
	"light",
	"grounded",
	"penetration_m",
	"hull_damage",
	# ticket 68: quality metrics
	"wind_from_deg",
	"leeway_deg",
	"yaw_rate_dps",
	"main_aoa_deg",
	"jib_aoa_deg",
	"main_luff",
	"jib_luff",
	"heave_m",
	"water_h_m",
	"throttle",
	# ticket 13: the weather's wind, sea and blended visuals
	"wx_base_kn",
	"wx_sea_scale",
	"wx_blend",
	"wx_cloud",
	"wx_overcast",
	"wx_dark",
	"wx_rain",
	"wx_fog",
	"wx_light",
	"wx_sky",
	# ticket 14: game time and the sun
	"game_time_s",
	"sun_elev_deg",
	"moon_energy",
]
const PERIOD_S: float = 0.1
const KN: float = 0.514444

var weather: String = ""  # the scenario's weather kind; the weather's target kind once it runs

var _file: FileAccess
var _next_t: float = 0.0


func _init(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		push_error("Telemetry: cannot write %s" % path)
		return
	_file.store_line(",".join(COLUMNS))
	_next_t = Clock.sim_time


## Call every tick; writes a row every 0.1 s of sim time.
func sample(world: Node) -> void:
	if _file == null or Clock.sim_time < _next_t - 1e-6:
		return
	_next_t += PERIOD_S
	var boat: PlayerBoat = world.call("boat")
	var p: BoatPhysics = boat.physics
	var cel: Celestial = Celestial.main
	var g: Grounding = world.get("grounding") as Grounding
	var wx: Weather = Weather.main
	var row: PackedStringArray = [
		"%.2f" % Clock.sim_time,
		"%.2f" % p.pos.x,
		"%.2f" % p.pos.y,
		"%.1f" % rad_to_deg(p.heading),
		"%.2f" % (p.sog / KN),
		"%.2f" % (p.stw / KN),
		"%.2f" % rad_to_deg(p.heel),
		"%.2f" % rad_to_deg(p.vis_pitch) if p.visuals else "",
		"%.2f" % rad_to_deg(p.heel_rate),
		"%.2f" % rad_to_deg(p.rudder),
		"%.3f" % p.main_sheet,
		"%.3f" % p.jib_sheet,
		str(p.reef),
		"%.3f" % p.jib_furl,
		"%.2f" % (p.tws / KN),
		"%.1f" % rad_to_deg(p.twa),
		"%.2f" % (p.aws / KN),
		"%.1f" % rad_to_deg(p.awa),
		"%.3f" % Wind.main.gust_at(p.pos),
		"%.2f" % Waves.significant_height(),
		String(wx.target.id) if wx != null else weather,
		"%.4f" % (cel.light_level if cel != null else 1.0),
		"1" if g != null and g.is_grounded() else "0",
		"%.3f" % (g.penetration if g != null else 0.0),
		"%.2f" % p.hull_damage,
		"%.1f" % rad_to_deg(Wind.main.speed_from_at(p.pos).y),
		"%.2f" % rad_to_deg(p.leeway),
		"%.2f" % rad_to_deg(p.yaw_rate),
		"%.2f" % rad_to_deg(p.main_aoa),
		"%.2f" % rad_to_deg(p.jib_aoa),
		"1" if p.main_luffing else "0",
		"1" if p.jib_luffing else "0",
		"%.3f" % p.vis_height if p.visuals else "",
		"%.3f" % Waves.height(p.pos),
		"%.3f" % _throttle(boat),
		"%.3f" % (Wind.main.base_speed / KN),
		"%.4f" % Waves.sea_scale,
	]
	row.append_array(_weather_cols(wx))
	row.append("%.1f" % Clock.game_time)
	row.append("%.4f" % SunCalc.elevation_deg(Clock.game_time))
	row.append("%.4f" % (cel.moon.light_energy if cel != null else 0.0))
	_file.store_line(",".join(row))


static func _weather_cols(wx: Weather) -> PackedStringArray:
	if wx == null:
		return ["", "", "", "", "", "", "", ""]
	return [
		"%.4f" % wx.blend,
		"%.4f" % wx.cloud_cover,
		"%.4f" % wx.overcast,
		"%.4f" % wx.darkness,
		"%.4f" % wx.rain,
		"%.6f" % wx.fog_density,
		"%.4f" % wx.light_level,
		"%.4f" % wx.sky_color.get_luminance(),
	]


static func _throttle(boat: PlayerBoat) -> float:
	if boat.motor == null or boat.motor.state != Motor.State.RUNNING:
		return 0.0
	return boat.motor.throttle


func close() -> void:
	if _file != null:
		_file.close()
		_file = null
