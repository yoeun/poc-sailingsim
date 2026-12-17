extends GutTest
## Issue #92: the generic ResourceEditor, the F4 time panel's live day rate, the jump times,
## the debug-only creation of ui/debug/ and the F5 tabs on the live configs.

const TMP_PATH := "user://test_cfg.tres"
const WORLD_SCENE := preload("res://world/world.tscn")

var _changes: Array = []


func before_each() -> void:
	_changes.clear()


func after_each() -> void:
	Game.debug_build = OS.is_debug_build()
	InputRouter.reset()
	if FileAccess.file_exists(TMP_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_PATH))


func _on_changed(property: StringName, value: Variant) -> void:
	_changes.append([property, value])


func _editor(res: Resource) -> ResourceEditor:
	var ed := ResourceEditor.new()
	add_child_autofree(ed)
	ed.edit(res, "test")
	ed.changed.connect(_on_changed)
	return ed


func test_float_row_changes_live_value_and_emits() -> void:
	var cfg := BoatConfig.new()
	var ed: ResourceEditor = _editor(cfg)
	assert_true(ed.properties().has(&"mass_kg"))
	var le: LineEdit = ed.field(&"mass_kg") as LineEdit
	assert_not_null(le, "float row is a LineEdit")
	le.text = "6000.5"
	le.text_submitted.emit(le.text)
	assert_eq(cfg.mass_kg, 6000.5)
	assert_eq(_changes.size(), 1)
	assert_eq(_changes[0][0], &"mass_kg")
	assert_eq(_changes[0][1], 6000.5)
	assert_false(ed.set_text(&"mass_kg", "heavy"), "bad text is refused")
	assert_eq(cfg.mass_kg, 6000.5)
	assert_eq(le.text, "6000.5", "the row shows the live value again")


func test_int_bool_and_typed_array_rows() -> void:
	var tc := TimeConfig.new()
	var ed: ResourceEditor = _editor(tc)
	assert_true(ed.field(&"start_day_of_year") is SpinBox)
	assert_true(ed.field(&"passage_allowed") is CheckBox)
	(ed.field(&"passage_allowed") as CheckBox).button_pressed = false
	assert_false(tc.passage_allowed)
	assert_true(ed.set_text(&"passage_speeds", "1, 3, 9"))
	assert_eq(tc.passage_speeds, [1, 3, 9] as Array[int])
	assert_eq(tc.passage_speeds.get_typed_builtin(), TYPE_INT, "stays Array[int]")
	assert_true(ed.set_text(&"skip_targets", "sunrise, midday"))
	assert_eq(tc.skip_targets, [&"sunrise", &"midday"] as Array[StringName])
	var bc := BoatConfig.new()
	var ed2: ResourceEditor = _editor(bc)
	assert_true(ed2.set_text(&"reef_area_factor", "1.0, 0.8, 0.6"))
	assert_eq(bc.reef_area_factor, [1.0, 0.8, 0.6] as Array[float])
	assert_true(ed2.set_text(&"gz_deg", "0, 30, 90"))
	assert_eq(bc.gz_deg, PackedFloat32Array([0, 30, 90]))


func test_packed_vector2_round_trip() -> void:
	var cfg := BoatConfig.new()
	var ed: ResourceEditor = _editor(cfg)
	var before: PackedVector2Array = cfg.residuary_fn
	var text: String = ed.get_text(&"residuary_fn")
	assert_string_starts_with(text, "0.0:0.0, 0.15:0.0002, ")
	var parsed: Variant = ResourceEditor.from_text(text, before)
	assert_eq(typeof(parsed), TYPE_PACKED_VECTOR2_ARRAY)
	assert_eq(parsed, before, "text form parses back to the same points")
	assert_true(ed.set_text(&"residuary_fn", "0:0, 0.3:0.01, 0.5:0.25"))
	assert_eq(
		cfg.residuary_fn,
		PackedVector2Array([Vector2(0, 0), Vector2(0.3, 0.01), Vector2(0.5, 0.25)])
	)
	assert_eq(ed.get_text(&"residuary_fn"), "0.0:0.0, 0.3:0.01, 0.5:0.25")
	assert_false(ed.set_text(&"residuary_fn", "0:0, 0.3"), "a point without y is refused")


func test_save_back_and_revert() -> void:
	assert_eq(ResourceSaver.save(BoatConfig.new(), TMP_PATH), OK)
	var cfg := ResourceLoader.load(TMP_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as BoatConfig
	cfg.take_over_path(TMP_PATH)
	var ed: ResourceEditor = _editor(cfg)
	ed.set_text(&"mass_kg", "5500")
	ed.set_text(&"residuary_fn", "0:0, 0.5:0.3")
	assert_eq(ed.save_back(), OK)
	var disk := ResourceLoader.load(TMP_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as BoatConfig
	assert_eq(disk.mass_kg, 5500.0)
	assert_eq(disk.residuary_fn, PackedVector2Array([Vector2(0, 0), Vector2(0.5, 0.3)]))
	var text: String = FileAccess.get_file_as_string(TMP_PATH)
	assert_true(text.contains("\nkeel_area_m2 = 2.0\n"), "default values are written too")
	assert_eq(text.count("\nmass_kg = "), 1, "each property once")
	ed.set_text(&"mass_kg", "7000")
	ed.set_text(&"keel_area_m2", "3.5")
	_changes.clear()
	ed.revert()
	assert_eq(cfg.mass_kg, 5500.0, "revert restores the file's values")
	assert_eq(cfg.keel_area_m2, 2.0)
	assert_eq((ed.field(&"mass_kg") as LineEdit).text, "5500.0")
	var props: Array = _changes.map(func(c: Array) -> StringName: return c[0])
	assert_true(props.has(&"mass_kg") and props.has(&"keel_area_m2"))
	assert_eq(_changes.size(), 2, "only the changed properties are reported")


func test_time_panel_day_rate_applies_at_once() -> void:
	var cfg: TimeConfig = Clock.config
	var rate_before: float = cfg.cruise_day_rate
	var mode_before: StringName = Game.mode
	var paused_before: bool = Clock.paused
	var t_before: float = Clock.game_time
	Game.mode = &"cruise"
	Clock.paused = false
	var panel := TimePanel.new()
	add_child_autofree(panel)
	assert_eq(panel.editor.resource, Clock.config, "edits the live TimeConfig")
	assert_true(panel.editor.set_text(&"cruise_day_rate", "12"))  # #16: the default is 24
	var g0: float = Clock.game_time
	for i: int in 3600:
		Clock.advance(1.0 / 60.0)
	assert_almost_eq(Clock.game_time - g0, 720.0, 0.01)
	cfg.cruise_day_rate = rate_before
	Game.mode = mode_before
	Clock.set_mode(Game.mode)
	Clock.paused = paused_before
	Clock.game_time = t_before


func test_jump_times() -> void:
	var day: float = TimePanel.DAY_S
	assert_eq(TimePanel.jump_target(day + 8.0 * 3600.0, 12.0), day + 12.0 * 3600.0)
	assert_eq(TimePanel.jump_target(day + 13.0 * 3600.0, 12.0), 2.0 * day + 12.0 * 3600.0)
	assert_eq(TimePanel.next_jump_hour(5.0), 6.0)
	assert_eq(TimePanel.next_jump_hour(6.0), 9.0)
	assert_eq(TimePanel.next_jump_hour(17.0), 17.5)
	assert_eq(TimePanel.next_jump_hour(22.0), 6.0)
	assert_eq(TimePanel.hhmm(17.5), "17:30")


func _debug_nodes(n: Node, out: Array[Node]) -> void:
	var s: Script = n.get_script() as Script
	if s != null and s.resource_path.begins_with("res://ui/debug/"):
		out.append(n)
	if n.scene_file_path.begins_with("res://ui/debug/"):
		out.append(n)
	for c: Node in n.get_children():
		_debug_nodes(c, out)


func _world_debug_nodes(debug: bool) -> Array[Node]:
	Game.debug_build = debug
	var w: Node = WORLD_SCENE.instantiate()
	w.set("region_path", "")
	add_child_autofree(w)
	var found: Array[Node] = []
	_debug_nodes(w, found)
	return found


func test_release_build_creates_nothing_from_ui_debug() -> void:
	var found: Array[Node] = _world_debug_nodes(false)
	assert_eq(found.size(), 0, "nothing from ui/debug/ when Game.debug_build is false")
	assert_false(PauseMenu.is_registered(&"debug_weather"))
	assert_false(PauseMenu.is_registered(&"debug_time"))


func test_debug_build_creates_the_panels_on_live_configs() -> void:
	var found: Array[Node] = _world_debug_nodes(true)
	assert_gt(found.size(), 0, "the debug root exists in a debug build")
	var w: Node = found[0].get_parent()
	var root: DebugRoot = w.get("debug_root") as DebugRoot
	assert_not_null(root)
	assert_true(PauseMenu.is_registered(&"debug_weather"))
	assert_true(PauseMenu.is_registered(&"debug_time"))
	var boat: PlayerBoat = w.call("boat")
	var tabs: PhysicsPanel = root.physics_panel
	assert_eq(
		tabs.tab_names(), ["Boat", "Water", "Wind", "Motor", "Anchor", "Auto"] as Array[String]
	)
	assert_eq(tabs.editor("Boat").resource, boat.physics.cfg)
	assert_eq(tabs.editor("Wind").resource, Wind.main.config)
	assert_eq(tabs.editor("Auto").resource, boat.autopilot.cfg)
	# A live edit reaches the system that holds the config.
	var keel: float = boat.physics.cfg.keel_area_m2
	tabs.editor("Boat").set_text(&"keel_area_m2", "2.5")
	assert_eq(boat.physics.cfg.keel_area_m2, 2.5)
	boat.physics.cfg.keel_area_m2 = keel
	# A focused field in a panel takes the MENUS context (no boat input).
	root.toggle_physics()
	var le: LineEdit = tabs.editor("Boat").field(&"mass_kg") as LineEdit
	le.grab_focus()
	root._process(0.0)
	assert_eq(InputRouter.context(), InputRouter.Context.MENUS)
	root.toggle_physics()
	root._process(0.0)
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING)
	w.free()
	assert_false(PauseMenu.is_registered(&"debug_weather"), "unregistered with the world")
