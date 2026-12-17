extends GutTest
## Issue #18: the ice in a real World: which regions get an IceField, the two modes (the Cruise
## game has contact ice; a plain test World and the menu background have brash only; Learn has
## contact ice only with LessonData.ice), the hookups (charts, audio, passage, save, F2, F3),
## the forecast line, exact continuation after a load, and that a World without the ice runs
## bit for bit as it did before the ice existed (tests/reference/world_record.json, made at
## origin/main after #10 by tools/world_record.tscn, from code without the ice).

const WORLD_SCENE: String = "res://world/world.tscn"
const NORTH_ID: StringName = &"northwest"
const REFERENCE: String = "res://tests/reference/world_record.json"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const AT := Vector2(700.0, 700.0)  # open water off the inlet's mouth, deep, clear of docks
const MOUTH_ALONG: float = 0.0
## Why the record can differ, and what to do (in every failure message).
const RE_RECORD: String = (
	"If the boat, wind, waves, autopilot or traffic were changed on purpose (as #10 does), this is"
	+ " expected: re-record, from code without the ice. In a new empty <dir>: git archive <a commit"
	+ " without the ice> | tar -x -C <dir>; cp tests/helpers/world_record.gd* <dir>/tests/helpers/;"
	+ " cp tools/world_record.gd* tools/world_record.tscn <dir>/tools/; godot --headless --path"
	+ " <dir> --import; godot --headless --path <dir> tools/world_record.tscn --"
	+ " <dir>/world_record.json; cp <dir>/world_record.json tests/reference/world_record.json (see"
	+ " the header of tools/world_record.gd). If nothing like that changed, the ice leaks into a"
	+ " World that has none: that is the bug."
)
const DEBUG_LABELS: Array[String] = [
	"Ice: calve now", "Ice: dense field", "Ice: clear", "Ice: tide to peak ebb"
]

var _mode: StringName
var _seed: String
var _clock: Dictionary
var _rate: float
var _debug_build: bool
var _worlds: Array[Node] = []
var _cfg: IceConfig


func before_all() -> void:
	_cfg = load("res://data/ice_config.tres") as IceConfig


func before_each() -> void:
	_mode = Game.mode
	_seed = Game.seed_text
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	_debug_build = Game.debug_build
	Game.debug_build = true
	Game.pending_load = {}
	Game.new_game_options = {}
	Game.set_seed("1234")
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.set_start(1, 10.0)


func after_each() -> void:
	for w: Node in _worlds:
		if is_instance_valid(w):
			if w.get_parent() != null:
				w.get_parent().remove_child(w)
			w.free()
	_worlds.clear()
	ContactWorld.clear()
	Seabed.depth_override = Callable()
	InputRouter.reset()
	Game.pending_load = {}
	Game.debug_build = _debug_build
	Game.mode = _mode
	Game.set_seed(_seed)
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Clock.paused = false
	Clock.passage_factor = 1
	Game.pending_lesson = &""
	Clock.set_mode(&"cruise")


func after_all() -> void:
	RegionLoader.clear()
	Wind.main = null


## A World in region `id` under the test. opts: "game" (a Cruise game world: force_game_start),
## "ice" (World.ice), "load" (a save to load), "traffic" (ai_traffic).
func _world(id: StringName, opts: Dictionary = {}) -> Node:
	if opts.has("load"):
		Game.pending_load = opts["load"]
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", RegionIndex.path_for(id) if id != &"" else "")
	if opts.get("game", false):
		w.set("force_game_start", true)
	if opts.get("ice", false):
		w.set("ice", true)
	if opts.get("traffic", false):
		w.set("ai_traffic", true)
	add_child(w)
	w.set_physics_process(false)
	_worlds.append(w)
	return w


func _free(w: Node) -> void:
	_worlds.erase(w)
	w.get_parent().remove_child(w)
	w.free()
	RegionLoader.clear()


func _calder() -> StringName:
	return RegionIndex.default_id()


func _field(w: Node) -> IceField:
	return w.get("ice_field") as IceField


func _has_ice_in_moving() -> bool:
	for o: Variant in ContactWorld.moving:
		if o is IcePiece:
			return true
	return false


func _ice_labels() -> Array[String]:
	var out: Array[String] = []
	for l: String in DebugMenu.registered_labels():
		if l.begins_with("Ice"):
			out.append(l)
	return out


## The glacier island of the Northern Sound's cached region resource.
func _glacier() -> IslandData:
	var r := load(RegionIndex.path_for(NORTH_ID)) as RegionData
	for d: IslandData in r.islands:
		if d.type == IslandData.Type.FJORD:
			return d
	return null


func _lone(f: IceField, kind: IcePiece.Kind, at: Vector2) -> IcePiece:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var p: IcePiece = IcePiece.make(kind, _cfg, rng, at)
	if kind == IcePiece.Kind.BERGY:
		p.diam0_m = 12.0
		p.freeboard0_m = 4.0
		p.set_scale(1.0)
	f.pieces.append(p)
	return p


## A save as the file keeps it (SaveGame writes the JSON text at full precision).
func _through_the_file(d: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(d, "", false, true)) as Dictionary


func _step(w: Node, n: int) -> void:
	for i: int in n:
		w.call("_inner_step", DT)


## What a continuation must leave equal: the boat, the hull and the ice (every piece, the
## calving timers and the generators), as { "boat": Array, "ice": Dictionary }.
func _state(w: Node) -> Dictionary:
	var b: PlayerBoat = w.call("boat")
	var p: BoatPhysics = b.physics
	var f: IceField = _field(w)
	return {
		"boat": [p.pos.x, p.pos.y, p.heading, p.u, p.v, p.yaw_rate, p.hull_damage, Clock.sim_time],
		"ice": f.to_dict() if f != null else {},
	}


func _assert_same_state(got: Dictionary, want: Dictionary, what: String) -> void:
	assert_eq(got["boat"], want["boat"], "%s: the boat" % what)
	var g: Dictionary = got["ice"]
	var w: Dictionary = want["ice"]
	for k: Variant in w:
		assert_eq(g.get(k), w[k], "%s: ice %s" % [what, k])


# --- region gating ---


func test_calder_world_has_no_ice_at_all() -> void:
	var w: Node = _world(_calder(), {"game": true})
	assert_null(_field(w), "no IceField in the tropics")
	assert_null(IceField.main)
	assert_null(w.find_child("IceField", true, false))
	assert_null(w.find_child("IceVisuals", true, false))
	assert_false(SaveGame.registered().has(&"ice"), "nothing to save")
	assert_eq(_ice_labels(), [] as Array[String], "no F2 items")
	var fc: FullChart = w.get("full_chart")
	assert_null(fc.ice_layer, "no layer on the full chart")
	assert_false(IceLayer.in_overlays(fc.chart), "and none in its lists")
	var dc: DepthChart = (w.get("_hud") as Hud).depth_chart
	assert_null(dc.ice_layer, "none on the round chart")
	assert_eq(ForecastBoard.ice_line(null), "", "no forecast line")
	fc.forecast.show_from(Clock.game_time)
	assert_eq(fc.forecast.ice, "")
	assert_null(w.get("audio").get("ice_field"), "no audio hookup")
	assert_null(w.get("passage").get("ice"), "no passage hookup")
	assert_false(_f3_has_ice(w), "no F3 line")


func test_northern_sound_without_a_calving_glacier_has_none_either() -> void:
	var g: IslandData = _glacier()
	var was: float = g.calving
	g.calving = 0.0
	var w: Node = _world(NORTH_ID, {"game": true})
	g.calving = was
	assert_null(_field(w), "no source, no field")
	assert_null(IceField.main)
	assert_null(w.find_child("IceField", true, false))
	assert_false(IceLayer.in_overlays((w.get("full_chart") as FullChart).chart))
	assert_eq(_ice_labels(), [] as Array[String])
	assert_eq(ForecastBoard.ice_line(IceField.main), "")
	assert_false(SaveGame.registered().has(&"ice"))


# --- modes ---


func test_a_plain_world_has_brash_only() -> void:
	var w: Node = _world(NORTH_ID)
	var f: IceField = _field(w)
	assert_not_null(f, "the Northern Sound has a source")
	assert_false(bool(w.get("ice")), "World.ice defaults to false")
	assert_false(f.contact_on, "brash only")
	assert_gt(f.brash.size(), 20, "the warm start put brash at the glacier")
	assert_true(f.zone.is_empty(), "no zone")
	f.step(DT)
	assert_false(_has_ice_in_moving(), "ContactWorld.moving gets no ice")
	assert_not_null(w.find_child("IceVisuals", true, false), "the brash is drawn")
	assert_eq(f.boat, (w.call("boat") as PlayerBoat).physics)


func test_the_cruise_game_has_contact_ice() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	var f: IceField = _field(w)
	assert_not_null(f)
	assert_true(bool(w.get("ice")), "the player's Cruise game sets World.ice")
	assert_true(f.contact_on)
	assert_gt(f.pieces.size(), 20, "bergy bits and growlers from the warm start")
	assert_false(f.zone.is_empty(), "with a charted zone")
	assert_eq(IceField.main, f)
	assert_true(SaveGame.registered().has(&"ice"))
	assert_eq(SaveGame.system(&"ice"), f)


func test_a_world_that_asks_for_ice_gets_contact_ice() -> void:
	var w: Node = _world(NORTH_ID, {"ice": true})
	assert_true(_field(w).contact_on, "tests and quality scenarios ask with World.ice")


func test_the_menu_background_has_brash_only() -> void:
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", RegionIndex.path_for(NORTH_ID))
	w.set("attract", true)
	add_child(w)
	w.set_physics_process(false)
	_worlds.append(w)
	var f: IceField = _field(w)
	assert_not_null(f)
	assert_false(f.contact_on)
	assert_gt(f.brash.size(), 20)


func _learn(ice: bool) -> LessonHarness:
	var lesson: LessonData = LearnProgress.lesson(&"T1")
	var was_region: StringName = lesson.region
	var was_ice: bool = lesson.ice
	lesson.region = NORTH_ID
	lesson.ice = ice
	var h := LessonHarness.new(self)
	h.build(&"T1", false)
	lesson.region = was_region
	lesson.ice = was_ice
	return h


func test_learn_has_contact_ice_only_with_the_lesson_flag() -> void:
	assert_false(LessonData.new().ice, "default false")
	var h: LessonHarness = _learn(false)
	var f: IceField = _field(h.world)
	assert_not_null(f, "a Learn lesson in the Northern Sound still shows the brash")
	assert_false(f.contact_on, "no contact ice in Learn")
	assert_gt(f.brash.size(), 20)
	assert_true(f.zone.is_empty())
	h.free_world()
	RegionLoader.clear()
	h = _learn(true)
	f = _field(h.world)
	assert_true(f.contact_on, "LessonData.ice asks for it")
	assert_gt(f.pieces.size(), 20)
	h.free_world()


# --- hookups and the end of a World ---


func test_the_cruise_world_hooks_the_field_up() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	var f: IceField = _field(w)
	var b: PlayerBoat = w.call("boat")
	assert_eq(f.boat, b.physics)
	assert_eq(f.autopilot, b.autopilot)
	assert_eq(f.splash_fx, (w.get("marine_life") as MarineLife).fx)
	assert_eq(w.get("passage").get("ice"), f)
	assert_eq(w.get("audio").get("ice_field"), f)
	var fc: FullChart = w.get("full_chart")
	assert_not_null(fc.ice_layer)
	assert_true(IceLayer.in_overlays(fc.chart))
	var dc: DepthChart = (w.get("_hud") as Hud).depth_chart
	assert_not_null(dc.ice_layer)
	var v: IceVisuals = w.find_child("IceVisuals", true, false) as IceVisuals
	assert_not_null(v)
	assert_eq(v.field, f)
	assert_eq(v.get_parent(), w)
	assert_eq(f.get_parent(), w)
	assert_eq(_ice_labels(), DEBUG_LABELS, "F2 items")
	fc.forecast.show_from(Clock.game_time)
	assert_ne(fc.forecast.ice, "", "the forecast has the ice line")


func test_a_world_that_ends_leaves_no_ice_behind() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	var f: IceField = _field(w)
	# bring a piece next to the boat so the contact set holds ice
	var b: PlayerBoat = w.call("boat")
	b.physics.pos = AT
	_lone(f, IcePiece.Kind.BERGY, AT + Vector2(0.0, -30.0))
	f.step(DT)
	assert_true(_has_ice_in_moving(), "precondition: ice in the contact set")
	assert_eq(_ice_labels(), DEBUG_LABELS)
	_free(w)
	assert_null(IceField.main, "no stale field")
	assert_false(_has_ice_in_moving(), "no contact pieces")
	assert_eq(ContactWorld.moving.size(), 0)
	assert_eq(_ice_labels(), [] as Array[String], "F2 items gone")
	assert_false(SaveGame.registered().has(&"ice"))


func test_a_calder_world_after_a_northern_sound_game_has_nothing_left() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	assert_not_null(_field(w))
	_free(w)
	var c: Node = _world(_calder(), {"game": true})
	assert_null(_field(c))
	assert_null(IceField.main)
	assert_eq(ForecastBoard.ice_line(IceField.main), "")
	assert_false(_has_ice_in_moving())
	assert_eq(_ice_labels(), [] as Array[String])
	assert_false(SaveGame.registered().has(&"ice"))
	assert_null((c.get("full_chart") as FullChart).ice_layer)
	_free(c)
	var n: Node = _world(NORTH_ID, {"game": true})
	assert_not_null(_field(n), "and back again")
	assert_eq(IceField.main, _field(n))
	assert_eq(_ice_labels(), DEBUG_LABELS)


func test_a_new_game_after_a_game_with_ice_has_its_own_field() -> void:
	var first: Node = _world(NORTH_ID, {"game": true})
	var f1: IceField = _field(first)
	f1.calve_now(0)
	_free(first)
	var second: Node = _world(NORTH_ID, {"game": true})
	var f2: IceField = _field(second)
	assert_ne(f2, f1)
	assert_eq(IceField.main, f2)
	assert_ne(f2.pieces.size(), 0)
	assert_eq(_ice_labels(), DEBUG_LABELS, "one set of F2 items, not two")
	assert_eq(second.get("full_chart").ice_layer.field, f2, "the chart shows the new field")


# --- save and load ---


func test_a_save_with_ice_loads_the_same_field() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	var f: IceField = _field(w)
	_step(w, 30)
	var d: Dictionary = SaveGame.capture(w)
	assert_true((d["systems"] as Dictionary).has("ice"))
	var before: String = JSON.stringify(f.to_dict(), "", false, true)
	_free(w)
	var w2: Node = _world(NORTH_ID, {"game": true, "load": _through_the_file(d)})
	var f2: IceField = _field(w2)
	assert_eq(
		JSON.stringify(f2.to_dict(), "", false, true),
		before,
		"through the JSON text, field for field"
	)
	assert_true(f2.contact_on)


func test_a_save_without_ice_warm_starts_in_the_northern_sound() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	var d: Dictionary = SaveGame.capture(w)
	(d["systems"] as Dictionary).erase("ice")
	_free(w)
	var w2: Node = _world(NORTH_ID, {"game": true, "load": d})
	var f: IceField = _field(w2)
	assert_not_null(f)
	assert_true(f.contact_on, "a Cruise save")
	assert_gt(f.pieces.size(), 20, "warm-started, not empty")
	assert_gt(f.brash.size(), 20)
	assert_eq(f.sim_time(), config_warm_start(f), "it ran the warm start")


func config_warm_start(f: IceField) -> float:
	return f.config.warm_start_s


func test_a_save_without_usable_ice_data_warm_starts() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	var d: Dictionary = SaveGame.capture(w)
	(d["systems"] as Dictionary)["ice"] = {"unrelated": 1}
	_free(w)
	var w2: Node = _world(NORTH_ID, {"game": true, "load": d})
	assert_gt(_field(w2).pieces.size(), 20)


func test_a_calder_save_loads_without_ice_and_ignores_a_stray_key() -> void:
	var w: Node = _world(_calder(), {"game": true})
	var d: Dictionary = SaveGame.capture(w)
	assert_false((d["systems"] as Dictionary).has("ice"))
	_free(w)
	var plain: Node = _world(_calder(), {"game": true, "load": d.duplicate(true)})
	assert_null(_field(plain), "no field in the tropics")
	_free(plain)
	(d["systems"] as Dictionary)["ice"] = {"has_state": true, "pieces": {"n": 0}}
	var stray: Node = _world(_calder(), {"game": true, "load": d})
	assert_null(_field(stray), "a stray ice key from elsewhere does nothing")
	assert_null(IceField.main)


func test_exact_continuation_with_a_growler_20_m_off_the_bow() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	var f: IceField = _field(w)
	var b: PlayerBoat = w.call("boat")
	b.physics.pos = AT
	b.physics.heading = deg_to_rad(135.0)
	b.physics.u = 2.0
	b.snap_visual()
	var fwd := Vector2(sin(b.physics.heading), -cos(b.physics.heading))
	var g: IcePiece = _lone(f, IcePiece.Kind.GROWLER, AT + fwd * 20.0)
	g.vel = Vector2.ZERO
	_step(w, 3)
	var saved: Dictionary = SaveGame.capture(w)
	_step(w, 600)
	var end_a: Dictionary = _state(w)
	var hit: bool = (w.call("boat") as PlayerBoat).physics.hull_damage > 0.0
	gut.p("growler contact in the run: hull damage %s" % hit)
	_free(w)
	var w2: Node = _world(NORTH_ID, {"game": true, "load": _through_the_file(saved)})
	_step(w2, 600)
	_assert_same_state(_state(w2), end_a, "600 frames after a load")


func test_a_tow_from_the_ice_leaves_no_contact_and_no_damage_behind() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	var f: IceField = _field(w)
	var b: PlayerBoat = w.call("boat")
	b.physics.pos = AT
	b.physics.heading = deg_to_rad(135.0)
	b.physics.u = 2.0
	b.snap_visual()
	var fwd := Vector2(sin(b.physics.heading), -cos(b.physics.heading))
	var g: IcePiece = _lone(f, IcePiece.Kind.GROWLER, AT + fwd * 6.0)
	g.vel = Vector2.ZERO
	_step(w, 60)
	assert_true(_has_ice_in_moving(), "precondition: the boat is in the ice")
	var tow: Tow = w.get("tow")
	tow.fade = null
	tow.do_tow(true)
	var hits: Array[int] = [0]
	var on_ice := func(_k: StringName, _s: float, _d: float) -> void: hits[0] += 1
	Events.ice_contact.connect(on_ice)
	var damage: float = b.physics.hull_damage
	_step(w, 120)
	Events.ice_contact.disconnect(on_ice)
	assert_false(_has_ice_in_moving(), "no ice contact left over")
	for p: IcePiece in f.pieces:
		assert_gt(p.pos.distance_to(b.physics.pos), 20.0, "nothing lies on the boat")
	assert_eq(hits[0], 0, "no ice hit after the tow")
	assert_eq(b.physics.hull_damage, damage, "no damage from the ice after the tow")


# --- forecast ---


func _cleared_cruise_field() -> Array:
	var w: Node = _world(NORTH_ID, {"game": true})
	var f: IceField = _field(w)
	f.clear()
	return [w, f]


func test_forecast_says_thick_near_the_glacier_with_ice_inside_the_inlet() -> void:
	var a: Array = _cleared_cruise_field()
	var f: IceField = a[1]
	_lone(f, IcePiece.Kind.BERGY, f.face_point(0))
	f.rebuild_zone()
	assert_false(f.zone.is_empty())
	assert_false(f.zone.beyond(MOUTH_ALONG), "the ice lies inside the inlet")
	var name: String = _glacier().display_name
	assert_eq(ForecastBoard.ice_line(f), tr("FORECAST_ICE") % name)
	assert_true(ForecastBoard.ice_line(f).contains(name), "it names the inlet")
	var board := ForecastBoard.new()
	add_child_autofree(board)
	board.show_from(Clock.game_time)
	assert_eq(board.ice, tr("FORECAST_ICE") % name)
	assert_eq(board.alert, "", "the hurricane line is its own")
	assert_gt(board.board_height(), ForecastBoard.new().board_height(), "the line takes room")


func test_forecast_says_drifting_out_when_the_zone_is_past_the_mouth() -> void:
	var a: Array = _cleared_cruise_field()
	var f: IceField = a[1]
	_lone(f, IcePiece.Kind.BERGY, f.face_point(0))
	_lone(f, IcePiece.Kind.GROWLER, AT)
	f.rebuild_zone()
	assert_true(f.zone.beyond(MOUTH_ALONG), "zone cells past the mouth")
	var name: String = _glacier().display_name
	assert_eq(ForecastBoard.ice_line(f), tr("FORECAST_ICE_OUT") % name)
	assert_ne(tr("FORECAST_ICE_OUT"), "FORECAST_ICE_OUT", "the string exists")
	assert_ne(tr("FORECAST_ICE"), "FORECAST_ICE")


func test_forecast_has_no_ice_line_for_brash_only_or_no_field() -> void:
	var w: Node = _world(NORTH_ID)
	var f: IceField = _field(w)
	assert_eq(ForecastBoard.ice_line(f), "", "brash only: nothing to forecast")
	assert_eq(ForecastBoard.ice_line(null), "")


func test_the_ice_line_goes_under_the_hurricane_line() -> void:
	var a: Array = _cleared_cruise_field()
	var f: IceField = a[1]
	_lone(f, IcePiece.Kind.BERGY, f.face_point(0))
	f.rebuild_zone()
	var board := ForecastBoard.new()
	add_child_autofree(board)
	board.show_from(Clock.game_time)
	var plain: float = board.alert_height()
	board.alert = "x"
	var both: float = board.alert_height()
	assert_gt(plain, 0.0, "the ice line has a box")
	assert_gt(both, plain, "the hurricane line adds its own")


# --- F2 and F3 ---


func test_f2_items_act_on_the_field() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	var f: IceField = _field(w)
	var acts: Dictionary = {}
	for l: String in _ice_labels():
		acts[l] = _action(l)
	var n: int = f.pieces.size()
	(acts["Ice: calve now"] as Callable).call()
	assert_gt(f.pieces.size(), n, "calve now")
	(acts["Ice: clear"] as Callable).call()
	assert_eq(f.pieces.size() + f.brash.size(), 0, "clear")
	(acts["Ice: dense field"] as Callable).call()
	assert_gt(f.pieces.size(), 20, "dense field")
	assert_true(f.contact_on)
	var t0: float = Clock.game_time
	(acts["Ice: tide to peak ebb"] as Callable).call()
	assert_gt(Clock.game_time, t0, "the tide skip moves the clock on")
	var peak: float = Tide.norm_rate(Clock.game_time)
	assert_lt(peak, -0.5, "to an ebb")
	assert_lt(peak, Tide.norm_rate(Clock.game_time - 120.0), "its peak: falling before")
	assert_lt(peak, Tide.norm_rate(Clock.game_time + 120.0), "and rising after")
	f.step(DT)
	assert_gt(f.sim_time(), config_warm_start(f), "the field advanced by the jump rule")


func _action(label: String) -> Callable:
	for it: Dictionary in DebugMenu._registry:
		if it["label"] == label:
			return it["action"]
	return Callable()


## Whether the F3 panel's text for world w has an ice line.
func _f3_has_ice(w: Node) -> bool:
	var panel := PerfPanel.new()
	panel.world = w
	var found: bool = false
	for line: String in panel.text().split("\n"):
		if line.begins_with("ice "):
			found = true
	panel.free()
	return found


func test_the_f3_line_formats() -> void:
	var w: Node = _world(NORTH_ID, {"game": true})
	var f: IceField = _field(w)
	var pattern: String = (
		"^ice \\d+ \\(\\d+ bergy, \\d+ growler, \\d+ brash\\)"
		+ " · zone \\d+\\.\\d km² · calve in \\d+ min · contact \\d+$"
	)
	var re := RegEx.create_from_string(pattern)
	var line: String = IceDebug.status_line(f)
	assert_not_null(re.search(line), "format: %s" % line)
	assert_true(_f3_has_ice(w), "in the panel's text")
	var plain: Node = _world(NORTH_ID)
	assert_eq(IceDebug.status_line(_field(plain)), "ice brash only")
	assert_true(_f3_has_ice(plain))
	_free(w)
	_free(plain)
	var c: Node = _world(_calder(), {"game": true})
	assert_false(_f3_has_ice(c), "no source, no line")


# --- bit-identity with before the ice ---


func _reference() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(REFERENCE)) as Dictionary


func _same_as_reference(id: StringName) -> void:
	var ref: Array = _reference()[String(id)]
	# The reference was recorded at the old cruise day rate of 12; #132 made it 24 and pinned the
	# other ice tests to 12, so this one states the rate of its recording too.
	var config_rate: float = Clock.config.cruise_day_rate
	Clock.config.cruise_day_rate = 12.0
	Clock.day_rate = 12.0
	var got: PackedStringArray = WorldRecord.run(self, id)
	Clock.config.cruise_day_rate = config_rate
	assert_eq(got.size(), ref.size(), "%s: the same number of samples" % id)
	for i: int in mini(got.size(), ref.size()):
		assert_eq(
			got[i],
			String(ref[i]),
			"%s: sample %d (inner step %d). %s" % [id, i, (i + 1) * WorldRecord.EVERY, RE_RECORD]
		)


func test_a_world_without_world_ice_runs_bit_identical_to_before_the_ice_in_both_regions() -> void:
	_same_as_reference(_calder())
	_same_as_reference(NORTH_ID)
