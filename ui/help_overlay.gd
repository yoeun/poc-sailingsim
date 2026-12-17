extends CanvasLayer
## Lists every action of a context with its glyphs for the active device, read from
## InputMapTable and the current InputMap. H or B (ui_cancel) closes it. Opened by InputRouter.

const GLYPH_PX := 28
const ENTRY_W := 286
const LABEL_W := 150

@onready var _grid: GridContainer = $Center/Panel/Margin/Box/Grid


func _ready() -> void:
	set_process_input(false)


func open(ctx: int, device: StringName) -> void:
	_build(ctx, device)
	visible = true
	set_process_input(true)


func close() -> void:
	visible = false
	set_process_input(false)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"help") or event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		InputRouter.hide_help()


## [label_key, [glyph names]] lines for a context, in table order, merged by label.
static func lines_for(ctx: int, device: StringName) -> Array:
	if ctx == InputRouter.Context.MENUS:
		ctx = InputRouter.Context.SAILING
	var order: Array[String] = []
	var glyphs: Dictionary = {}
	for r: Dictionary in InputMapTable.rows():
		var action: StringName = r["action"]
		var label: String = _label_for(ctx, r)
		if label == "":
			continue
		if not glyphs.has(label):
			order.append(label)
			glyphs[label] = [] as Array[StringName]
		var names: Array[StringName] = Glyphs.names_for_action(action, device)
		if names.is_empty() and device == Glyphs.DEVICE_KEYBOARD:
			names = r["hint"]
		for n: StringName in names:
			if not (glyphs[label] as Array).has(n):
				(glyphs[label] as Array).append(n)
	var out: Array = []
	for label: String in order:
		if not (glyphs[label] as Array).is_empty():
			out.append([label, glyphs[label]])
	return out


static func _label_for(ctx: int, r: Dictionary) -> String:
	var action: StringName = r["action"]
	var label: String = r["label_key"]
	var boat: bool = InputRouter.boat_input_active_in(ctx)
	var chart: bool = ctx == InputRouter.Context.CHART
	if action in InputRouter.WHEEL_ACTIONS and action != &"command_wheel":
		return ""  # #84: the twelve direct call keys stay out of the help list
	match action:
		&"ui_accept", &"ui_cancel", &"ui_tab_prev", &"ui_tab_next":
			return ""
		&"steer_left", &"steer_right":
			return "ACT_CHART_PAN" if chart else (label if boat else "")
		&"chart_up", &"chart_down":
			return label if chart else ""
		&"main_trim", &"jib_trim":
			return "ACT_CHART_ZOOM" if chart else (label if boat else "")
		&"main_ease", &"jib_ease":
			return "ACT_CHART_FINE" if chart else (label if boat else "")
		&"cam_left", &"cam_right", &"cam_up", &"cam_down":
			return "ACT_CHART_TOOL_STICK" if chart else label
		&"cam_reset":
			if ctx == InputRouter.Context.FIRST_PERSON:
				return "ACT_LOOK_AHEAD"
			if InputRouter.route(ctx, action).get("hold", &"") == &"warp_cycle":
				return "CMD_WARP_CYCLE"  # #16: tap resets the camera, hold cycles warp
	var route: Dictionary = InputRouter.route(ctx, action)
	if route.is_empty():
		return ""
	var sailing: Dictionary = InputRouter.route(InputRouter.Context.SAILING, action)
	if sailing.get("tap", &"") == route["tap"]:
		return label
	return "CMD_" + String(route["tap"]).to_upper()


func _build(ctx: int, device: StringName) -> void:
	for c: Node in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	for line: Array in lines_for(ctx, device):
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(ENTRY_W, 0)
		row.add_theme_constant_override(&"separation", 4)
		for g: StringName in line[1]:
			row.add_child(_chip(g))
		var lbl := Label.new()
		lbl.text = tr(String(line[0]))
		lbl.custom_minimum_size = Vector2(LABEL_W, 0)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(lbl)
		_grid.add_child(row)


static func _chip(g: StringName) -> Control:
	var tex: Texture2D = Glyphs.texture(g)
	if tex != null:
		var r := TextureRect.new()
		r.texture = tex
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.custom_minimum_size = Vector2(GLYPH_PX, GLYPH_PX)
		return r
	var l := Label.new()
	l.text = Glyphs.fallback_text(g)
	l.custom_minimum_size = Vector2(GLYPH_PX, GLYPH_PX)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l
