class_name MarksLayer
extends Node3D
## Every navigation mark of the loaded region (#91): one Mark per RegionData.marks entry,
## made at region load. Each frame it decides whether lamps are lit (the sun below
## MarksConfig.lit_below_sun_deg, or Stormy or worse by day) and ticks every mark: buoys bob,
## lamps flash with their characteristics on Clock.sim_time.

const CONFIG_PATH: String = "res://data/marks_config.tres"

var cfg: MarksConfig
var marks: Array[Mark] = []
## Overrides the lit decision (tests, preview): -1 = automatic, 0 = off, 1 = on.
var force_lit: int = -1
var _colour_blind: bool = false  # #77: letters on the lateral marks


## One Mark per mark of region r. height_fn(p: Vector2) -> float gives the ground height under a
## fixed mark (lighthouse on its motu, breakwater light on the rubble); null = 0.
func setup(r: RegionData, height_fn: Callable = Callable()) -> void:
	if cfg == null:
		cfg = load(CONFIG_PATH) as MarksConfig
	for m: Mark in marks:
		m.queue_free()
	marks.clear()
	if r == null:
		return
	for d: MarkData in r.marks:
		var base: float = 0.0
		if height_fn.is_valid() and not Mark.is_floating(d.kind):
			base = maxf(float(height_fn.call(d.position)), 0.0)
		var m: Mark = Mark.new().setup(d, cfg, base)
		add_child(m)
		m.turn = marks.size()
		marks.append(m)
		m.set_colour_blind(_colour_blind)
	update(0.0)


func _process(delta: float) -> void:
	update(delta)


## Bobs the buoys and sets every lamp for now.
func update(dt: float) -> void:
	var lit: bool = lamps_lit()
	var cam := Vector3(INF, 0.0, INF)
	var vp: Viewport = get_viewport() if is_inside_tree() else null
	if vp != null and vp.get_camera_3d() != null:
		cam = vp.get_camera_3d().global_position
	var reduced: bool = bool(Settings.get_value("accessibility", "reduced_flashes", false))
	var cb: bool = bool(Settings.get_value("accessibility", "colour_blind_marks", false))
	if cb != _colour_blind:
		_colour_blind = cb
		for m: Mark in marks:
			m.set_colour_blind(cb)
	var t: float = Clock.sim_time
	for m: Mark in marks:
		m.tick(dt, t, lit, cam, reduced)


## Lamps burn at night, and by day in Stormy or Hurricane weather.
func lamps_lit() -> bool:
	if force_lit >= 0:
		return force_lit == 1
	if cfg != null and SunCalc.elevation_deg(Clock.game_time) < cfg.lit_below_sun_deg:
		return true
	return Weather.main != null and Weather.main.is_stormy()


func mark(id: StringName) -> Mark:
	for m: Mark in marks:
		if m.data.id == id:
			return m
	return null
