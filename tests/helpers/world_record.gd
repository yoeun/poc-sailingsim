class_name WorldRecord
extends RefCounted
## Issue #18: a short, fixed World run that is recorded as exact numbers, so a later commit can
## prove a region's boat run is bit for bit what an earlier commit made (the ice must not touch a
## World without it). The same file runs on any commit that has the World's _inner_step: the
## recording in tests/reference/world_record.json was made at e11a579 (before the ice) by
## tools/world_record.gd and tests compare a fresh run with it.

const WORLD_SCENE: String = "res://world/world.tscn"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const STEPS: int = 1200
const EVERY: int = 120
const AHEAD_M: float = 2500.0


## Samples (hex of the boat's doubles every EVERY inner steps) of a run in region `id`: 12 kn from
## 315 degrees, sunny, 10:00 on day 1, the AI fleet on the water, auto-sail toward a point
## AHEAD_M along the start heading. host: the node the World is added under (freed after).
static func run(host: Node, id: StringName) -> PackedStringArray:
	reset_sea()
	Game.set_seed("1234")
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.set_start(1, 10.0)
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", RegionIndex.path_for(id))
	w.set("ai_traffic", true)
	host.add_child(w)
	w.set_physics_process(false)
	TriangleRun.lock_weather(w, &"sunny")
	Wind.main.set_now(deg_to_rad(315.0), 12.0 * KN, 0.0)
	var boat: PlayerBoat = w.call("boat")
	var ap: Autopilot = boat.autopilot
	var p: BoatPhysics = boat.physics
	var fwd := Vector2(sin(p.heading), -cos(p.heading))
	ap.set_destination(p.pos + fwd * AHEAD_M, &"point")
	if not ap.enabled:
		ap.toggle()
	var out := PackedStringArray()
	for i: int in STEPS:
		w.call("_inner_step", DT)
		if (i + 1) % EVERY == 0:
			out.append(sample(p))
	host.remove_child(w)
	w.free()
	RegionLoader.clear()
	return out


## The sea as a fresh process has it: a World smooths its sea state from what the last World left
## (a lesson sets the sea_scale and direction), so a run in a long test process starts here.
static func reset_sea() -> void:
	Waves._backend = null
	Waves._backend_name = &""
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0.0, 1.0)
	Waves.time = 0.0
	Waves.tide_m = 0.0
	Waves.shelter_fn = Callable()
	Waves.current_fn = Callable()
	Waves.reset_phase()


static func sample(p: BoatPhysics) -> String:
	var a := PackedFloat64Array([p.pos.x, p.pos.y, p.heading, p.u, p.v, p.heel, p.sog])
	a.append(Clock.sim_time)
	a.append(Waves.height(p.pos))
	return a.to_byte_array().hex_encode()
