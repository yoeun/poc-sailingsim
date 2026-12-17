extends GutTest
## The Settings > Controls lists build in well under a second. The clash check once rebuilt the
## whole input table thousands of times per row, so each list froze the game for about 25 s.
## Asserts on wall-clock time: in the solo shard.

const SCREEN_SCENE := preload("res://ui/menus/settings_screen.tscn")


func test_controls_lists_build_fast() -> void:
	Remap.rows_override = []
	var scr := SCREEN_SCENE.instantiate() as SettingsScreen
	scr.deck = false
	add_child_autofree(scr)
	var t0: int = Time.get_ticks_msec()
	scr.open_page(&"controls_pad")
	scr.open_page(&"controls_keys")
	assert_lt(Time.get_ticks_msec() - t0, 3000, "both lists in under 3 s")
	assert_true(is_same(Remap.table(), Remap.table()), "the input table is built once")
