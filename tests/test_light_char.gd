extends GutTest
## Ticket 66: light characteristics (LightChar), timed in sim seconds.


func _on_share(text: String, period: float) -> float:
	var on: int = 0
	var n: int = 10000
	for i: int in n:
		if LightChar.is_on(text, period * (i + 0.5) / n):
			on += 1
	return period * on / n


func test_flash_red_4s() -> void:
	for t: float in [0.0, 0.2, 0.49]:
		assert_true(LightChar.is_on("Fl R 4s", t), "on at %.2f" % t)
	for t: float in [0.5, 1.0, 2.0, 3.99]:
		assert_false(LightChar.is_on("Fl R 4s", t), "off at %.2f" % t)
	assert_true(LightChar.is_on("Fl R 4s", 4.1), "the next period flashes again")
	var ch: Dictionary = LightChar.parse("Fl R 4s")
	assert_eq(ch["color"], Color("#ff3a2a"))
	assert_almost_eq(float(ch["period"]), 4.0, 1e-6)
	assert_false(ch["fixed"])


func test_group_flash_2() -> void:
	for t: float in [0.25, 1.75]:
		assert_true(LightChar.is_on("Fl(2) W 5s", t), "on at %.2f" % t)
	for t: float in [1.0, 3.0]:
		assert_false(LightChar.is_on("Fl(2) W 5s", t), "off at %.2f" % t)
	assert_eq(LightChar.color_of("Fl(2) W 5s"), Color("#fff6d8"))


func test_morse_a() -> void:
	for t: float in [0.25, 1.5]:
		assert_true(LightChar.is_on("Mo(A) W 8s", t), "on at %.2f" % t)
	for t: float in [0.75, 4.0]:
		assert_false(LightChar.is_on("Mo(A) W 8s", t), "off at %.2f" % t)


func test_lighthouse_one_second_in_ten() -> void:
	assert_almost_eq(_on_share("Fl W 10s", 10.0), 1.0, 0.01)
	assert_almost_eq(_on_share("Fl G 4s", 4.0), 0.5, 0.01)
	assert_almost_eq(_on_share("Fl(2) W 5s", 5.0), 1.0, 0.01)
	assert_almost_eq(_on_share("Mo(A) W 8s", 8.0), 2.0, 0.01)


func test_fixed_and_quick() -> void:
	for t: float in [0.0, 0.7, 3.3, 1234.5]:
		assert_true(LightChar.is_on("F R", t))
	assert_true(LightChar.parse("F R")["fixed"])
	assert_eq(LightChar.color_of("F G"), Color("#3aff5a"))
	assert_true(LightChar.is_on("Q W", 0.25))
	assert_false(LightChar.is_on("Q W", 0.75))


func test_reduced_flashes_fade() -> void:
	var ch: Dictionary = LightChar.parse("Fl R 4s")
	assert_almost_eq(LightChar.level_parsed(ch, 0.25, 0.2), 1.0, 1e-6)
	assert_almost_eq(LightChar.level_parsed(ch, 0.5, 0.2), 0.5, 1e-6, "half way out")
	assert_almost_eq(LightChar.level_parsed(ch, 2.0, 0.2), 0.0, 1e-6)
	assert_almost_eq(LightChar.level_parsed(ch, 3.9, 0.2), 0.25, 1e-6, "fading in before the wrap")
