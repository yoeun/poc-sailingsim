class_name FogOverlay
extends Node
## Thick fog for Learn (ticket 62, lesson C12): about 200 m of visibility. Child of every Learn
## World (never Cruise); on when the lesson starts with `fog`, or when a checker calls
## set_active(true) mid-lesson. It fades over FADE_S and hands its weight to Weather, which
## uses DENSITY instead of the kind's fog density (fog colour DAY_COLOR by day, NIGHT_COLOR at
## night, the sky fogged out, the sun dimmed, rain off). Navigation lights and lighthouses stay
## drawn inside LIGHT_NEAR_M and fade out by 1.5 x that, 600 m (the nav light shader's global
## `light_fog_fade_m`). Ticks its AiFogSignals (AI boats' Rule 35 signals and safe speed).
## Stepped by World.sim_step before the weather.

signal changed(active: bool)
signal full  # the fog reached full density (FogSignalChecker starts timing)

const DENSITY := 0.015  # exponential depth fog, about 200 m visibility
const FADE_S := 5.0
const DAY_COLOR := Color("#b9c2c6")
const NIGHT_COLOR := Color("#2a2f33")
const SUN_FACTOR: float = 0.4  # the sun's energy x this in full fog
const AMBIENT_FACTOR: float = 0.8  # ambient light x this in full fog
const LIGHT_NEAR_M: float = 400.0  # lights drawn as normal inside this, gone by 1.5 x (600 m)
const CONTRAST: float = 3.912  # -ln(0.02): visibility at 2% contrast
const LIGHT_FADE_PARAM: StringName = &"light_fog_fade_m"

static var main: FogOverlay

var active: bool = false
var weight: float = 0.0  # 0 clear .. 1 full fog (fades over FADE_S)
var weather: Weather
var signals: AiFogSignals


func _init() -> void:
	name = "FogOverlay"
	signals = AiFogSignals.new()
	signals.name = "AiFogSignals"
	add_child(signals)


func _enter_tree() -> void:
	main = self


func _exit_tree() -> void:
	if main == self:
		main = null
	_set_light_fade(0.0)
	if weather != null and is_instance_valid(weather):
		weather.fog_overlay = 0.0
	signals.set_cap(false)


## Fog on or off, fading over FADE_S (instant: at once, as at a lesson's start).
func set_active(on: bool, instant: bool = false) -> void:
	var was: bool = active
	active = on
	if instant:
		weight = 1.0 if on else 0.0
		_push()
		signals.set_cap(on)
		if on:
			full.emit()
	if was != on:
		changed.emit(on)


## Full density reached (and still on).
func is_full() -> bool:
	return active and weight >= 1.0


## The visibility now (m, 2% contrast): 3.912 / density; 261 m at full fog.
func visibility_m() -> float:
	var d: float = DENSITY
	if weather != null and weather.environment != null:
		d = weather.environment.fog_density
	elif weather != null:
		d = lerpf(weather.fog_density * weather.fog_scale, DENSITY, weight)
	return CONTRAST / maxf(d, 1e-6)


## One sim step: the fade, the weather's weight, the AI boats' signals.
func tick(dt: float) -> void:
	var target: float = 1.0 if active else 0.0
	if weight != target:
		var was_full: bool = weight >= 1.0
		weight = move_toward(weight, target, dt / FADE_S)
		if weight >= 1.0 and not was_full:
			full.emit()
	_push()
	signals.tick(dt, weight >= 0.5)


func _push() -> void:
	if weather != null:
		weather.fog_overlay = weight
	# Fading in, the lights' range closes in from far away to LIGHT_NEAR_M at full fog.
	_set_light_fade(LIGHT_NEAR_M / weight if weight > 0.0 else 0.0)


static func _set_light_fade(m: float) -> void:
	RenderingServer.global_shader_parameter_set(LIGHT_FADE_PARAM, m)


## The fog colour at this sun elevation (degrees): DAY_COLOR from 12 deg up, NIGHT_COLOR from
## -10 deg down, blended between (Weather's ambient stops).
static func color_at(sun_elev_deg: float) -> Color:
	var s: Array[float] = Weather.SKY_STOPS
	var f: float = clampf((sun_elev_deg - s[s.size() - 1]) / (s[0] - s[s.size() - 1]), 0.0, 1.0)
	return NIGHT_COLOR.lerp(DAY_COLOR, f)
