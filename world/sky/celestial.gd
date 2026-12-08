class_name Celestial
extends Node3D
## The sun and the moon (ticket 14): two DirectionalLight3Ds, "Sun" and "Moon", placed from
## SunCalc at Clock.game_time. The sun's colour follows its elevation (noon, golden hour,
## sunset), its energy is 1.2 from 30 degrees up, falling to 0 at -6, times the weather's
## Weather.sun_factor; the moon's energy follows its phase. The World's ambient light, background
## and fog colour (owned by Weather until the sky, ticket 15) are scaled through
## Weather.day_ambient, sun_elev_deg and night_lift, so night is dark but never fully black.
## Created by world.gd and updated from World.sim_step (and on skip time); reachable as
## Celestial.main.

const NOON_COLOR := Color(1.0, 0.97, 0.92)  # 30 degrees and up
const GOLDEN_COLOR := Color(1.0, 0.62, 0.32)  # 10 degrees
const SUNSET_COLOR := Color(1.0, 0.35, 0.15)  # 0 degrees and below
const MOON_COLOR := Color(0.75, 0.82, 1.0)
const SHADOW_MIN_ENERGY: float = 0.05
## Sun shadows (ticket 72): a shorter range puts the shadow map's texels where the chase camera
## looks (the boat within ~40 m), and a little blur with the project's high soft-shadow filter
## (rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality) keeps the hull
## and sail shadow edges smooth instead of dithered or stair-stepped.
const SHADOW_MAX_DISTANCE_M: float = 80.0
const SHADOW_BLUR: float = 1.5

static var main: Celestial

var sun: DirectionalLight3D
var moon: DirectionalLight3D
var light_level: float = 1.0  # SunCalc.light_level now (telemetry)
var sun_elevation_deg: float = 0.0
## Ticket 52: false when the graphics setting turns shadows off (shadow size 0).
var shadows_allowed: bool = true


func _init() -> void:
	name = "Celestial"
	sun = _light("Sun", true)
	sun.directional_shadow_max_distance = SHADOW_MAX_DISTANCE_M
	sun.shadow_blur = SHADOW_BLUR
	moon = _light("Moon", false)  # no moon shadows: a hard mast shadow read as a line on the sea
	moon.light_color = MOON_COLOR


func _enter_tree() -> void:
	main = self


func _exit_tree() -> void:
	if main == self:
		main = null


func _light(n: String, shadows: bool) -> DirectionalLight3D:
	var l := DirectionalLight3D.new()
	l.name = n
	l.shadow_enabled = shadows
	add_child(l)
	return l


## Places and lights the sun and moon for this game time and hands the day factors to the
## weather's environment.
func update(game_time: float) -> void:
	var wx: Weather = Weather.main
	var overcast: float = wx.overcast if wx != null else 0.0
	var sun_f: float = wx.sun_factor if wx != null else 1.0
	var sd: Vector3 = SunCalc.sun_dir(game_time)
	sun_elevation_deg = rad_to_deg(asin(clampf(sd.y, -1.0, 1.0)))
	_aim(sun, sd)
	var se: float = SunCalc.sun_energy_clear(game_time) * sun_f
	sun.light_energy = se
	sun.light_color = sun_color(sun_elevation_deg)
	sun.shadow_enabled = shadows_allowed and se > SHADOW_MIN_ENERGY
	sun.visible = se > 0.0
	var md: Vector3 = SunCalc.moon_dir(game_time)
	_aim(moon, md)
	var me: float = SunCalc.moon_energy(game_time, overcast)
	moon.light_energy = me
	moon.visible = me > 0.0
	light_level = clampf(se / SunCalc.SUN_MAX_ENERGY + me + SunCalc.NIGHT_FLOOR, 0.0, 1.0)
	if wx != null:
		var day: float = clampf(
			SunCalc.sun_energy_clear(game_time) / SunCalc.SUN_MAX_ENERGY, 0.0, 1.0
		)
		wx.day_ambient = maxf(day + me, SunCalc.NIGHT_FLOOR)
		wx.sun_elev_deg = sun_elevation_deg
		wx.night_lift = me / SunCalc.MOON_MAX_ENERGY


## Sun colour by elevation: noon (30+), golden hour (10), sunset (0 and below), linear between.
static func sun_color(elev_deg: float) -> Color:
	if elev_deg >= 30.0:
		return NOON_COLOR
	if elev_deg >= 10.0:
		return GOLDEN_COLOR.lerp(NOON_COLOR, (elev_deg - 10.0) / 20.0)
	if elev_deg >= 0.0:
		return SUNSET_COLOR.lerp(GOLDEN_COLOR, elev_deg / 10.0)
	return SUNSET_COLOR


## Points a directional light along -dir (it shines from the body toward the scene).
static func _aim(l: DirectionalLight3D, dir: Vector3) -> void:
	var up: Vector3 = Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD
	l.basis = Basis.looking_at(-dir, up)
