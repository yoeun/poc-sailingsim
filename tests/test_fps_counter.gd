extends GutTest
## Issue #101: always-on FPS counter.

const WORLD_SCENE := preload("res://world/world.tscn")

var _saved_show: Variant = null
var _had_show: bool = false
var _saved_max_fps: int = 0


func before_each() -> void:
	_had_show = Settings.cfg.has_section_key("hud", "show_fps")
	_saved_show = Settings.cfg.get_value("hud", "show_fps", true)
	_saved_max_fps = Engine.max_fps


func after_each() -> void:
	if _had_show:
		Settings.cfg.set_value("hud", "show_fps", _saved_show)
	elif Settings.cfg.has_section_key("hud", "show_fps"):
		Settings.cfg.erase_section_key("hud", "show_fps")
	Engine.max_fps = _saved_max_fps
	FpsCounter.clean_render = false


func test_format() -> void:
	assert_eq(FpsCounter.format(58.0, 17.0, 20.0), "58 fps · 17 ms")
	assert_eq(FpsCounter.format(58.0, 17.0, 45.0), "58 fps · 17 ms (worst 45)")
	assert_eq(FpsCounter.format(58.0, 17.0, 34.0), "58 fps · 17 ms", "exactly 2x is not over")


func test_colours_uncapped() -> void:
	assert_eq(FpsCounter.color_for(60.0, 0), HudStyle.TEXT)
	assert_eq(FpsCounter.color_for(50.0, 0), HudStyle.TEXT)
	assert_eq(FpsCounter.color_for(40.0, 0), HudStyle.AMBER)
	assert_eq(FpsCounter.color_for(30.0, 0), HudStyle.AMBER)
	assert_eq(FpsCounter.color_for(20.0, 0), HudStyle.RED)


func test_colours_with_a_frame_cap() -> void:
	assert_eq(FpsCounter.color_for(38.0, 40), HudStyle.TEXT)
	assert_eq(FpsCounter.color_for(30.0, 40), HudStyle.AMBER)
	assert_eq(FpsCounter.color_for(20.0, 40), HudStyle.RED)
	Engine.max_fps = 40
	var c := FpsCounter.new()
	add_child_autofree(c)
	c.refresh()
	assert_eq(c.color, FpsCounter.color_for(Engine.get_frames_per_second(), 40))


func test_show_fps_setting_hides_it() -> void:
	var c := FpsCounter.new()
	add_child_autofree(c)
	assert_true(c.visible, "on by default")
	Settings.cfg.set_value("hud", "show_fps", false)  # not set_value(): no write to user://
	c.refresh()
	assert_false(c.visible)
	Settings.cfg.set_value("hud", "show_fps", true)
	c.refresh()
	assert_true(c.visible)


func test_world_has_counter_unless_clean_render() -> void:
	var w := WORLD_SCENE.instantiate()
	add_child_autofree(w)
	assert_not_null(w.get("fps_counter"), "built in play")
	assert_true((w.get("fps_counter") as Node).is_inside_tree())
	FpsCounter.clean_render = true
	var w2 := WORLD_SCENE.instantiate()
	add_child_autofree(w2)
	assert_null(w2.get("fps_counter"), "absent in clean renders")
	assert_null(w2.find_child("FpsCounter", true, false))


func test_perf_panel_shares_the_window_maths() -> void:
	var frames: Array[Vector2] = []
	PerfPanel.push_frame(frames, 0.1, 0.010)
	PerfPanel.push_frame(frames, 0.2, 0.030)
	var fm: Vector2 = PerfPanel.frame_avg_max(frames)
	assert_almost_eq(fm.x, 20.0, 0.001)
	assert_almost_eq(fm.y, 30.0, 0.001)
	PerfPanel.push_frame(frames, 1.5, 0.010)
	assert_eq(frames.size(), 1, "older than the 1 s window dropped")
