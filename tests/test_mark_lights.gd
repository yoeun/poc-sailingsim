extends GutTest
## Issue #12: at night every lit mark of both regions makes its lamp (lens and glow) and shows
## it in the "on" parts of its characteristic; the clear-weather haze does not swallow a lamp
## inside its range.

const NM: float = 1852.0

var _clock: Dictionary


func before_each() -> void:
	_clock = Clock.to_dict()


func after_each() -> void:
	Clock.from_dict(_clock)
	RegionLoader.clear()


func _layer(r: RegionData) -> MarksLayer:
	var layer := MarksLayer.new()
	add_child_autofree(layer)
	layer.setup(r, func(_p: Vector2) -> float: return 1.0)
	layer.set_process(false)  # the test ticks the marks itself
	return layer


func test_every_lit_mark_makes_its_light_at_night() -> void:
	var ids: Array[StringName] = RegionIndex.main().ids()  # every region (both today)
	assert_gt(ids.size(), 1)
	for id: StringName in ids:
		var r: RegionData = RegionLoader.load_region(RegionIndex.path_for(id))
		assert_not_null(r, String(id))
		var layer: MarksLayer = _layer(r)
		var lit: Array[Mark] = []
		for m: Mark in layer.marks:
			if m.data.light != "":
				lit.append(m)
		assert_gt(lit.size(), 4, "%s has lit marks" % id)
		var far := Vector3(1.0e7, 0.0, 1.0e7)  # no bobbing: only the lamps are under test
		var seen: Dictionary = {}  # mark id -> true once its glow showed
		for m: Mark in lit:
			# The first "on" moment of its characteristic (every period is at most 20 s).
			for i: int in 400:
				var t: float = 1000.0 + i * 0.05
				if LightChar.is_on(m.data.light, t + m.phase_s):
					m.tick(0.05, t, true, far, false)
					var glow := m.get_node_or_null(^"Glow") as MeshInstance3D
					if glow != null and glow.visible and m.light_on:
						seen[m.data.id] = true
					break
		for m: Mark in lit:
			var where: String = "%s %s (%s)" % [id, m.data.id, m.data.light]
			assert_gt(m.lit_range_m, 0.0, where + ": has a range")
			assert_not_null(m.get_node_or_null(^"Lens"), where + ": lens")
			assert_not_null(m.get_node_or_null(^"Glow"), where + ": glow")
			assert_true(seen.has(m.data.id), where + ": shows at night")
		RegionLoader.clear()


func test_clear_haze_keeps_lamps_bright_in_range() -> void:
	var sunny := load("res://data/weather/sunny.tres") as Resource
	var density: float = float(sunny.get("fog_density")) * Weather.LIGHT_FOG_SHARE
	# A buoy across Port Calder's approaches (1.3 km) and an AI boat 250 m off.
	assert_gt(exp(-density * 1300.0), 0.5, "a buoy 1.3 km off keeps half its light")
	assert_gt(exp(-density * 250.0), 0.85, "a boat 250 m off nearly all of it")
	var rain := load("res://data/weather/rain.tres") as Resource
	var wet: float = float(rain.get("fog_density")) * Weather.LIGHT_FOG_SHARE
	assert_lt(exp(-wet * 3.0 * NM), 0.01, "rain still swallows a buoy at its 3 nm range")
