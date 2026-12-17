class_name Squalls
extends Node
## Squalls (#49): in Rain, Stormy and Hurricane, dark cells form upwind of the boat and
## travel down on it with the wind. Each is a SquallCell; the wind field below (appended to
## Wind.extra_fields) gives the speed jump and the veer, Weather takes the rain and darkness
## boost from rain_boost_at / darkness_boost_at, SquallVisual draws the cloud base and the rain
## curtain, and the HUD, auto-sail and skip time ask for the cell ahead. Ticked from
## World.sim_step (real seconds); created by world.gd; reachable as Squalls.main.

signal warned(bearing_deg: int)  # the HUD warning for a cell was given (the bell, #58)

const CONFIG_PATH := "res://data/squall_config.tres"
const DARKNESS_BOOST: float = 0.25  # sky darkness + this x inside
const LIFE_MARGIN: float = 1.5  # a cell's life = travel time to its end x this + LIFE_PAD_S
const LIFE_PAD_S: float = 120.0
const MIN_DRIFT_MPS: float = 0.5  # life never assumes a slower drift than this
const KN: float = 0.514444
const MAX_CELLS: int = 12
const MAX_SKIP_DT_S: float = 3600.0  # game seconds one skip check may account for
const KINDS_RAIN: Array[StringName] = [&"rain"]
const KINDS_STORMY: Array[StringName] = [&"stormy", &"hurricane"]

static var main: Squalls

var config: SquallConfig
var cells: Array[SquallCell] = []
var wind: Wind  # the wind the field is appended to
var boat_pos: Vector2 = Vector2.ZERO  # set by world.gd each tick (and by tests)
var boat_heading: float = 0.0  # radians, compass
var spawned: int = 0  # cells formed so far (tests)
var visuals_on: bool = true

var _rng := RandomNumberGenerator.new()
var _next_in: float = -1.0  # game seconds to the next spawn; < 0 = not scheduled
var _roll_stormy: bool = false  # the interval that _next_in was rolled from
var _last_game_time: float = 0.0
var _visuals: Dictionary = {}  # SquallCell -> SquallVisual


func _init() -> void:
	name = "Squalls"
	config = load(CONFIG_PATH) as SquallConfig
	if config == null:
		config = SquallConfig.new()
	_rng.seed = Game.rng_seed(Game.RNG_SQUALLS)


func _enter_tree() -> void:
	main = self


func _exit_tree() -> void:
	if main == self:
		main = null
	if wind != null:
		wind.extra_fields.erase(_wind_field)


## Hooks the squall layer into this wind (after the layers already there).
func setup(w: Wind) -> void:
	if wind != null:
		wind.extra_fields.erase(_wind_field)
	wind = w
	wind.extra_fields.append(_wind_field)
	_last_game_time = Clock.game_time


# --- the wind layer ---


func _wind_field(p: Vector2, _t: float, v: Vector2) -> Vector2:
	for c in cells:
		var f: Vector2 = c.factor_at(p)
		if f.x != 1.0 or f.y != 0.0:
			v = v.rotated(f.y) * f.x  # Vector2.rotated is clockwise on the compass (x east, y south)
	return v


## 0..1 extra rain at p: 1 inside a cell (Weather: rain = max(weather rain, this)).
func rain_boost_at(p: Vector2) -> float:
	var m: float = 0.0
	for c in cells:
		m = maxf(m, c.inside_at(p))
	return m


## Extra sky darkness at p (Weather adds it to its own darkness).
func darkness_boost_at(p: Vector2) -> float:
	return DARKNESS_BOOST * rain_boost_at(p)


# --- time ---


func tick(dt: float) -> void:
	var drift: Vector2 = _drift()
	for c in cells:
		c.velocity = drift
		c.center += drift * dt
		c.age += dt
	_cull(drift)
	_schedule(dt * Clock.day_rate)
	_warn()
	_last_game_time = Clock.game_time


## The squalls' travel velocity: speed_factor x the base wind, the way the air goes.
func _drift() -> Vector2:
	if wind == null:
		return Vector2.ZERO
	var a: float = wind.base_from + PI
	return config.speed_factor * wind.base_speed * Vector2(sin(a), -cos(a))


func _cull(drift: Vector2) -> void:
	var dir: Vector2 = drift.normalized() if drift.length_squared() > 1e-9 else Vector2.ZERO
	var i: int = 0
	while i < cells.size():
		var c: SquallCell = cells[i]
		var gone: bool = c.age >= c.life
		if dir != Vector2.ZERO and (c.center - boat_pos).dot(dir) > config.despawn_downwind_m:
			gone = true
		if gone:
			cells.remove_at(i)
		else:
			i += 1


## Counts the spawn timer down by game seconds and forms a cell when it runs out. Only Rain,
## Stormy and Hurricane make squalls, and not while the weather is locked (scenarios and Learn
## lessons place them with spawn_now).
func _schedule(game_s: float) -> void:
	var wx: Weather = Weather.main
	var kind: StringName = wx.target.id if wx != null and wx.target != null else &""
	var stormy: bool = KINDS_STORMY.has(kind)
	if wx == null or wx.locked or not (stormy or KINDS_RAIN.has(kind)):
		_next_in = -1.0
		return
	if _next_in < 0.0 or (stormy != _roll_stormy and _next_in > _interval_hi_s(stormy)):
		_roll_stormy = stormy
		_next_in = _roll_interval_s(stormy)
	_next_in -= game_s
	if _next_in <= 0.0:
		_form()
		_roll_stormy = stormy
		_next_in = _roll_interval_s(stormy)


func _interval(stormy: bool) -> Vector2:
	return config.stormy_interval_game_min if stormy else config.rain_interval_game_min


func _interval_hi_s(stormy: bool) -> float:
	return _interval(stormy).y * 60.0


func _roll_interval_s(stormy: bool) -> float:
	var iv: Vector2 = _interval(stormy)
	return _rng.randf_range(iv.x, iv.y) * 60.0


## A cell forms 2.5-4 km upwind of the boat, up to 1 km off to either side.
func _form() -> SquallCell:
	var dist: float = _rng.randf_range(config.spawn_distance_m.x, config.spawn_distance_m.y)
	var across: float = _rng.randf_range(-config.spawn_across_m, config.spawn_across_m)
	return spawn_now(dist, across)


## Tests, scenarios, debug: a cell this far upwind of the boat (and `across_m` to its right).
func spawn_now(upwind_distance: float = 2000.0, across_m: float = 0.0) -> SquallCell:
	var from: float = wind.base_from if wind != null else 0.0
	var up := Vector2(sin(from), -cos(from))  # toward where the wind comes from
	var c := SquallCell.new()
	c.radius = _rng.randf_range(config.diameter_m.x, config.diameter_m.y) * 0.5
	c.boost = _rng.randf_range(config.wind_boost.x, config.wind_boost.y)
	c.veer = deg_to_rad(_rng.randf_range(config.veer_deg.x, config.veer_deg.y))
	c.front_m = config.front_width_m
	c.center = boat_pos + up * upwind_distance + up.rotated(PI * 0.5) * across_m
	c.velocity = _drift()
	var speed: float = maxf(c.velocity.length(), MIN_DRIFT_MPS)
	c.life = (upwind_distance + config.despawn_downwind_m + c.radius) / speed * LIFE_MARGIN
	c.life += LIFE_PAD_S
	cells.append(c)
	if cells.size() > MAX_CELLS:
		cells.pop_front()
	spawned += 1
	return c


# --- questions about the cells ---


## Compass bearing (radians 0..TAU) from p to the cell's centre.
static func bearing_to(p: Vector2, c: SquallCell) -> float:
	var d: Vector2 = c.center - p
	return wrapf(atan2(d.x, -d.y), 0.0, TAU)


## Distance from p to the cell's edge (0 inside).
static func edge_distance(p: Vector2, c: SquallCell) -> float:
	return maxf(p.distance_to(c.center) - c.radius, 0.0)


## The nearest cell within the warn distance and +-45 degrees of the heading that the boat is not
## inside yet, else null. `scale` stretches the warn distance (#135: the ground boost).
func nearest_ahead(pos: Vector2, heading: float, scale: float = 1.0) -> SquallCell:
	return _nearest(pos, heading, config.warn_distance_m * scale)


func _nearest(pos: Vector2, heading: float, within_m: float) -> SquallCell:
	var best: SquallCell = null
	var best_d: float = INF
	var half: float = deg_to_rad(config.warn_half_angle_deg)
	for c in cells:
		if pos.distance_to(c.center) <= c.radius:
			continue
		var d: float = edge_distance(pos, c)
		if d > within_m or d >= best_d:
			continue
		if absf(angle_difference(heading, bearing_to(pos, c))) <= half:
			best = c
			best_d = d
	return best


## The strongest wind boost of the cells that are about to reach pos: within `within_m` and
## ahead of the heading, or upwind of the boat (+-45 degrees of where the wind comes from), since
## a boat running downwind is overtaken from astern; and the cells the boat is inside, so a reef
## stays in while the squall is on it. 0 with none. (Auto-sail's reef rule.)
func incoming_boost(pos: Vector2, heading: float, within_m: float) -> float:
	var half: float = deg_to_rad(config.warn_half_angle_deg)
	var from: float = wind.base_from if wind != null else heading
	var m: float = 0.0
	for c in cells:
		if pos.distance_to(c.center) <= c.radius:
			m = maxf(m, c.boost)
			continue
		if edge_distance(pos, c) > within_m:
			continue
		var b: float = bearing_to(pos, c)
		if absf(angle_difference(heading, b)) <= half or absf(angle_difference(from, b)) <= half:
			m = maxf(m, c.boost)
	return m


## The HUD warning, once per cell: "Squall approaching from 080 degrees".
func _warn() -> void:
	for c in cells:
		if c.warned:
			continue
		if _nearest(boat_pos, boat_heading, config.warn_distance_m) == c:
			c.warned = true
			var deg: int = roundi(rad_to_deg(bearing_to(boat_pos, c))) % 360
			Events.message.emit(tr("MSG_SQUALL") % deg, &"warning")
			warned.emit(deg)


## Skip time (#46): the squalls live on through the skipped game time, and a squall within
## skip_stop_m of the boat stops the skip. Appended to World.skip_checks.
func skip_check() -> String:
	var game_s: float = clampf(Clock.game_time - _last_game_time, 0.0, MAX_SKIP_DT_S)
	if game_s > 0.0:
		tick(game_s / Clock.day_rate)
	for c in cells:
		if edge_distance(boat_pos, c) <= config.skip_stop_m:
			return tr("SKIP_STOP_SQUALL")
	return ""


# --- save ---


func to_dict() -> Dictionary:
	return {
		"cells": cells.map(func(c: SquallCell) -> Dictionary: return c.to_dict()),
		"next_in": _next_in,
		"roll_stormy": _roll_stormy,
		"spawned": spawned,
		"rng_seed": str(_rng.seed),  # 64-bit values as text (JSON numbers lose them)
		"rng_state": str(_rng.state),
	}


func from_dict(d: Dictionary) -> void:
	cells.clear()
	for e: Dictionary in d.get("cells", []):
		cells.append(SquallCell.from_dict(e))
	_next_in = float(d.get("next_in", -1.0))
	_roll_stormy = bool(d.get("roll_stormy", false))
	spawned = int(d.get("spawned", cells.size()))
	_rng.seed = int(str(d.get("rng_seed", str(_rng.seed))))
	_rng.state = int(str(d.get("rng_state", str(_rng.state))))
	_last_game_time = Clock.game_time


# --- visuals ---


func _process(_delta: float) -> void:
	if not visuals_on:
		return
	for c: SquallCell in _visuals.keys():
		if not cells.has(c):
			(_visuals[c] as SquallVisual).queue_free()
			_visuals.erase(c)
	for c in cells:
		var v: SquallVisual = _visuals.get(c, null) as SquallVisual
		if v == null:
			v = SquallVisual.new()
			v.build(c.radius)
			add_child(v)
			_visuals[c] = v
		v.position = Vector3(c.center.x, 0.0, c.center.y)
