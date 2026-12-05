extends GutTest
## Ticket 12: the 12 kn triangle condition for one lap inside GUT (the full four-condition run
## with the save/load check is tests/triangle.tscn -- --ci).

const SCENARIO: String = "res://tests/quality/scenarios/triangle_12.tres"


func test_triangle_12_one_lap() -> void:
	var run := TriangleRun.new(load(SCENARIO) as Scenario, 1)
	run.save_load = false
	run.write_files = false
	var ok: bool = run.run(self)
	gut.p(run.summary_line())
	assert_true(ok, "no fail rule: %s" % ", ".join(run.failures))
	assert_eq(int(run.result["grounding_events"]), 0, "no Events.grounded (ticket 19)")
	var laps: Array = run.result["lap_times_s"]
	assert_eq(laps.size(), 1, "one lap finished")
	if laps.size() == 1:
		assert_lt(float(laps[0]), 1.5 * float(run.result["polar_lap_s"]), "within 1.5 x polar")
