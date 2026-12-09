extends QualityScript
## learn_fog (ticket 62): Learn's thick fog seen from the helm (first person) by day. The boat
## lies still in light wind (sails down, engine off) in a Learn World with the FogOverlay on at
## full density; a red nun lies NUN_M ahead, a little to starboard, and an AI motorboat comes
## slowly toward the boat from AI_M off the starboard bow with its lights on (restricted visibility,
## Rule 20(c)): the nun clear, the boat's hull gone in the fog, its lights still showing.
## Marker: fog.

const NUN_M: float = 120.0
const NUN_BEARING_DEG: float = 8.0
const AI_M: float = 250.0
const AI_BEARING_DEG: float = 20.0
const AI_KN: float = 1.0
const PLACE_T: float = 10.0

var _nun: Mark
var _fog: FogOverlay


func setup(parent: Node) -> void:
	Game.set_seed(sc.seed)
	Game.mode = &"learn"
	Game.pending_lesson = &""
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.set_start(0, sc.time_of_day_h)
	Seabed.depth_override = func(_p: Vector2) -> float: return OPEN_DEPTH_M
	Waves.time = 0.0
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("region_path", "")
	parent.add_child(world)
	TriangleRun.lock_weather(world, sc.weather)
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	boat = world.call("boat")
	boat.physics.pos = Vector2.ZERO
	boat.physics.heading = 0.0
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	boat.controls.cmd_furl_tap()
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.snap_visual()
	target_heading = 0.0
	boat.controls.input_enabled = false
	boat.motor.input_enabled = false
	_fog = world.get("fog") as FogOverlay
	_fog.set_active(true, true)
	var d := MarkData.new()
	d.id = &"fog_red_nun"
	d.kind = MarkData.Kind.RED_NUN
	d.label = "2"
	_nun = Mark.new().setup(d, load(MarksLayer.CONFIG_PATH) as MarksConfig, 0.0)
	world.add_child(_nun)


## At PLACE_T (the boat has settled, drifting, 2 s before the still) the nun and the AI boat
## are put relative to the boat's heading (the helm camera looks along it), so the still frames
## them right of the mast.
func _place() -> void:
	var h: float = rad_to_deg(boat.physics.heading)
	_nun.position = _v3(boat.physics.pos + _ahead(NUN_M, h + NUN_BEARING_DEG))
	var traffic: Traffic = world.get("traffic") as Traffic
	traffic.spawn_encounter(
		&"head_on_power", {"distance_m": AI_M, "angle_deg": AI_BEARING_DEG, "speed_kn": AI_KN}
	)


static func _v3(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)


func _ahead(dist: float, bearing_deg: float) -> Vector2:
	var b: float = deg_to_rad(bearing_deg)
	return Vector2(sin(b), -cos(b)) * dist


func tick(t: float) -> void:
	InputRouter.hide_help()
	var cam: Camera3D = world.get_viewport().get_camera_3d()
	var cp: Vector3 = cam.global_position if cam != null else Vector3.INF
	_nun.tick(1.0 / 60.0, t, false, cp, false)
	if t >= PLACE_T and not has_mark("placed"):
		_place()
		mark("placed")
	if _fog.is_full() and not has_mark("fog"):
		mark("fog")
	drive()
