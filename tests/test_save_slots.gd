extends GutTest
## Ticket 53: save slots. A docked game saved to slot2 shows its day, money and place; an
## overwrite keeps the previous file as .bak; a damaged slot loads its .bak; both damaged is
## "damaged"; another build's save is greyed with its text; newest() is the latest save; a crash
## before or between the renames leaves the old save loadable.

const WORLD_SCENE: String = "res://world/world.tscn"
const FIXTURE: String = "res://tests/fixtures/saves/v2_docked.json"
const DIR: String = "user://test_saves/slots/"
const PALM: StringName = &"palm_cay_dock"
const SCREEN_SCENE := preload("res://ui/menus/save_load_screen.tscn")

var _old_dir: String
var _clock: Dictionary
var _mode: StringName


func before_all() -> void:
	_old_dir = SaveSlots.dir
	SaveSlots.dir = DIR


func after_all() -> void:
	_clear()
	SaveSlots.dir = _old_dir


func before_each() -> void:
	_clear()
	_clock = Clock.to_dict()
	_mode = Game.mode
	Game.pending_load = {}


func after_each() -> void:
	Clock.from_dict(_clock)
	Game.mode = _mode
	Game.pending_load = {}
	InputRouter.reset()
	Clock.paused = false


func _clear() -> void:
	for s: StringName in SaveSlots.SLOTS:
		for ext: String in [".json", ".json.bak", ".json.tmp", ".png"]:
			DirAccess.remove_absolute(DIR + String(s) + ext)


func _fixture() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))


func _garbage(p: String) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string("{ not json")
	f.close()


func _money(d: Dictionary) -> float:
	return float(((d["systems"] as Dictionary)["economy"] as Dictionary)["money"])


func test_save_to_slot2_info_reports_day_money_and_place() -> void:
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.set_start(1, 15.0 + 40.0 / 60.0)
	Clock.game_time += 2.0 * 86400.0  # day 3
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", RegionIndex.default_path())
	add_child_autofree(w)
	w.set_physics_process(false)
	var docking: DockingSequence = w.get("docking")
	docking.dock_now(docking.dock_by_id(PALM), 0, false)
	(w.get("economy") as Economy).money = 1240.0
	var thumb := Image.create(640, 480, false, Image.FORMAT_RGB8)
	thumb.fill(Color.CORNFLOWER_BLUE)
	assert_eq(SaveSlots.save(&"slot2", SaveGame.capture(w), SaveSlots.make_thumb(thumb)), OK)
	var i: Dictionary = SaveSlots.info(&"slot2")
	assert_true(i["exists"])
	assert_eq(i["error"], "")
	assert_eq(i["day"], 3)
	assert_eq(i["time"], "15:40")
	assert_eq(i["money"], 1240.0)
	assert_eq(i["location"], "Docked at Palm Cay")
	assert_eq(i["thumb_path"], DIR + "slot2.png")
	var img := Image.load_from_file(DIR + "slot2.png")
	assert_eq(img.get_size(), SaveSlots.THUMB_SIZE, "320 x 200 thumbnail")
	assert_false(SaveSlots.info(&"slot1")["exists"], "slot1 empty")


func test_location_texts() -> void:
	assert_eq(
		SaveSlots.location_text({"kind": "anchored", "place": "Isla Verde"}),
		"Anchored off Isla Verde"
	)
	assert_eq(
		SaveSlots.location_text({"kind": "sailing", "place": "Mount Ashby"}),
		"Sailing near Mount Ashby"
	)
	assert_eq(SaveSlots.location_text({"kind": "sea", "place": ""}), "At sea")


func test_overwrite_keeps_the_previous_file_as_bak() -> void:
	var d1: Dictionary = _fixture()
	assert_eq(SaveSlots.save(&"slot2", d1, null), OK)
	assert_false(FileAccess.file_exists(DIR + "slot2.json.bak"), "first save: no .bak")
	var d2: Dictionary = _fixture()
	(d2["systems"]["economy"] as Dictionary)["money"] = 777.0
	assert_eq(SaveSlots.save(&"slot2", d2, null), OK)
	assert_false(FileAccess.file_exists(DIR + "slot2.json.tmp"), "the .tmp is renamed")
	assert_eq(_money(SaveSlots.load_dict(&"slot2")), 777.0)
	assert_eq(_money(SaveGame.read(DIR + "slot2.json.bak")), 500.0, ".bak is the previous save")


func test_damaged_slot_loads_the_bak_and_both_damaged_is_damaged() -> void:
	var d2: Dictionary = _fixture()
	SaveSlots.save(&"slot2", _fixture(), null)
	(d2["systems"]["economy"] as Dictionary)["money"] = 777.0
	SaveSlots.save(&"slot2", d2, null)
	_garbage(DIR + "slot2.json")
	var d: Dictionary = SaveSlots.load_dict(&"slot2")
	assert_false(d.has("error"), "falls back to the .bak")
	assert_eq(_money(d), 500.0, "the .bak's contents")
	assert_eq(SaveSlots.info(&"slot2")["error"], "")
	_garbage(DIR + "slot2.json.bak")
	assert_eq(SaveSlots.load_dict(&"slot2"), {"error": "damaged"})
	assert_eq(SaveSlots.info(&"slot2")["error"], "damaged")
	assert_eq(SaveGame.error_text("damaged"), "This save is damaged")
	assert_true(FileAccess.file_exists(DIR + "slot2.json.bak"), "a .bak is never deleted")
	var scr := SCREEN_SCENE.instantiate()
	add_child_autofree(scr)
	assert_false((scr as SaveLoadScreen).choosable(&"slot2"), "greyed")
	assert_true(
		(scr as SaveLoadScreen).row_lines(&"slot2", SaveSlots.info(&"slot2")).has(
			"This save is damaged"
		)
	)


func test_other_builds_are_greyed_with_the_text() -> void:
	var d: Dictionary = _fixture()
	d["save_version"] = SaveGame.MIN_READ_VERSION - 1
	SaveGame.write(SaveSlots.path(&"slot1"), d)
	var n: Dictionary = _fixture()
	n["save_version"] = SaveGame.SAVE_VERSION + 1
	SaveGame.write(SaveSlots.path(&"slot3"), n)
	assert_eq(SaveSlots.info(&"slot1")["error"], "older")
	assert_eq(SaveSlots.info(&"slot3")["error"], "newer")
	assert_eq(SaveSlots.info(&"slot1")["day"], 1, "still shows its day")
	var scr := SCREEN_SCENE.instantiate() as SaveLoadScreen
	add_child_autofree(scr)
	assert_false(scr.choosable(&"slot1"))
	assert_false(scr.choosable(&"slot3"))
	assert_true(scr.row_lines(&"slot1", SaveSlots.info(&"slot1")).has("Made with an older build"))
	assert_true(scr.row_lines(&"slot3", SaveSlots.info(&"slot3")).has("Made with a newer build"))
	assert_true(scr.row(&"slot1").get_child(0).modulate.a < 1.0, "the row is greyed")
	assert_eq(SaveSlots.newest(), &"", "nothing to Continue")


func test_newest_picks_the_latest_saved_at() -> void:
	assert_eq(SaveSlots.newest(), &"")
	var t: int = 1_800_000_000
	var times: Dictionary = {&"slot1": t, &"auto": t + 1000, &"slot3": t + 10}
	for s: StringName in times:
		var d: Dictionary = _fixture()
		d["saved_at_unix"] = times[s]
		SaveSlots.save(s, d, null)
	assert_eq(SaveSlots.newest(), &"auto")
	var d3: Dictionary = _fixture()
	d3["saved_at_unix"] = t + 5000
	SaveSlots.save(&"slot3", d3, null)
	assert_eq(SaveSlots.newest(), &"slot3")


func test_crash_before_or_between_renames_leaves_the_old_save() -> void:
	SaveSlots.save(&"slot1", _fixture(), null)
	_garbage(DIR + "slot1.json.tmp")  # crashed while writing the new one: no rename yet
	var d: Dictionary = SaveSlots.load_dict(&"slot1")
	assert_false(d.has("error"), "the old save loads")
	assert_eq(_money(d), 500.0)
	DirAccess.remove_absolute(DIR + "slot1.json.tmp")
	# Crashed after slot1.json became .bak, before the .tmp became slot1.json.
	DirAccess.rename_absolute(DIR + "slot1.json", DIR + "slot1.json.bak")
	assert_false(SaveSlots.load_dict(&"slot1").has("error"), "the .bak loads")
	assert_true(SaveSlots.info(&"slot1")["exists"])


func test_save_screen_rows_and_confirm() -> void:
	SaveSlots.save(&"slot1", _fixture(), null)
	var scr := SCREEN_SCENE.instantiate() as SaveLoadScreen
	scr.mode = SaveLoadScreen.Mode.SAVE
	add_child_autofree(scr)
	await wait_process_frames(1)
	var got: Array[StringName] = []
	scr.slot_chosen.connect(func(s: StringName) -> void: got.append(s))
	assert_false(scr.choosable(&"auto"), "the autosave is shown but not choosable")
	assert_true(scr.choosable(&"slot2"))
	assert_eq(get_viewport().gui_get_focus_owner(), scr.row(&"slot2"), "first empty slot")
	scr.choose(&"slot2")
	assert_eq(got, [&"slot2"] as Array[StringName], "an empty slot saves at once")
	scr.choose(&"slot1")
	assert_true(scr.is_confirming(), "a used slot asks Overwrite?")
	assert_eq(got.size(), 1)
	scr.cancel_confirm()
	assert_false(scr.is_confirming())
	assert_eq(got.size(), 1, "B: no")
	scr.choose(&"slot1")
	(scr.get_node("Center/Panel/Box/Confirm/Yes") as Button).pressed.emit()
	assert_eq(got, [&"slot2", &"slot1"] as Array[StringName], "A: yes")
	assert_eq(scr.row_lines(&"slot2", SaveSlots.info(&"slot2"))[0], "Empty")
