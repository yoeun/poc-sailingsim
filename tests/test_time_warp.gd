extends GutTest
## Issue #16: time warp. ×4 ends bit-identical to ×1, warp drops to ×1 before a shoal ahead, and
## saves hold no warp while old saves' time windows rescale to the one-hour day.

const WORLD_SCENE: String = "res://world/world.tscn"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const OPEN_DEPTH_M: float = 50.0

var _worlds: Array[Node] = []
var _mode: StringName
var _seed: String
var _clock: Dictionary
var _rate: float
var _drops: Array[StringName] = []


func before_each() -> void:
	_mode = Game.mode
	_seed = Game.seed_text
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	_drops.clear()
	Game.pending_load = {}


func after_each() -> void:
	for w: Node in _worlds:
		if is_instance_valid(w):
			w.free()
	_worlds.clear()
	Seabed.depth_override = Callable()
	InputRouter.reset()
	Game.mode = _mode
	Game.set_seed(_seed)
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.warp_factor = 1
	get_viewport().disable_3d = false


## A World with seed "1234" at 10:00, Sunny and locked: the default region, or open water.
func _world(region: bool) -> Node:
	Game.set_seed("1234")
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.warp_factor = 1
	Clock.set_start(1, 10.0)
	if not region:
		Seabed.depth_override = func(_p: Vector2) -> float: return OPEN_DEPTH_M
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", RegionIndex.default_path() if region else "")
	add_child(w)
	w.set_physics_process(false)
	_worlds.append(w)
	TriangleRun.lock_weather(w, &"sunny")
	_warp(w).dropped.connect(func(r: StringName, _t: String) -> void: _drops.append(r))
	return w


func _drop_world(w: Node) -> void:
	_worlds.erase(w)
	w.free()


func _boat(w: Node) -> PlayerBoat:
	return w.call("boat")


func _warp(w: Node) -> TimeWarp:
	return w.get("time_warp")


func _wind(w: Node, from_deg: float, kn: float) -> void:
	var from: float = deg_to_rad(from_deg)
	Wind.main.set_now(from, kn * KN, 0.0)
	var wc: WaterConfig = Waves.cfg()
	Waves.sea_scale = clampf(
		pow(kn * KN / wc.ref_wind_mps, wc.wind_exponent), wc.sea_scale_min, wc.sea_scale_max
	)
	Waves.sea_dir = Vector2(sin(from + PI), -cos(from + PI))
	Waves.phase_anchor = _boat(w).physics.pos


## Open water, wind from the east, the boat at the origin heading north at 3 m/s; auto-sail on
## (no destination: it holds the heading) unless `auto` is false.
func _reach_north(auto: bool = true) -> Node:
	var w: Node = _world(false)
	_wind(w, 90.0, 12.0)
	var b: PlayerBoat = _boat(w)
	b.physics.pos = Vector2.ZERO
	b.physics.heading = 0.0
	b.physics.u = 3.0
	b.snap_visual()
	if auto and not b.autopilot.enabled:
		b.autopilot.toggle()
	if auto:
		b.autopilot.clear_destination()
	return w


func _steps(w: Node, frames: int) -> void:
	for i: int in frames:
		w.call("sim_step", DT)


## A leg on auto-sail toward a point 6 km north in open water (deep everywhere, so nothing
## drops warp), wind 12 kn from 075°, at `warp` for `frames`; returns the end state.
func _leg(warp: int, frames: int) -> Array:
	var w: Node = _world(false)
	var b: PlayerBoat = _boat(w)
	b.physics.pos = Vector2.ZERO
	b.physics.heading = deg_to_rad(10.0)
	b.physics.u = 2.5
	b.snap_visual()
	_wind(w, 75.0, 12.0)
	if not b.autopilot.enabled:
		b.autopilot.toggle()
	b.autopilot.set_destination(Vector2(0.0, -6000.0), &"point")
	var tw: TimeWarp = _warp(w)
	for i: int in 8:
		if tw.factor() < warp:
			tw.step(1)
	assert_eq(tw.factor(), warp, "warp ×%d (%s)" % [warp, tw.last_message])
	_steps(w, frames)
	var out: Array = [
		b.physics.pos, b.physics.heading, b.physics.u, b.physics.v, Clock.sim_time, Clock.game_time
	]
	tw.reset()
	_drop_world(w)
	return out


func _assert_same(a: Array, c: Array) -> void:
	assert_almost_eq((a[0] as Vector2).distance_to(c[0]), 0.0, 1e-6, "position")
	for i: int in range(1, a.size()):
		assert_almost_eq(float(a[i]), float(c[i]), 1e-6, "field %d" % i)


# --- the loop ---


func test_x4_auto_sail_is_bit_identical_to_x1() -> void:
	var a: Array = _leg(4, 600)
	var c: Array = _leg(1, 2400)
	assert_almost_eq(float(a[4]), 40.0, 1e-6, "40 sim s at ×4")
	_assert_same(a, c)


# --- speeds and inputs ---

# --- automatic drops ---


## Raises warp to ×4 and runs frames until it drops (true) or max_frames ran out.
func _run_until_drop(w: Node, max_frames: int) -> bool:
	for i: int in max_frames:
		w.call("sim_step", DT)
		if Clock.warp_factor == 1:
			return true
	return false


func _at_x4(w: Node) -> TimeWarp:
	var tw: TimeWarp = _warp(w)
	tw.set_factor(4)
	assert_eq(tw.factor(), 4, "raised (%s)" % tw.last_message)
	return tw


func test_shoal_ahead_hand_steering_drops_and_beside_keeps() -> void:
	var w: Node = _reach_north(false)
	var tw: TimeWarp = _at_x4(w)
	var beside := Vector2(200.0, -250.0)
	Seabed.depth_override = func(q: Vector2) -> float:
		return 1.0 if q.distance_to(beside) < 20.0 else OPEN_DEPTH_M
	_steps(w, 5)
	assert_eq(tw.factor(), 4, "a shoal 200 m to the side keeps ×4")
	var ahead := Vector2(_boat(w).physics.pos.x, -250.0)
	Seabed.depth_override = func(q: Vector2) -> float:
		return 1.0 if q.distance_to(ahead) < 20.0 else OPEN_DEPTH_M
	_boat(w).physics.pos.y += 0.0  # same place: the cache is per metre, the depth map changed
	tw.reasons.reset_cache()
	assert_true(_run_until_drop(w, 5))
	assert_eq(_drops, [&"shoal"] as Array[StringName])
	assert_eq(tw.last_message, tr("WARP_DROPPED") % tr("PASSAGE_SHOAL"))
	assert_eq(tw.can_raise(), tr("PASSAGE_SHOAL"), "refused while it holds")


# --- pause, save, autosave ---


func test_save_has_no_warp_and_old_saves_rescale() -> void:
	var w: Node = _reach_north()
	_at_x4(w)
	var d: Dictionary = SaveGame.capture(w)
	assert_false(JSON.stringify(d).contains("warp_factor"), "warp is never saved")
	assert_false((d.get("systems", {}) as Dictionary).get("clock", {}).has("warp_factor"))
	var econ: Economy = w.get("economy")
	Clock.day_rate = 24.0
	var c := Contract.new()
	c.deadline = Clock.game_time + 3600.0
	econ.active.append(c)
	var offer := Contract.new()
	offer.allowed_game_s = 1000.0
	econ.offered[&"x"] = [offer] as Array[Contract]
	econ.cargo.append(
		{
			"good": &"fish",
			"qty": 1,
			"bought_game_time": 0.0,
			"fresh_h_left": 10.0,
			"contract_id": &""
		}
	)
	Clock.saved_day_rate = 12.0  # a save made before #16 (no day_rate key)
	econ.rescale_windows(Clock.day_rate / Clock.saved_day_rate)
	assert_almost_eq(c.deadline - Clock.game_time, 7200.0, 1e-6)
	assert_almost_eq(offer.allowed_game_s, 2000.0, 1e-6)
	assert_almost_eq(float(econ.cargo[-1]["fresh_h_left"]), 20.0, 1e-6)


## Issue #135: the warp chip is on the HUD in Cruise even at ×1, with the warp_down and warp_up
## button chips beside the factor; when warp cannot go up it says why; never in Learn.
func test_warp_chip_always_on_with_keys_and_reason() -> void:
	Game.mode = &"cruise"
	var device: StringName = InputRouter.last_device()
	InputRouter.set(&"_last_device", Glyphs.DEVICE_KEYBOARD)
	var w := TimeWarp.new()
	var chip := WarpChip.new()
	add_child_autofree(chip)
	chip.warp = w
	chip.refresh()
	assert_true(chip.wanted(), "shown at ×1 in Cruise")
	assert_eq(chip.factor_text, tr("WARP_FACTOR") % 1)
	for a: StringName in [&"warp_down", &"warp_up"]:
		assert_ne(HudStyle.chip_text(a, InputRouter.last_device()), "", "%s has a glyph" % a)
	var text_only: float = chip.text_w(chip.factor_text, &"bold", WarpChip.FONT_PX)
	var chips: float = chip.chip_size(&"warp_down").x + chip.chip_size(&"warp_up").x
	assert_gt(chip.size.x, text_only + chips, "both button chips fit beside the factor")
	InputRouter.set(&"_last_device", Glyphs.DEVICE_XBOX)
	assert_eq(chip.keys()[0], &"cam_reset", "a pad: hold R3 to cycle the warp")
	assert_ne(HudStyle.chip_text(&"cam_reset", Glyphs.DEVICE_XBOX), "", "R3 has a glyph")
	InputRouter.set(&"_last_device", device)
	w._on_overpowered(true)
	chip._reason_in = 0
	chip.refresh()
	assert_eq(chip.reason, tr("WARP_REASON_OVERPOWERED"))
	assert_string_contains(chip.factor_text, tr("WARP_REASON_OVERPOWERED"), "says why")
	Game.mode = &"learn"
	assert_false(chip.wanted(), "never in Learn")
	w.free()
