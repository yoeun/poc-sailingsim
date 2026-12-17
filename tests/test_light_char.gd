extends GutTest
## Issue #91: light characteristics (LightChar), timed in sim seconds.


func _on_share(text: String, period: float) -> float:
	var on: int = 0
	var n: int = 10000
	for i: int in n:
		if LightChar.is_on(text, period * (i + 0.5) / n):
			on += 1
	return period * on / n


func test_characteristics_on_and_off_times() -> void:
	# [characteristic, times on, times off]
	for c: Array in [
		["Fl R 4s", [0.0, 0.2, 0.49], [0.5, 1.0, 2.0, 3.99]],
		["Fl(2) W 5s", [0.25, 1.75], [1.0, 3.0]],
		["Mo(A) W 8s", [0.25, 1.5], [0.75, 4.0]],
	]:
		for t: float in c[1]:
			assert_true(LightChar.is_on(c[0], t), "%s: on at %.2f" % [c[0], t])
		for t: float in c[2]:
			assert_false(LightChar.is_on(c[0], t), "%s: off at %.2f" % [c[0], t])
	assert_true(LightChar.is_on("Fl R 4s", 4.1), "Fl R 4s: the next period flashes again")
	var ch: Dictionary = LightChar.parse("Fl R 4s")
	assert_eq(ch["color"], Color("#ff3a2a"), "Fl R 4s: red")
	assert_almost_eq(float(ch["period"]), 4.0, 1e-6, "Fl R 4s: period")
	assert_false(ch["fixed"], "Fl R 4s: not fixed")
	assert_eq(LightChar.color_of("Fl(2) W 5s"), Color("#fff6d8"), "Fl(2) W 5s: white")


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
