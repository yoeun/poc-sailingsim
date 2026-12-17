extends GutTest
## Issue #46: skip time at anchor (10 game-minute steps, stop checks, the pause menu item).

const DAY_S: float = 86400.0
const WORLD_SCENE: String = "res://world/world.tscn"

var _clock: Dictionary
var _rate: float
var _world: Node


func before_each() -> void:
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	Clock.day_rate = 12.0
	Clock.game_time = 10.0 * 3600.0
	Clock.sim_time = 0.0
	Clock.paused = true  # nothing moves between frames; skip_to does not depend on it
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", "")
	add_child_autofree(_world)
	await wait_process_frames(1)


func after_each() -> void:
	var pm: PauseMenu = _world.call("pause_menu") if is_instance_valid(_world) else null
	if pm != null and pm.is_open():
		pm.close()
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Clock.paused = false


func _anchor() -> void:
	var a: Anchor = (_world.call("boat") as PlayerBoat).anchor
	a.state = Anchor.State.SET
	a.dragging = false


func _lock_sunny() -> Weather:
	var w: Weather = _world.get("weather")
	w.set_kind_now(&"sunny")
	w.plan.steps.clear()
	for i in 8:
		w.plan.steps.append(
			{
				"at_game_time": (13.0 + 3.0 * float(i)) * 3600.0,
				"kind": &"sunny",
				"wind_from_deg": 90.0
			}
		)
	return w


func test_skip_to_sunset_lands_on_the_event() -> void:
	_anchor()
	_lock_sunny()
	assert_true(_world.call("can_skip"))
	var boat: PlayerBoat = _world.call("boat")
	var pos: Vector2 = boat.physics.pos
	var heading: float = boat.physics.heading
	var sim: float = Clock.sim_time
	var target: float = SunCalc.next_event_game_time(Clock.game_time, &"sunset")
	var msg: String = _world.call("skip_to", target)
	assert_eq(msg, "")
	var want: float = SunCalc.event_hour(Clock.day(), &"sunset") * 3600.0
	assert_almost_eq(Clock.game_time, want, 60.0, "within 1 game minute of sunset")
	assert_almost_eq(Clock.game_time, target, 1e-6, "partial last step lands exactly")
	assert_eq(boat.physics.pos, pos, "the boat does not move")
	assert_eq(boat.physics.heading, heading)
	assert_eq(Clock.sim_time, sim, "sim_time does not move")


func test_stormy_at_14_stops_the_skip() -> void:
	_anchor()
	var w: Weather = _lock_sunny()
	w.plan.steps[1]["kind"] = &"stormy"  # 16:00 -> make it 14:00
	w.plan.steps[0]["at_game_time"] = 12.0 * 3600.0
	w.plan.steps[1]["at_game_time"] = 14.0 * 3600.0
	var hook_s: Array[float] = [0.0]
	_world.set("skip_hook", func(s: float) -> void: hook_s[0] += s)
	var msgs: Array = []
	var on_msg := func(t: String, k: StringName) -> void: msgs.append([t, k])
	Events.message.connect(on_msg)
	var msg: String = _world.call(
		"skip_to", SunCalc.next_event_game_time(Clock.game_time, &"sunset")
	)
	Events.message.disconnect(on_msg)
	assert_eq(msg, tr("SKIP_STOP_STORMY"))
	assert_almost_eq(Clock.game_time, 14.0 * 3600.0, 600.0, "stops at 14:00 +-10 game min")
	assert_almost_eq(hook_s[0], 4.0 * 3600.0, 1.0, "skip hook saw every step")
	assert_true(msgs.any(func(m: Array) -> bool: return m[0] == msg and m[1] == &"warning"))
	assert_almost_eq(
		Wind.main.base_speed, w.kind(&"stormy").wind_kn * 0.514444, 1e-3, "wind at target"
	)
	assert_eq(w.blend, 1.0, "the weather blend ran for the skipped time")


func test_later_checks_stop_the_skip() -> void:
	_anchor()
	_lock_sunny()
	var checks: Array[Callable] = _world.get("skip_checks")
	checks.append(func() -> String: return "deadline" if Clock.game_time >= 11.0 * 3600.0 else "")
	var msg: String = _world.call("skip_to", 18.0 * 3600.0)
	assert_eq(msg, "deadline")
	assert_almost_eq(Clock.game_time, 11.0 * 3600.0, 1e-6)


func test_day_changed_fires_when_skipping_past_midnight() -> void:
	_anchor()
	_lock_sunny()
	watch_signals(Clock)
	_world.call(
		"skip_to", SunCalc.next_event_game_time(Clock.game_time + 12.0 * 3600.0, &"sunrise")
	)
	assert_eq(Clock.day(), 2)
	assert_signal_emit_count(Clock, "day_changed", 1)


func test_refused_while_sailing_and_menu_item() -> void:
	var pm: PauseMenu = _world.call("pause_menu")
	assert_false(_world.call("can_skip"), "anchor up: no skip")
	pm.open()
	assert_false(pm.item_ids().has(&"skip_time"), "not on the top page")
	pm.open_boat_page()
	var b: Button = pm.current_page().item(&"skip_time") as Button
	assert_not_null(b, "Skip time on the pause menu's Boat page")
	assert_true(b.disabled, "greyed while sailing")
	var reason: Label = b.get_parent().get_node("Reason") as Label
	assert_eq(reason.text, tr("SKIP_ONLY_ANCHORED"))
	pm.close()
	var a: Anchor = (_world.call("boat") as PlayerBoat).anchor
	a.state = Anchor.State.SET
	a.dragging = true
	assert_false(_world.call("can_skip"), "not while dragging")
	_anchor()
	pm.open()
	pm.open_boat_page()
	b = pm.current_page().item(&"skip_time") as Button
	assert_false(b.disabled)
	var ids: Array[StringName] = pm.page_item_ids(PauseMenu.PAGE_BOAT)
	assert_lt(ids.find(&"skip_time"), ids.find(&"autosail"), "order 50, before Auto-sail")
	b.pressed.emit()
	var page: MenuList = pm.current_page()
	assert_eq(page.ids(), Clock.config.skip_targets)
	var row: Button = page.item(&"sunset") as Button
	var t: float = SunCalc.next_event_game_time(Clock.game_time, &"sunset")
	assert_eq(row.text, tr("SKIP_SUNSET") % ClockPill.hhmm(t / 3600.0))
	assert_true(row.text.begins_with("Sunset (18:"), row.text)
	_lock_sunny()
	row.pressed.emit()
	assert_false(pm.is_open(), "choosing closes the menu")
	assert_true(_world.get("skipping"))
	await wait_seconds(0.9)
	assert_false(_world.get("skipping"), "fades out and in")
	assert_almost_eq(Clock.game_time, t, 1e-3)
	assert_true(Clock.paused, "the clock's pause is restored")
