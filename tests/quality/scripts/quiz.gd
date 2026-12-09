extends QualityScript
## quiz (ticket 63): the quiz card in its states. 2 s: K1's card over the menu stage (the
## display boat on its cradle in the studio, filling the screen behind the card), "What is this
## part called?" with the boom vang glowing; 14 s: a night-lights question over the sea, answered
## wrong (the chosen option red, the right one green, the explanation shown); 26 s: the bowline
## picture on a knots card; 38 s: a sheet of all 8 knot drawings numbered 1-8 (1 = bowline).
## Markers: boat_part, lights, knot, sheet.

const STAGE_SCENE: String = "res://learn/lesson_menu_stage.tscn"
const SHEET_LAYER: int = 46
const STAGE_LAYER: int = 29
const CELL := Vector2(300.0, 300.0)

var _stage_layer: CanvasLayer
var _sheet: CanvasLayer


func setup(parent: Node) -> void:
	open_water(parent, sc.wind_from_deg + 90.0)
	target_heading = heading_for_twa(90.0)
	boat.physics.u = 3.0
	boat.snap_visual()
	helm_on = true
	QuizHost.show_ui = true
	QuizHost.auto_answers.clear()
	QuizHost.pause_menu = null


func _one(bank_id: StringName, qid: StringName) -> void:
	var src: QuizBank = QuizBank.load_bank(bank_id)
	var b := QuizBank.new()
	b.id = src.id
	b.title_key = src.title_key
	for q: QuizQuestion in src.questions:
		if q.id == qid:
			b.questions.append(q)
	QuizHost.start_bank(b, 1, 1, {}, {}, 63)


func _show_stage(on: bool) -> void:
	if on and _stage_layer == null:
		Game.pending_lesson = &""
		_stage_layer = CanvasLayer.new()
		_stage_layer.layer = STAGE_LAYER
		world.add_child(_stage_layer)
		var c := SubViewportContainer.new()
		c.stretch = true
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		_stage_layer.add_child(c)
		var vp := SubViewport.new()
		vp.own_world_3d = true
		vp.msaa_3d = Viewport.MSAA_4X
		c.add_child(vp)
		vp.add_child((load(STAGE_SCENE) as PackedScene).instantiate())
	elif not on and _stage_layer != null:
		_stage_layer.queue_free()
		_stage_layer = null


func _show_sheet() -> void:
	QuizHost.close()
	_sheet = CanvasLayer.new()
	_sheet.layer = SHEET_LAYER
	world.add_child(_sheet)
	var bg := ColorRect.new()
	bg.color = Color(0.93, 0.94, 0.95)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet.add_child(bg)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override(&"h_separation", 14)
	grid.add_theme_constant_override(&"v_separation", 6)
	grid.position = Vector2(640.0 - 2.0 * CELL.x - 21.0, 16.0)
	_sheet.add_child(grid)
	for i: int in QuizImage.KNOTS.size():
		var col := VBoxContainer.new()
		col.add_theme_constant_override(&"separation", 0)
		var r := TextureRect.new()
		r.texture = load(QuizImage.knot_path(QuizImage.KNOTS[i])) as Texture2D
		r.custom_minimum_size = CELL
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		col.add_child(r)
		var l := Label.new()
		l.text = str(i + 1)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_color_override(&"font_color", Color(0.1, 0.1, 0.12))
		l.add_theme_font_size_override(&"font_size", 22)
		col.add_child(l)
		grid.add_child(col)


func tick(t: float) -> void:
	if t >= 2.0 and not has_mark("boat_part"):
		_show_stage(true)
		_one(&"boat_parts", &"part_boom_vang")
		mark("boat_part")
	elif t >= 14.0 and not has_mark("lights"):
		_show_stage(false)
		Clock.game_time = 22.0 * 3600.0
		_one(&"night_lights", &"lights_power_starboard")
		QuizHost.choose((QuizHost.right_position() + 1) % 4)
		mark("lights")
	elif t >= 26.0 and not has_mark("knot"):
		Clock.game_time = 10.0 * 3600.0
		_one(&"knots_gear", &"name_bowline")
		mark("knot")
	elif t >= 38.0 and not has_mark("sheet"):
		_show_sheet()
		mark("sheet")
	drive()
