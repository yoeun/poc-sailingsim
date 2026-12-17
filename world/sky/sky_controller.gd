class_name SkyController
extends Node
## The sky (#47): the World Environment's background is a Sky with shaders/sky.gdshader
## (gradient by sun elevation and weather, sunset glow, sun and phased moon, stars, a cloud deck)
## plus the 3D cloud puffs (Clouds3D). It takes over the background from Weather and hands the
## horizon colour back as the fog colour (Weather._apply_environment asks fog_color_for), so the
## far sea melts into the sky. Ambient light stays Weather's (a colour with the night floor).
## Reads Clock.game_time, SunCalc, Weather.main and Wind.main; created by world.gd, reachable
## as SkyController.main. The shader's uniforms (and so the Sky's radiance map) are refreshed at
## most every RADIANCE_INTERVAL_S real seconds, or at once when game time jumps (skip time).

const RADIANCE_INTERVAL_S: float = 0.5
const JUMP_GAME_S: float = 900.0
## Sky keyframes by sun elevation, degrees, descending: [elevation, zenith, horizon].
const KEYS: Array = [
	[30.0, Color("#2f6fd0"), Color("#a9d6f2")],
	[10.0, Color("#3a73c4"), Color("#f2c48a")],
	[2.0, Color("#3b5ba8"), Color("#ff8a3d")],
	[-2.0, Color("#2c3f86"), Color("#ff5a3c")],
	[-6.0, Color("#1a2050"), Color("#5a2a6b")],
	[-12.0, Color("#060a1c"), Color("#0d1530")],
]
const OVERCAST_ZENITH := Color("#7d8a94")
const OVERCAST_HORIZON := Color("#a5afb6")
const DARKNESS_DIM: float = 0.8
const MOON_ZENITH := Color(0.02, 0.03, 0.07)  # added at full moonlight in the dark
const MOON_HORIZON := Color(0.05, 0.07, 0.14)
const STARS_FROM_DEG: float = -6.0
const STARS_FULL_DEG: float = -12.0
const CLOUD_DRIFT_PER_S: float = 0.002  # cloud_offset += wind x this
const CLOUD_BASE := Color("#f6f8fa")
const SHADE_BASE := Color(0.52, 0.6, 0.76)
const GREY_CLOUD := Color(0.58, 0.6, 0.64)
const MOON_CLOUD := Color(0.3, 0.36, 0.55)

static var main: SkyController
## Optional: (colors_for's Dictionary) -> Dictionary, applied to every sky and fog colour. The
## clay look sets it for its time-of-day grade; invalid = the sky as keyed.
static var color_filter: Callable = Callable()

## Real-time count of shader refreshes (the radiance throttle test reads it).
var radiance_updates: int = 0
var flash: float = 0.0:
	set(v):
		flash = clampf(v, 0.0, 1.0)
		if _mat != null:
			_mat.set_shader_parameter("flash", flash)
var star_alpha: float = 0.0
var horizon_now: Color = Color("#a9d6f2")
var zenith_now: Color = Color("#2f6fd0")
var clouds: Clouds3D
## Issue #74: the region's sky greyness (RegionData.sky_palette "grey", 0..1): the clear-sky
## keyframes mixed this far toward the overcast greys, the fog with them. World sets it.
var grey: float = 0.0

var _env: Environment
var _sky: Sky
var _mat: ShaderMaterial
var _since: float = 0.0
var _last_game_time: float = NAN
var _cloud_offset: Vector2 = Vector2.ZERO


func _init() -> void:
	name = "SkyController"
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/sky.gdshader")
	_sky = Sky.new()
	_sky.sky_material = _mat
	_sky.radiance_size = Sky.RADIANCE_SIZE_64
	_sky.process_mode = Sky.PROCESS_MODE_AUTOMATIC
	clouds = Clouds3D.new()
	clouds.name = "Clouds3D"
	add_child(clouds)


func _enter_tree() -> void:
	main = self


func _exit_tree() -> void:
	if main == self:
		main = null


## The World's Environment gets the sky as its background.
func attach(env: Environment) -> void:
	_env = env
	if env != null:
		env.background_mode = Environment.BG_SKY
		env.sky = _sky
		env.sky_custom_fov = 0.0
	update_now()


func _process(delta: float) -> void:
	var wind: Vector2 = _wind_vec()
	_cloud_offset += wind * CLOUD_DRIFT_PER_S * delta
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	clouds.advance(delta, wind, cam.global_position if cam != null else Vector3.ZERO)
	_since += delta
	var jumped: bool = (
		is_finite(_last_game_time) and absf(Clock.game_time - _last_game_time) > JUMP_GAME_S
	)
	if _since >= RADIANCE_INTERVAL_S or jumped:
		update_now()


## Sky keyframe colours at this sun elevation, mixed toward overcast grey (dimmed with the
## light of the clear sky so a grey night stays dark) and darkened by the storm. { zenith,
## horizon, sun, fog }. `moon` (0..1) adds moonlight blue in the dark.
func colors_for(
	elevation_deg: float, darkness: float, overcast: float, moon: float = 0.0
) -> Dictionary:
	var z: Color = _key_color(elevation_deg, 1)
	var h: Color = _key_color(elevation_deg, 2)
	var day_h: Color = KEYS[0][2]
	var k: float = clampf(h.get_luminance() / day_h.get_luminance(), 0.0, 1.0)
	if grey > 0.0:
		z = z.lerp(OVERCAST_ZENITH * Color(k, k, k), grey)
		h = h.lerp(OVERCAST_HORIZON * Color(k, k, k), grey)
	z = z.lerp(OVERCAST_ZENITH * Color(k, k, k), overcast)
	h = h.lerp(OVERCAST_HORIZON * Color(k, k, k), overcast)
	var dim: float = 1.0 - DARKNESS_DIM * darkness
	z = z * Color(dim, dim, dim)
	h = h * Color(dim, dim, dim)
	if moon > 0.0:
		var dark: float = clampf((-elevation_deg - 2.0) / 10.0, 0.0, 1.0) * moon
		z += MOON_ZENITH * dark
		h += MOON_HORIZON * dark
	z.a = 1.0
	h.a = 1.0
	var c: Dictionary = {
		"zenith": z, "horizon": h, "sun": Celestial.sun_color(elevation_deg), "fog": h
	}
	if color_filter.is_valid():  # the clay look's time-of-day grade (world/clay_look.gd)
		c = color_filter.call(c)
	return c


## The fog (and horizon) colour for this state: what Weather puts in the Environment.
func fog_color_for(elevation_deg: float, darkness: float, overcast: float, moon: float) -> Color:
	return colors_for(elevation_deg, darkness, overcast, moon)["fog"]


## 0 with the sun above -6 degrees, 1 below -12, linear between, x (1 - cloud cover).
static func stars_for(elevation_deg: float, cover: float) -> float:
	var f: float = clampf(
		(STARS_FROM_DEG - elevation_deg) / (STARS_FROM_DEG - STARS_FULL_DEG), 0.0, 1.0
	)
	return f * (1.0 - clampf(cover, 0.0, 1.0))


## Refreshes every sky uniform now (tests, skip time, the throttled tick).
func update_now() -> void:
	_since = 0.0
	_last_game_time = Clock.game_time
	var wx: Weather = Weather.main
	var cover: float = wx.cloud_cover if wx != null else 0.0
	var overcast: float = wx.overcast if wx != null else 0.0
	var darkness: float = wx.darkness if wx != null else 0.0
	var moon: float = wx.night_lift if wx != null else 0.0
	var sd: Vector3 = SunCalc.sun_dir(Clock.game_time)
	var elev: float = rad_to_deg(asin(clampf(sd.y, -1.0, 1.0)))
	var c: Dictionary = colors_for(elev, darkness, overcast, moon)
	zenith_now = c["zenith"]
	horizon_now = c["horizon"]
	star_alpha = stars_for(elev, cover)
	_mat.set_shader_parameter("zenith_color", zenith_now)
	_mat.set_shader_parameter("horizon_color", horizon_now)
	_mat.set_shader_parameter("sun_color", c["sun"])
	_mat.set_shader_parameter("sun_dir", sd)
	_mat.set_shader_parameter("moon_dir", SunCalc.moon_dir(Clock.game_time))
	_mat.set_shader_parameter("moon_phase", SunCalc.moon_phase(Clock.game_time))
	_mat.set_shader_parameter("moon_light", moon)
	_mat.set_shader_parameter("cover", cover)
	_mat.set_shader_parameter("overcast", overcast)
	_mat.set_shader_parameter("darkness", darkness)
	_mat.set_shader_parameter("star_alpha", star_alpha)
	_mat.set_shader_parameter("flash", flash)
	_mat.set_shader_parameter("cloud_offset", _cloud_offset)
	_update_puffs(elev, c, cover, overcast, darkness, moon, sd)
	radiance_updates += 1


func _update_puffs(
	elev: float,
	c: Dictionary,
	cover: float,
	overcast: float,
	darkness: float,
	moon: float,
	sd: Vector3
) -> void:
	var day: float = smoothstep(-8.0, 6.0, elev)
	var bright: float = lerpf(0.07, 1.0, day)
	var dim: float = 1.0 - 0.65 * darkness
	var sun: Color = c["sun"]
	var lit: Color = CLOUD_BASE * sun * Color(bright, bright, bright)
	var shade: Color = SHADE_BASE * Color(bright, bright, bright)
	var night_lift: Color = MOON_CLOUD * (moon * (1.0 - day) * 0.8)
	lit += night_lift
	shade += night_lift * 0.5
	var grey: Color = GREY_CLOUD * Color(bright, bright, bright)
	lit = lit.lerp(grey, overcast * 0.75) * Color(dim, dim, dim)
	shade = shade.lerp(grey * 0.8, overcast * 0.75) * Color(dim, dim, dim)
	var rim: Color = sun * (1.0 - overcast) * day
	# #87: the 3D clouds are not fogged (they float above the haze): Learn's thick fog
	# hides them as it closes in.
	var wx: Weather = Weather.main
	clouds.set_cover(cover * (1.0 - (wx.fog_overlay if wx != null else 0.0)))
	clouds.set_light(lit, shade, rim, sd)


## The keyframe colour (column 1 zenith, 2 horizon) at this sun elevation, linear between rows.
static func _key_color(elevation_deg: float, col: int) -> Color:
	if elevation_deg >= float(KEYS[0][0]):
		return KEYS[0][col]
	for i in range(1, KEYS.size()):
		var lo: float = KEYS[i][0]
		if elevation_deg >= lo:
			var hi: float = KEYS[i - 1][0]
			var f: float = (elevation_deg - lo) / (hi - lo)
			return (KEYS[i][col] as Color).lerp(KEYS[i - 1][col], f)
	return KEYS[KEYS.size() - 1][col]


func _wind_vec() -> Vector2:
	return Wind.main.velocity_at(Vector2.ZERO) if Wind.main != null else Vector2.ZERO
