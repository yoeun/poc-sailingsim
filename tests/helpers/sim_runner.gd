class_name SimRunner
extends RefCounted
## Steps a World headless as fast as the CPU allows: world.sim_step(dt) in a loop, never waiting
## for frames and never touching Engine.time_scale. The boat physics still sub-steps at its own
## rate inside sim_step, so this is the same simulation as play.

const DT: float = 1.0 / 60.0

var world: Node
var ticks: int = 0


## scene_root: a World instance already added to the tree.
func _init(scene_root: Node) -> void:
	world = scene_root


func run_for(seconds: float, dt: float = DT, on_tick: Callable = Callable()) -> void:
	var n: int = roundi(seconds / dt)
	for i in n:
		_step(dt)
		if on_tick.is_valid():
			on_tick.call()


## Steps until cond returns true (checked after every tick); false when max_seconds ran out.
func run_until(cond: Callable, max_seconds: float) -> bool:
	var n: int = roundi(max_seconds / DT)
	for i in n:
		_step(DT)
		if bool(cond.call()):
			return true
	return false


func _step(dt: float) -> void:
	world.call("sim_step", dt)
	ticks += 1
