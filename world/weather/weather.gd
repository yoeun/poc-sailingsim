class_name Weather
extends Node
## The weather (#45): steps through the WeatherPlan every TimeConfig.weather_step_game_h
## game hours, ramps the wind to each kind (Wind.set_target, WindConfig.ramp_time_s) and blends
## the visual parameters toward it at visual_blend_per_s, never a jump. Owns the World's
## Environment: exponential depth fog, fog colour, ambient light and, until the sky (#47) takes it
## over, the background colour. The sun and moon are #46's Celestial: it reads sun_factor
## and hands back the time of day (day_ambient, sun_elev_deg, night_lift) that scales and tints
## the environment. Created by world.gd, stepped from World.sim_step; reachable
## as Weather.main.

signal kind_changed(kind: WeatherKind)
signal hurricane_warning(arrives_game_time: float)
signal hurricane_arrived
signal kind_forced  # #118: set_kind_now(), set_kind(): the long waves are there at once too

const KN: float = 0.514444
const CONFIG_PATH := "res://data/weather/weather_config.tres"  # tuning; regions set mix, wind
const KIND_DIR := "res://data/weather/"
const FOG_CLEAR := Color("#9fb7c6")  # until #47 gives the sky's horizon colour
const FOG_DARK := Color("#59656d")
const AMBIENT_DARKEN: float = 0.6  # ambient energy x (1 - this x darkness)
## The sun's energy factor (#46): x (1 - 0.7 darkness) x (1 - 0.5 overcast).
const SUN_DARKNESS_DIM: float = 0.7
const SUN_OVERCAST_DIM: float = 0.5
## Until #47: the background (and the fog's colour) greys with overcast and follows the
## sun's elevation: the day colour from SKY_STOPS[0] up, golden, rose at the horizon, twilight
## blue, night (lifted by moonlight). The warm tints fade with overcast.
const SKY_STOPS: Array[float] = [12.0, 5.0, 0.0, -4.0, -10.0]  # sun elevation, degrees
const GOLDEN_SKY := Color("#f2bf8c")
const DUSK_SKY := Color("#d98a78")
const TWILIGHT_SKY := Color("#34406e")
const NIGHT_SKY := Color("#0a1222")
const GOLDEN_MIX: float = 0.45
const DUSK_MIX: float = 0.75
const MOON_SKY := Color("#2a3a5c")  # the night colour under a full moon high up
## Ambient light colour: the day colour by day, a cool moonlit blue at night (the ambient energy
## carries the night floor).
const NIGHT_AMBIENT := Color("#6a80b8")
const SKY_OVERCAST_GREY: float = 0.9
const SKY_FOG_AFFECT: float = 0.5  # half-fogged background: no hard horizon, still blue
## Issue #12: share of the fog density that dims navigation lights (nav_light.gdshader). The
## weather's haze greys land at 2 km, but a lamp outshines it: a buoy 1.3 km off in Sunny keeps
## about half its brightness, while rain and storm still swallow distant lights.
const LIGHT_FOG_SHARE: float = 0.25
const STORMY_INDEX: int = 4
const HURRICANE: StringName = &"hurricane"
const START_KIND: StringName = &"sunny"
## The blended outputs, in the order of _from and values_of().
const VISUALS: Array[StringName] = [
	&"cloud_cover", &"overcast", &"darkness", &"rain", &"fog_density", &"lightning_per_min"
]

static var main: Weather

var config: WeatherConfig
var kinds: Dictionary = {}  # StringName -> WeatherKind
var current: WeatherKind
var target: WeatherKind
var blend: float = 1.0  # 0..1 visual blend from previous to target
var plan: WeatherPlan
var locked: bool = false  # Learn lessons and scenarios fix the weather
var warning_at: float = -1.0  # game time the announced hurricane arrives; -1 = none
## Issue #70: the wind direction (deg, from) of the plan step now in force (NAN = the plan's
## prevailing direction); the forecast board's current block shows it.
var step_wind_from_deg: float = NAN
## Issue #118: the game time of the plan step that brought the target kind (steps that keep the kind
## keep it); NAN = not from the plan (the start, set by hand).
var target_since: float = NAN
# blended outputs (read by sky 15, rain 16, squalls 17, environment)
var cloud_cover: float
var overcast: float
var darkness: float  # the kind's darkness + a squall's (Squalls.main), what the world shows
var rain: float  # the kind's rain, or a squall's if more (#49)
var fog_density: float
## Issue #74: the region's fog multiplier (RegionData.sky_palette "fog_scale"; 1 = the kinds'
## own density): a region with long sight lines across a sound keeps its far islands readable.
var fog_scale: float = 1.0
## Issue #87: Learn's thick fog (FogOverlay sets it, 0..1, faded over its FADE_S): the depth fog
## goes to FogOverlay.DENSITY in its own colour, the sky fogs out, the sun and ambient light dim
## and rain and lightning stop. Always 0 in Cruise (no overlay there).
var fog_overlay: float = 0.0
var lightning_per_min: float
var light_level: float = 1.0  # ambient factor 1 - 0.6 x darkness
var sun_factor: float = 1.0  # the sun's energy factor (Celestial multiplies it in)
# time of day factors, set by Celestial (#46) before each tick; 1 = full day
var day_ambient: float = 1.0  # ambient light x this (never under SunCalc.NIGHT_FLOOR)
var sun_elev_deg: float = 90.0  # the sun's elevation (background and fog colour)
var night_lift: float = 0.0  # 0..1: moonlight brightens the night colour toward MOON_SKY
var fog_color: Color = FOG_CLEAR
var sky_color: Color = Color.WHITE  # background colour until #47
var environment: Environment  # the World's (a copy, set by world.gd)
var sky: SkyController  # #47: owns the background; its horizon colour is the fog colour

var _from: PackedFloat32Array = PackedFloat32Array()  # visual values the blend starts from
var _kind_darkness: float = 0.0  # darkness and rain without the squall boost (what blends)
var _kind_rain: float = 0.0
var _base_sky: Color = Color("#8fb8d8")
var _base_ambient: float = 1.0


func _init() -> void:
	name = "Weather"
	config = load(CONFIG_PATH) as WeatherConfig
	if config == null:
		config = WeatherConfig.new()
	for id: StringName in WeatherPlan.ORDER:
		var k := load(KIND_DIR + String(id) + ".tres") as WeatherKind
		if k != null:
			kinds[id] = k
	current = kinds[START_KIND]
	target = current
	_from = values_of(current)
	_update_outputs()


func _enter_tree() -> void:
	main = self


func _exit_tree() -> void:
	if main == self:
		main = null


## Rolls the plan from the seed (the next 24 game hours) starting from sunny now. A region's
## weather mix and prevailing wind (#79) replace the config's.
func setup(seed_value: int, region: RegionData = null) -> void:
	plan = WeatherPlan.new(seed_value)
	if region != null:
		plan.configure(config, region.weather_mix, region.prevailing_from_deg)
		fog_scale = maxf(float(region.sky_palette.get("fog_scale", 1.0)), 0.0)
	else:
		plan.configure(config)
	plan.no_hurricanes = Game.mode == &"learn"
	var s: float = step_s()
	plan.fill(target.id, (floorf(Clock.game_time / s) + 1.0) * s, s)
	warning_at = -1.0
	_pattern_follow(target)  # #120: the pattern starts with the weather's kind
	for st: Dictionary in plan.steps:  # #70: a planned hurricane always has its warning
		if st["kind"] == HURRICANE:
			_announce(float(st["at_game_time"]))
			break


## Game seconds per plan step.
static func step_s() -> float:
	var h: float = Clock.config.weather_step_game_h if Clock.config != null else 3.0
	return h * 3600.0


## Wires the World's environment (its current values are the clear-weather base).
func attach(env: Environment) -> void:
	environment = env
	if env != null:
		_base_sky = env.background_color
		_base_ambient = env.ambient_light_energy
	_apply_environment()


func kind(id: StringName) -> WeatherKind:
	return kinds.get(id, null) as WeatherKind


## One simulation tick (real seconds): due plan steps, the visual blend, the environment.
func tick(dt: float) -> void:
	if not locked and plan != null:
		_advance_plan()
	if blend < 1.0:
		blend = minf(1.0, blend + config.visual_blend_per_s * dt)
		if blend >= 1.0:
			current = target
	_update_outputs()
	_apply_environment()


## Tests, scenarios, lessons: this kind at once, no blend; the wind is set at once too (from
## wind_from_deg, or the wind's direction now when NAN).
func set_kind_now(id: StringName, wind_from_deg: float = NAN) -> void:
	var k: WeatherKind = kind(id)
	if k == null:
		return
	var changed: bool = k != target
	target_since = NAN
	current = k
	target = k
	blend = 1.0
	if is_finite(wind_from_deg):
		step_wind_from_deg = wind_from_deg
	_from = values_of(k)
	if Wind.main != null:
		var from: float = (
			deg_to_rad(wind_from_deg) if is_finite(wind_from_deg) else Wind.main.base_from
		)
		Wind.main.set_now(from, k.wind_kn * KN, k.gustiness)
	_pattern_to(k, true)
	_update_outputs()
	_apply_environment()
	kind_forced.emit()
	if changed:
		kind_changed.emit(k)
		Events.weather_changed.emit(k.id)


## Blends to this kind (debug K, the debug page); the wind keeps its direction. The long waves do not
## wait for it (#118: they would take many minutes to build).
func set_kind(id: StringName) -> void:
	var from_deg: float = rad_to_deg(Wind.main.base_from) if Wind.main != null else NAN
	_change_to(id, from_deg)
	kind_forced.emit()


## Debug K: the next kind up the ladder (hurricane wraps to sunny).
func cycle_kind() -> void:
	var i: int = (target.index + 1) % WeatherPlan.ORDER.size()
	set_kind(WeatherPlan.ORDER[i])


## Debug: the next plan step happens now.
func next_step_now() -> void:
	if plan == null:
		return
	var s: Dictionary = _consume()
	_change_to(s["kind"], float(s["wind_from_deg"]), float(s["at_game_time"]))


## Debug: the last planned step (24 game hours ahead) becomes a hurricane, with its warning.
func force_hurricane_warning() -> void:
	if plan == null or plan.steps.is_empty() or plan.no_hurricanes:
		return
	var last: Dictionary = plan.steps[-1]
	last["kind"] = HURRICANE
	_announce(float(last["at_game_time"]))


## Stormy or worse (birds roost, #60).
func is_stormy() -> bool:
	return target != null and target.index >= STORMY_INDEX


## Issue #87: Learn's thick fog is (mostly) in (restricted visibility: lights on, Rule 20(c)).
func in_fog() -> bool:
	return fog_overlay >= 0.5


## A hurricane has been announced and has not arrived yet ("Seek shelter" banner).
func warning_active() -> bool:
	return warning_at >= 0.0 and Clock.game_time < warning_at


static func values_of(k: WeatherKind) -> PackedFloat32Array:
	return PackedFloat32Array(
		[k.cloud_cover, k.overcast, k.darkness, k.rain, k.fog_density, k.lightning_per_min]
	)


func to_dict() -> Dictionary:
	return {
		"current": String(current.id),
		"target": String(target.id),
		"blend": blend,
		"from": Array(_from),
		"plan": plan.to_dict() if plan != null else {},
		"locked": locked,
		"warning_at": warning_at,
		"step_wind_from_deg": step_wind_from_deg if is_finite(step_wind_from_deg) else -1.0,
		"target_since": target_since if is_finite(target_since) else -1.0,
	}


func from_dict(d: Dictionary) -> void:
	current = kinds.get(StringName(str(d.get("current", START_KIND))), current)
	target = kinds.get(StringName(str(d.get("target", target.id))), target)
	blend = float(d.get("blend", 1.0))
	var f: Array = d.get("from", [])
	_from = PackedFloat32Array(f) if f.size() == VISUALS.size() else values_of(current)
	locked = bool(d.get("locked", false))
	warning_at = float(d.get("warning_at", -1.0))
	var swd: float = float(d.get("step_wind_from_deg", -1.0))
	step_wind_from_deg = swd if swd >= 0.0 else NAN
	var since: float = float(d.get("target_since", -1.0))
	target_since = since if since >= 0.0 else NAN
	var p: Dictionary = d.get("plan", {})
	if not p.is_empty():
		if plan == null:
			plan = WeatherPlan.new(int(str(p.get("seed", 0))))
		plan.from_dict(p)
	_pattern_follow(target)  # an old save has no pattern: its weather's kind decides
	_update_outputs()
	_apply_environment()


# --- internals ---


## #120: the pattern takes the kind at once when it does not have it (setup; a load of an old or
## damaged save). One that has it, mid-fade too, is left alone: a loaded game keeps what it saved.
func _pattern_follow(k: WeatherKind) -> void:
	if Wind.main != null and Wind.main.pattern != null and Wind.main.pattern.kind() != k.id:
		_pattern_to(k, true)


## #120: the wind pattern follows the weather kind (WeatherKind's limits).
func _pattern_to(k: WeatherKind, at_once: bool) -> void:
	if Wind.main != null and Wind.main.pattern != null:
		Wind.main.pattern.change_kind(k.id, k.pattern_ranges(), at_once)


func _advance_plan() -> void:
	var due: Dictionary = {}
	while not plan.steps.is_empty() and Clock.game_time >= float(plan.steps[0]["at_game_time"]):
		due = _consume()
	if not due.is_empty():
		_change_to(due["kind"], float(due["wind_from_deg"]), float(due["at_game_time"]))


## Takes the first plan step and rolls one more at the end (a hurricane only ever enters
## there, 24 game hours ahead, so it always comes with its warning).
func _consume() -> Dictionary:
	var s: Dictionary = plan.steps.pop_front()
	var added: Dictionary = plan.append_next(
		step_s(), s["kind"], float(s["at_game_time"]) + step_s()
	)
	if added["kind"] == HURRICANE:
		_announce(float(added["at_game_time"]))
	return s


## since: the plan step's game time (NAN: not from the plan).
func _change_to(id: StringName, wind_from_deg: float, since: float = NAN) -> void:
	var k: WeatherKind = kind(id)
	if k == null:
		return
	if is_finite(wind_from_deg):
		step_wind_from_deg = wind_from_deg
	if Wind.main != null:
		var from: float = (
			deg_to_rad(wind_from_deg) if is_finite(wind_from_deg) else Wind.main.base_from
		)
		Wind.main.set_target(from, k.wind_kn * KN, k.gustiness)
	_pattern_to(k, false)
	if k == target:
		return
	_from = _values_now()
	current = target
	target = k
	target_since = since
	blend = 0.0
	kind_changed.emit(k)
	Events.weather_changed.emit(k.id)
	var level: StringName = &"info"
	if k.id == HURRICANE:
		level = &"alarm"
	elif k.index >= STORMY_INDEX:
		level = &"warning"
	Events.message.emit(tr("MSG_WX_CHANGE") % tr(k.label_key), level)
	if k.id == HURRICANE:
		warning_at = -1.0
		hurricane_arrived.emit()
		Events.message.emit(tr("MSG_HURRICANE"), &"alarm")


func _announce(at: float) -> void:
	warning_at = at
	hurricane_warning.emit(at)
	var tod: float = fposmod(at, WeatherPlan.DAY_S) / 3600.0
	var hhmm: String = "%02d:%02d" % [int(tod), int(roundf((tod - floorf(tod)) * 60.0)) % 60]
	Events.message.emit(tr("MSG_HURRICANE_WARNING") % [WeatherPlan.day_of(at), hhmm], &"alarm")


func _values_now() -> PackedFloat32Array:
	return PackedFloat32Array(
		[cloud_cover, overcast, _kind_darkness, _kind_rain, fog_density, lightning_per_min]
	)


func _update_outputs() -> void:
	var to: PackedFloat32Array = values_of(target)
	var v := PackedFloat32Array()
	v.resize(VISUALS.size())
	for i in VISUALS.size():
		v[i] = lerpf(_from[i], to[i], blend)
	cloud_cover = v[0]
	overcast = v[1]
	_kind_darkness = v[2]
	_kind_rain = v[3]
	darkness = _kind_darkness
	rain = _kind_rain
	var sq: Squalls = Squalls.main
	if sq != null:  # inside a squall cell: heavy rain and a darker sky (#49)
		rain = maxf(rain, sq.rain_boost_at(sq.boat_pos))
		darkness = minf(darkness + sq.darkness_boost_at(sq.boat_pos), 1.0)
	fog_density = v[4]
	lightning_per_min = v[5]
	light_level = 1.0 - AMBIENT_DARKEN * darkness
	sun_factor = (1.0 - SUN_DARKNESS_DIM * darkness) * (1.0 - SUN_OVERCAST_DIM * overcast)
	if fog_overlay > 0.0:  # #87: no rain or lightning in the fog, the sun dimmed
		rain *= 1.0 - fog_overlay
		lightning_per_min *= 1.0 - fog_overlay
		sun_factor *= lerpf(1.0, FogOverlay.SUN_FACTOR, fog_overlay)
	fog_color = FOG_CLEAR.lerp(FOG_DARK, darkness)
	sky_color = _base_sky.lerp(fog_color, overcast * SKY_OVERCAST_GREY)


func _apply_environment() -> void:
	if environment != null:
		environment.fog_enabled = true
		environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		environment.fog_density = fog_density * fog_scale
		environment.fog_light_color = by_day(fog_color)
		environment.fog_sky_affect = SKY_FOG_AFFECT
		environment.volumetric_fog_enabled = false
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.ambient_light_color = NIGHT_AMBIENT.lerp(
			sky_color,
			clampf((sun_elev_deg - SKY_STOPS[4]) / (SKY_STOPS[0] - SKY_STOPS[4]), 0.0, 1.0)
		)
		environment.ambient_light_energy = (
			_base_ambient * maxf(light_level * day_ambient, SunCalc.NIGHT_FLOOR)
		)
		environment.background_color = by_day(sky_color)
		if sky != null:
			# the sky draws the background; its horizon colour is the fog (and what the sea
			# reflects), and the sky itself is not fogged
			var h: Color = sky.fog_color_for(sun_elev_deg, darkness, overcast, night_lift)
			environment.fog_light_color = h
			environment.background_color = h
			environment.fog_sky_affect = 0.0
		if fog_overlay > 0.0:
			_apply_fog_overlay()
		RenderingServer.global_shader_parameter_set(
			&"light_fog_density", environment.fog_density * LIGHT_FOG_SHARE
		)


## Issue #87: Learn's thick fog over what the weather shows (fog_overlay 0..1): exponential
## density FogOverlay.DENSITY in its day or night colour, the sky fogged out (fog_sky_affect 1),
## the ambient light x FogOverlay.AMBIENT_FACTOR.
func _apply_fog_overlay() -> void:
	var w: float = clampf(fog_overlay, 0.0, 1.0)
	var c: Color = FogOverlay.color_at(sun_elev_deg)
	environment.fog_density = lerpf(environment.fog_density, FogOverlay.DENSITY, w)
	environment.fog_light_color = environment.fog_light_color.lerp(c, w)
	environment.background_color = environment.background_color.lerp(c, w)
	environment.fog_sky_affect = lerpf(environment.fog_sky_affect, 1.0, w)
	environment.ambient_light_energy *= lerpf(1.0, FogOverlay.AMBIENT_FACTOR, w)


## A day colour c at the sun's elevation now: golden, then rose near the horizon (less under
## overcast), twilight blue, then the night colour (lifted by moonlight).
func by_day(c: Color) -> Color:
	var warm: float = 1.0 - overcast
	var night: Color = NIGHT_SKY.lerp(MOON_SKY, clampf(night_lift, 0.0, 1.0))
	var cols: Array[Color] = [
		c,
		c.lerp(GOLDEN_SKY, GOLDEN_MIX * warm),
		c.lerp(DUSK_SKY, DUSK_MIX * warm) * Color(0.85, 0.85, 0.85),
		TWILIGHT_SKY.lerp(c * Color(0.3, 0.3, 0.3), overcast),
		night,
	]
	var e: float = sun_elev_deg
	if e >= SKY_STOPS[0]:
		return cols[0]
	for i in range(1, SKY_STOPS.size()):
		if e >= SKY_STOPS[i]:
			var f: float = (e - SKY_STOPS[i]) / (SKY_STOPS[i - 1] - SKY_STOPS[i])
			return cols[i].lerp(cols[i - 1], f)
	return night
