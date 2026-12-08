extends GutTest
## Glyph SVGs must draw their labels as paths: Godot's SVG importer has no fonts and drops <text>.

const MENU_SCENE := preload("res://ui/menus/pause_menu.tscn")
const LABELLED: Array[StringName] = [&"key_a", &"key_escape", &"xbox_a", &"deck_lb", &"ps_cross"]
const CENTRE_FRACTION: float = 0.4
const MIN_LABEL_SHARE: float = 0.03
const COLOUR_DIFF: float = 0.3


func test_no_glyph_svg_has_text_elements() -> void:
	var dir := DirAccess.open(Glyphs.DIR)
	assert_not_null(dir)
	var checked: int = 0
	for f: String in dir.get_files():
		if not f.ends_with(".svg"):
			continue
		var src: String = FileAccess.get_file_as_string(Glyphs.DIR + f)
		assert_false(src.contains("<text"), "%s contains a <text> element" % f)
		checked += 1
	assert_gt(checked, 50, "glyph SVGs found")


func test_labelled_glyphs_draw_their_label() -> void:
	for g: StringName in LABELLED:
		var tex: Texture2D = Glyphs.texture(g)
		assert_not_null(tex, "texture %s" % g)
		if tex == null:
			continue
		var img: Image = tex.get_image()
		assert_not_null(img, "image %s" % g)
		if img == null:
			continue
		if img.is_compressed():
			img.decompress()
		var share: float = _label_share(img)
		assert_gt(share, MIN_LABEL_SHARE, "%s label pixels in the centre: %.3f" % [g, share])


## Share of the central 40% of the image whose colour differs from the cap colour by more than
## COLOUR_DIFF. The cap colour is sampled inside the cap, left of the centre, clear of the label.
static func _label_share(img: Image) -> float:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var cap: Color = img.get_pixel(int(w * 0.16), int(h * 0.5))
	var x0: int = int(w * (0.5 - CENTRE_FRACTION / 2.0))
	var x1: int = int(w * (0.5 + CENTRE_FRACTION / 2.0))
	var y0: int = int(h * (0.5 - CENTRE_FRACTION / 2.0))
	var y1: int = int(h * (0.5 + CENTRE_FRACTION / 2.0))
	var total: int = 0
	var diff: int = 0
	for y: int in range(y0, y1):
		for x: int in range(x0, x1):
			var c: Color = img.get_pixel(x, y)
			var d: float = maxf(absf(c.r - cap.r), maxf(absf(c.g - cap.g), absf(c.b - cap.b)))
			total += 1
			if d > COLOUR_DIFF:
				diff += 1
	return float(diff) / float(maxi(total, 1))


func test_help_from_pause_hides_the_panel_and_restores_focus() -> void:
	InputSetup.apply_defaults()
	InputRouter.reset()
	Clock.paused = false
	Game.mode = &"cruise"
	var menu: PauseMenu = MENU_SCENE.instantiate() as PauseMenu
	add_child_autofree(menu)
	menu.open()
	var controls: Button = menu.current_page().item(&"controls") as Button
	controls.grab_focus()
	controls.pressed.emit()
	# Ticket 52: Controls opens Settings > Controls; its Button map key (X) shows the help.
	var scr: SettingsScreen = menu.settings_screen
	assert_not_null(scr)
	assert_false(menu.panel_visible(), "pause panel hidden under the settings screen")
	await wait_process_frames(2)
	var ev := InputEventJoypadButton.new()
	ev.button_index = JOY_BUTTON_X
	ev.pressed = true
	scr._input(ev)
	assert_true(InputRouter.help_open())
	await wait_process_frames(3)
	assert_false(scr.get_node("Panel").visible, "settings hidden while help is open")
	assert_false(menu.panel_visible(), "pause panel stays hidden while help is open")
	InputRouter.hide_help()
	await wait_process_frames(3)
	assert_true(scr.get_node("Panel").visible, "settings shown again")
	scr.back_requested.emit()
	await wait_process_frames(1)
	assert_true(menu.panel_visible(), "pause panel shown again")
	assert_eq(get_viewport().gui_get_focus_owner(), controls, "focus restored to Controls")
	menu.close()
	InputRouter.reset()
	Clock.paused = false
