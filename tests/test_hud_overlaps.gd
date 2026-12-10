extends GutTest
## Ticket 93: every HUD piece stays inside the safe area (HudStyle.SAFE from each edge) and clear
## of the others at every supported size and HUD text size, with the longest strings of
## data/text/en.csv; the round chart's labels never overlap each other, the boat icon or the
## depth number.

const KN: float = 0.514444
const HUD_SCENE := preload("res://ui/hud/hud.tscn")
const BOAT_CONFIG: BoatConfig = preload("res://data/boats/sloop32_physics.tres")
const HINT_CARD_SCENE := preload("res://ui/hud/hint_card.tscn")
const LESSON_CARD_W: float = 300.0  # LessonCard.W (it needs a running lesson to build)
const LESSON_CARD_H: float = 220.0
## 1280 x 800 (and the Steam Deck), 1920 x 1080 as the HUD sees it (canvas_items stretch,
## expand: 1422 x 800) and as raw pixels.
const SIZES: Array[Vector2] = [Vector2(1280, 800), Vector2(1422, 800), Vector2(1920, 1080)]
const SCALES: Array[float] = [1.0, 1.25, 1.5]
## What the objective slot shows (one at a time).
const OBJECTIVE_KINDS: Array[StringName] = [&"objective", &"mob", &"shelter"]


class StubBoat:
	extends Node
	var physics: BoatPhysics
	var controls: BoatControls
	var motor: Motor
	var anchor: Anchor
	var autopilot: Autopilot


var _boat: StubBoat
var _hud: Hud
var _fps: FpsCounter
var _hint: HintCard
var _lesson: Control
var _mode_saved: StringName
var _longest: String = ""
var _longest_wx: String = ""
var _longest_hint: String = ""


func before_all() -> void:
	var f := FileAccess.open("res://data/text/en.csv", FileAccess.READ)
	f.get_csv_line()
	while not f.eof_reached():
		var row: PackedStringArray = f.get_csv_line()
		if row.size() < 2:
			continue
		var v: String = row[1]
		if v.length() > _longest.length() and not v.contains("\n"):
			_longest = v
		if row[0].begins_with("HINT_") and v.length() > _longest_hint.length():
			_longest_hint = v
		if row[0].begins_with("WX_") and v.length() > _longest_wx.length() and not v.contains("%"):
			_longest_wx = v


func before_each() -> void:
	_mode_saved = Game.mode
	Game.mode = &"learn"
	Seabed.depth_override = func(_p: Vector2) -> float: return 7.0
	_boat = StubBoat.new()
	var p := BoatPhysics.new(BOAT_CONFIG)
	_boat.physics = p
	_boat.controls = BoatControls.new()
	_boat.controls.physics = p
	_boat.motor = Motor.new()
	_boat.motor.physics = p
	_boat.anchor = Anchor.new()
	_boat.anchor.physics = p
	_boat.autopilot = Autopilot.new()
	for n: Node in [_boat.controls, _boat.motor, _boat.anchor, _boat.autopilot]:
		_boat.add_child(n)
	_boat.autopilot.setup(p, _boat.controls, _boat.motor, _boat.anchor)
	add_child_autofree(_boat)
	p.sog = 3.0
	p.tws = 12.6 * KN
	p.aws = 16.9 * KN
	p.twa = deg_to_rad(45.0)
	p.awa = deg_to_rad(30.0)
	# everything at once: engine, anchor, auto-sail with a destination
	_boat.motor.state = Motor.State.RUNNING
	_boat.motor.throttle = 0.66
	_boat.anchor.state = Anchor.State.SET
	_boat.anchor.rode_out = 32.0
	_boat.anchor.hint = "MSG_MOTOR_ASTERN_SET"
	_hud = HUD_SCENE.instantiate() as Hud
	_hud.boat = _boat
	_hud.lesson_text = "K3 " + _longest
	add_child_autofree(_hud)
	_fps = FpsCounter.new()
	_fps.hud = _hud
	_hud.add_child(_fps)
	_hud.fps_counter = _fps
	_hint = HINT_CARD_SCENE.instantiate() as HintCard
	_hint.fps_counter = _fps
	_hud.slot_lesson_card.add_child(_hint)
	_hint.show_text(_longest_hint)
	# the lesson card shares the slot with the hint card (never both); a stand-in of its size
	_lesson = Control.new()
	_lesson.size = Vector2(LESSON_CARD_W, LESSON_CARD_H)
	_lesson.visible = false
	_hud.slot_lesson_card.add_child(_lesson)


func after_each() -> void:
	Game.mode = _mode_saved
	Seabed.depth_override = Callable()


## Lays the HUD out at a size and text scale with every top piece showing its longest text.
func _lay_out(vs: Vector2, scale: float, objective: StringName, lesson_card: bool) -> void:
	# The lesson card runs with the anchor up: at 150% the anchor panel, the tide line and the
	# FPS counter leave it no rows (LessonCard's own limit, ticket 64; see the ticket's notes).
	_boat.anchor.state = Anchor.State.UP if lesson_card else Anchor.State.SET
	_hud.screen_override = vs
	_hud.set_text_scale(scale)  # refreshes every box from the boat
	# the pieces the stub world cannot drive, forced on with their longest text
	_hud.weather_pill.label = _longest_wx + " · " + _longest_wx
	_hud.weather_pill.visible = true
	_hud.gust_pill.shown = true
	_hud.gust_pill.set(&"_label", tr("HUD_GUST_PILL") % [10, 35])
	_hud.gust_pill.visible = true
	for c: Node in _hud.slot_objective.get_children():
		(c as Control).visible = false
	match objective:
		&"objective":
			_hud.objective_pill.title = _longest
			_hud.objective_pill.sub = _longest
			_hud.objective_pill.visible = true
		&"mob":
			_hud.mob_pill.label = _longest
			_hud.mob_pill.visible = true
		&"shelter":
			_hud.shelter_banner.visible = true
	_hud.objective_side_w = 48.0 + 10.0  # passage mode's factor chip beside it
	_hud.event_bar.clear()
	_hud.event_bar.lines = []
	for i: int in 3:
		_hud.event_bar.lines.append({"text": _longest + str(i), "kind": &"warning", "age": 0.0})
	_hud.tide_widget.tide_text = tr("HUD_TIDE_FALLING") % 0.9
	_hud.tide_widget.current_kn = 1.2
	_hud.tide_widget.visible = true
	_hint.visible = not lesson_card
	_lesson.visible = lesson_card
	_fps.refresh()
	_hint._process(0.0)
	_hud._layout()
	_fps._place()
	_hint._process(0.0)
	# the lesson card's own rules (LessonCard): under the FPS counter, rows cut to end above the
	# left column
	var top: float = _fps.position.y + _fps.size.y + 6.0
	_lesson.position = Vector2(0.0, top - _hud.slot_lesson_card.position.y)
	_lesson.size.y = minf(LESSON_CARD_H, _hud.left_column_top - HudStyle.GAP - top)
	_hud._layout()  # again, with the cards in place (the game lays out every frame)


## Every piece's rect: name -> Rect2 (only the ones showing).
func _rects() -> Dictionary:
	var out: Dictionary = {}
	for n: StringName in _hud.visible_boxes():
		var r: Rect2 = _hud.box_rect(n)
		if r.has_area():
			out[n] = r
	if _hud.look_indicator.visible:
		out[&"look"] = Rect2(_hud.look_indicator.global_position, _hud.look_indicator.size)
	if _hud.tide_widget.visible:
		out[&"tide"] = Rect2(_hud.tide_widget.global_position, _hud.tide_widget.size)
	out[&"fps"] = Rect2(_fps.global_position, _fps.size)
	var card: Control = _hint if _hint.visible else _lesson
	out[&"lesson_card"] = Rect2(card.global_position, card.size)
	var chip := Vector2(48.0, 28.0)
	out[&"passage_chip"] = Rect2(_hud.objective_side_position(chip, 10.0, 66.0), chip)
	return out


func _check(vs: Vector2, scale: float, objective: StringName, lesson_card: bool) -> void:
	_lay_out(vs, scale, objective, lesson_card)
	var tag: String = (
		"%dx%d @ %.2f, %s%s"
		% [vs.x, vs.y, scale, objective, " + lesson card" if lesson_card else ""]
	)
	var safe := Rect2(Vector2.ONE * HudStyle.SAFE, vs - Vector2.ONE * HudStyle.SAFE * 2.0)
	var rects: Dictionary = _rects()
	var names: Array = rects.keys()
	for i: int in names.size():
		var a: Rect2 = rects[names[i]]
		assert_true(safe.encloses(a), "%s: %s %s inside the safe area" % [tag, names[i], a])
		for j: int in range(i + 1, names.size()):
			var b: Rect2 = rects[names[j]]
			if _may_overlap(names[i], names[j]):
				continue
			assert_false(
				a.intersects(b), "%s: %s %s overlaps %s %s" % [tag, names[i], a, names[j], b]
			)


## A first-time hint card is short-lived and may sit over the left column's top box (the anchor
## panel) when both show at once; everything else stays apart.
func _may_overlap(a: StringName, b: StringName) -> bool:
	if _lesson.visible:
		return false
	var col: Array[StringName] = [&"anchor", &"speed"]
	return (a == &"lesson_card" and b in col) or (b == &"lesson_card" and a in col)


func test_every_piece_on_screen_and_apart() -> void:
	for vs: Vector2 in SIZES:
		for scale: float in SCALES:
			for o: StringName in OBJECTIVE_KINDS:
				_check(vs, scale, o, false)
			_check(vs, scale, &"objective", true)


func test_long_text_shortens_with_an_ellipsis() -> void:
	_lay_out(Vector2(1280, 800), 1.5, &"objective", false)
	assert_lt(_hud.objective_pill.size.x, 640.0, "the objective pill stays narrow")
	assert_string_ends_with(_hud.objective_pill.fit(_longest, &"bold", 16.0, 200.0), "…")
	assert_eq(_hud.objective_pill.fit("Waypoint", &"bold", 16.0, 200.0), "Waypoint")


## The gust pill hung half off the right edge: its slot (a plain Control) had no width.
func test_gust_pill_inside_the_right_edge() -> void:
	for scale: float in SCALES:
		_lay_out(Vector2(1280, 800), scale, &"objective", false)
		var r := Rect2(_hud.gust_pill.global_position, _hud.gust_pill.size)
		assert_lte(r.end.x, 1280.0 - HudStyle.SAFE, "gust pill right edge at %.2f" % scale)


func test_systems_panel_and_quiz_card_fit() -> void:
	for vs: Vector2 in SIZES:
		var safe := Rect2(Vector2.ONE * HudStyle.SAFE, vs - Vector2.ONE * HudStyle.SAFE * 2.0)
		var sys := Rect2(SystemsOverlay.PANEL_POS, SystemsOverlay.PANEL_SIZE)
		assert_true(safe.encloses(sys), "systems panel %s at %s" % [sys, vs])
		var quiz := Rect2(
			(vs - Vector2(QuizCard.W, QuizCard.H)) * 0.5, Vector2(QuizCard.W, QuizCard.H)
		)
		assert_true(safe.encloses(quiz), "quiz card %s at %s" % [quiz, vs])


# --- round chart labels ---


func _chart_view(data: ChartData, center: Vector2, rot: float) -> ChartView:
	var v := ChartView.new()
	v.circular = true
	v.size = Vector2.ONE * HudStyle.DEPTH_CHART_PX
	v.data = data
	v.center = center
	v.m_per_px = DepthChart.RADIUS_M / (HudStyle.DEPTH_CHART_PX * 0.5)
	v.rotation_rad = rot
	return v  # placement needs no tree; the caller frees it


func _assert_apart(v: ChartView, tag: String) -> Array[Dictionary]:
	var placed: Array[Dictionary] = v.place_labels()
	var boat := Rect2()
	if v.physics != null:
		var bq: Vector2 = v.world_to_view(v.physics.pos)
		boat = Rect2(bq - ChartView.BOAT_HALF, ChartView.BOAT_HALF * 2.0)
	for i: int in placed.size():
		var a: Rect2 = placed[i]["rect"]
		if boat.has_area():
			assert_false(a.intersects(boat), "%s: %s clear of the boat" % [tag, placed[i]["text"]])
		for r: Rect2 in v.reserved:
			assert_false(a.intersects(r), "%s: %s clear of %s" % [tag, placed[i]["text"], r])
		for j: int in range(i + 1, placed.size()):
			var b: Rect2 = placed[j]["rect"]
			assert_false(
				a.intersects(b),
				"%s: '%s' %s overlaps '%s' %s" % [tag, placed[i]["text"], a, placed[j]["text"], b]
			)
	return placed


## A nun and a can 20 m apart with their lights (the depth chart still), a lighthouse, a harbour
## and an island name next to each other and the boat on top.
func test_round_chart_labels_never_overlap() -> void:
	var d := ChartData.new()
	var marks: Array = [
		["red_nun", Vector2(0, 0), "2", "Fl R 4s"],
		["green_can", Vector2(-20, 4), "1", "Fl G 4s"],
		["red_nun", Vector2(0, 40), "4", "Fl R 3s"],
		["green_can", Vector2(-24, 42), "3", "Fl G 3s"],
		["lighthouse", Vector2(30, -20), "", "Fl(2) W 10s"],
		["safe_water", Vector2(10, 20), "", "Mo(A) W 8s"],
	]
	for m: Array in marks:
		d.symbols.append({"kind": StringName(m[0]), "p": m[1], "label": m[2], "light": m[3]})
	d.labels.append({"text": "Port Calder", "p": Vector2(0, -60), "size": 16, "radius": 40.0})
	d.labels.append(
		{
			"text": "Calder Marina",
			"p": Vector2(10, -40),
			"size": 16,
			"radius": 30.0,
			"harbour": true
		}
	)
	var phys := BoatPhysics.new(BOAT_CONFIG)
	phys.pos = Vector2(-8, 10)
	for rot: float in [0.0, 0.7, -2.0]:
		var v: ChartView = _chart_view(d, Vector2.ZERO, rot)
		v.physics = phys
		v.reserved = [Rect2(80, 160, 40, 24)]
		var placed: Array[Dictionary] = _assert_apart(v, "rot %.1f" % rot)
		var texts: Array[String] = []
		for l: Dictionary in placed:
			texts.append(String(l["text"]))
		assert_has(texts, "Port Calder", "the island name wins (rot %.1f)" % rot)
		assert_does_not_have(texts, "Fl R 4s", "a numbered mark's light is for the full chart")
		v.free()


## Every mark of the default (first) region seen from beside it, boat-up and north-up.
func test_round_chart_labels_on_the_default_region() -> void:
	var region := load(RegionIndex.default_path()) as RegionData
	assert_not_null(region)
	var d := ChartData.new()
	d.build(region)
	var phys := BoatPhysics.new(BOAT_CONFIG)
	var n: int = 0
	for e: Dictionary in d.symbols:
		var c: Vector2 = e["p"] + Vector2(60.0, 40.0)
		phys.pos = c
		for rot: float in [0.0, 2.2]:
			var v: ChartView = _chart_view(d, c, rot)
			v.physics = phys
			_assert_apart(v, "%s rot %.1f" % [e["id"], rot])
			v.free()
		n += 1
	assert_gt(n, 10, "the region has marks")
