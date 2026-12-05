extends GutTest

var _bar: EventBar


func before_each() -> void:
	_bar = EventBar.new()
	add_child_autofree(_bar)


func test_five_messages_in_one_second_shows_three_newest_on_top() -> void:
	for i in 5:
		_bar.push("Message %d" % i, &"info")
		_bar.advance(0.2)
	assert_eq(_bar.texts(), ["Message 4", "Message 3", "Message 2"] as Array[String])


func test_same_key_within_six_seconds_shows_once() -> void:
	_bar.push("Reef 1 in", &"info")
	_bar.advance(1.0)
	_bar.push("Reef 1 in", &"info")
	assert_eq(_bar.texts().count("Reef 1 in"), 1)
	_bar.advance(5.1)
	_bar.push("Reef 1 in", &"info")
	assert_eq(_bar.texts(), ["Reef 1 in"] as Array[String], "shown again after 6 s")


func test_message_fades_and_is_gone_after_4_3_s() -> void:
	_bar.push("Main up", &"info")
	_bar.advance(4.1)
	assert_eq(_bar.texts().size(), 1, "still fading at 4.1 s")
	_bar.advance(0.21)
	assert_eq(_bar.texts().size(), 0)


func test_alarm_hides_on_next_input() -> void:
	_bar.push("Anchor dragging!", &"alarm")
	_bar.push("Main up", &"info")
	var ev := InputEventKey.new()
	ev.keycode = KEY_W
	ev.pressed = true
	_bar.handle_input(ev)
	assert_eq(_bar.texts(), ["Main up"] as Array[String])


func test_listens_to_events_message() -> void:
	Events.message.emit("Engine running", &"warning")
	assert_eq(_bar.texts(), ["Engine running"] as Array[String])
	assert_eq(_bar.lines[0]["kind"], &"warning")


func test_disabled_bar_ignores_messages() -> void:
	_bar.enabled = false
	_bar.push("Main up", &"info")
	assert_eq(_bar.texts().size(), 0)
