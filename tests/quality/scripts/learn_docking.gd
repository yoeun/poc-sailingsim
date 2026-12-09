class_name LearnDockingScript
extends QualityScript
## Learn manual docking stills (ticket 58): a Learn World in the default region (no lesson), the
## boat secured by hand in Port Calder's visitor slip (learn_secured_slip: it eases to the fender
## gap and the fenders and lines come out) or moored to a Blue Lagoon ball by its pennant
## (learn_mooring: it lies head to wind on the 8 m line). Sails down, engine off. Marker: held
## (the boat has lain there SETTLE_S).

const SLIP_DOCK: StringName = &"port_calder_visitor"
const SLIP_INDEX: int = 1
const SETTLE_S: float = 20.0

var moor: bool = false
var md: ManualDocking


func setup(parent: Node) -> void:
	Game.set_seed(sc.seed)
	Game.mode = &"learn"
	Game.pending_lesson = &""
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.set_start(0, sc.time_of_day_h)
	Waves.time = 0.0
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	parent.add_child(world)
	TriangleRun.lock_weather(world, sc.weather)
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	boat = world.call("boat")
	md = world.get("manual_docking") as ManualDocking
	boat.controls.cmd_lower_main(50.0)
	boat.controls.cmd_furl_all()
	boat.physics.jib_furl = 0.0
	boat.physics.main_hoist = 0.0
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.controls.input_enabled = false
	boat.motor.input_enabled = false
	if moor:
		for m: MarkData in md.balls:
			if String(m.id).begins_with("blue_lagoon_mooring_"):
				md.place_at_berth(m.id)
				break
		teleport(boat.physics.pos, boat.physics.heading)
		return
	for d: DockData in md.docks:
		if d.id == SLIP_DOCK:
			var b: Transform3D = d.berths[SLIP_INDEX]
			teleport(Vector2(b.origin.x, b.origin.z), DockPath.berth_heading(b))
	md.secure()  # as the player's hold A: the ease to the fender gap, then fenders and lines


func tick(t: float) -> void:
	InputRouter.hide_help()
	if t >= SETTLE_S and not has_mark("held"):
		mark("held")
