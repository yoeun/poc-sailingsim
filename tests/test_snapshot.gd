extends GutTest
## SimSnapshot (ticket 12): capture -> restore -> capture is identical, and a run split by a
## snapshot into a fresh World continues exactly like the unbroken run.

const SCENARIO: String = "res://tests/quality/scenarios/triangle_12.tres"

var _sc: Scenario
var _marks: Array[Vector2] = []
var _worlds: Array[Node] = []


func before_all() -> void:
	_sc = load(SCENARIO) as Scenario
	_marks = TriangleRun.new(_sc).marks()


func after_each() -> void:
	for w: Node in _worlds:
		if is_instance_valid(w):
			remove_child(w)
			w.free()
	_worlds.clear()
	Seabed.depth_override = Callable()


func _world() -> Node:
	var w: Node = TriangleRun.setup_world(self, _sc, _marks)
	_worlds.append(w)
	return w


func _pos(w: Node) -> Vector2:
	var b: PlayerBoat = w.call("boat")
	return b.physics.pos


func test_capture_restore_capture_is_identical() -> void:
	var w: Node = _world()
	SimRunner.new(w).run_for(30.0)
	var a: Dictionary = SimSnapshot.capture(w)
	SimSnapshot.restore(w, a)
	var b: Dictionary = SimSnapshot.capture(w)
	assert_eq(str(b), str(a), "capture after restore matches")
	assert_true(a == b, "dictionaries equal")


func test_split_run_matches_unbroken_run() -> void:
	var w1: Node = _world()
	SimRunner.new(w1).run_for(120.0)
	var unbroken: Vector2 = _pos(w1)
	var heading: float = (w1.call("boat") as PlayerBoat).physics.heading
	remove_child(w1)
	w1.free()
	var w2: Node = _world()
	SimRunner.new(w2).run_for(60.0)
	var snap: Dictionary = SimSnapshot.capture(w2)
	remove_child(w2)
	w2.free()
	var w3: Node = _world()
	SimSnapshot.restore(w3, snap)
	SimRunner.new(w3).run_for(60.0)
	var split: Vector2 = _pos(w3)
	assert_gt(unbroken.length(), 50.0, "the boat moved")
	assert_lt(split.distance_to(unbroken), 1e-6, "split run ends where the unbroken run did")
	assert_almost_eq((w3.call("boat") as PlayerBoat).physics.heading, heading, 1e-9)
