extends Node3D
## Play scene. Owns the simulation step (sim_step: clock, waves, wind, boat systems, physics in
## a fixed order), holds the player boat and its grounding contact, the chase camera rig, the
## HUD, the birds, the pause menu and the weather (ticket 13), and loads the region (ticket 54):
## islands, sea floor, depth and shelter maps.

const KN: float = 0.514444
const START_WIND_FROM_DEG: float = 75.0  # open water (no region): tropical prevailing wind
const START_WIND_KN: float = 11.0
const START_GUSTINESS: float = 0.6  # sunny
const DEBUG_SPEED_STEP_MPS: float = 1.0
const DEBUG_DIR_STEP_DEG: float = 10.0
const DEBUG_SEABED_DEPTH_M: float = 6.0  # F9: test anchorage, 6 m of sand everywhere
const MAX_DELTA: float = 0.1  # a long frame never advances the simulation more than this
## Debug panels (ticket 67), loaded by path so release builds can leave ui/debug/ out.
const DEBUG_ROOT_SCENE := "res://ui/debug/debug_root.tscn"

## The region to sail in; empty = open water with no islands (headless course tests).
@export_file("*.tres") var region_path: String = RegionLoader.DEFAULT_PATH

var region: RegionData  # null in open water
var islands: Array[Island] = []
var seabed_mesh: SeabedMesh
var grounding: Grounding  # the boat's ground contact; runs inside physics.step (ticket 19)
var weather: Weather  # ticket 13; also Weather.main
var debug_root: CanvasLayer  # F2-F5 panels (ticket 67); null unless Game.debug_build
var sim_step_usec: int = 0  # wall-clock time of the last sim_step in play (F3 overlay only)
var physics_ticks: int = 0  # sim_step calls from _physics_process so far (F3 overlay)

@onready var _ocean: Node3D = $Ocean
@onready var _rig: CameraRig = $CameraRig
@onready var _boat: PlayerBoat = $PlayerBoat
@onready var _hud: Hud = $Hud
@onready var _birds: Birds = $Birds
@onready var _pause_menu: PauseMenu = $PauseMenu


func _ready() -> void:
	var from_deg: float = START_WIND_FROM_DEG
	Waves.reset_phase()
	_load_region()
	grounding = Grounding.new(_boat.physics, load(Grounding.CONFIG_PATH) as GroundingConfig)
	if region != null:
		from_deg = region.prevailing_from_deg
	Wind.main = Wind.new(
		Game.rng_seed(Game.RNG_WIND), deg_to_rad(from_deg), START_WIND_KN * KN, START_GUSTINESS
	)
	_add_weather()
	_rig.target = _boat
	_ocean.set("follow_target", _rig.look_target)
	_hud.boat = _boat
	_hud.rig = _rig
	_pause_menu.autopilot = _boat.autopilot
	_birds.boat = _boat
	_birds.stormy_source = func() -> bool: return weather.is_stormy()
	_birds.setup(islands)
	if Game.debug_build:
		_add_debug_root()


func _exit_tree() -> void:
	if region != null:
		RegionLoader.clear()  # the next World (or test) starts from a clean Seabed


## The weather starts sunny (the wind above) and plans the next game day from the seed. The
## World's Environment is copied first: the scene's sub-resource is shared by every instance.
func _add_weather() -> void:
	weather = Weather.new()
	add_child(weather)
	weather.setup(Game.rng_seed(Game.RNG_WEATHER), region)
	var we: WorldEnvironment = $WorldEnvironment
	we.environment = we.environment.duplicate() as Environment
	weather.attach(we.environment, $Sun as DirectionalLight3D)


## Region maps, islands, the sea floor and the boat's start (open water when region_path is "").
func _load_region() -> void:
	if region_path == "":
		RegionLoader.clear()
		return
	var t0: int = Time.get_ticks_msec()  # load time print only
	region = RegionLoader.load_region(region_path)
	if region == null:
		return
	var root := Node3D.new()
	root.name = "Islands"
	add_child(root)
	islands = RegionLoader.build_islands(root, region)
	_ocean.call("set_region_maps", RegionLoader.ocean_params())
	seabed_mesh = SeabedMesh.new()
	seabed_mesh.name = "SeabedMesh"
	add_child(seabed_mesh)
	seabed_mesh.build_async()
	_boat.physics.pos = region.start_position
	_boat.physics.heading = deg_to_rad(region.start_heading_deg)
	_boat.snap_visual()
	print("Region %s loaded in %d ms" % [region.id, Time.get_ticks_msec() - t0])


func _physics_process(delta: float) -> void:
	var t0: int = Time.get_ticks_usec()  # timing for the F3 overlay only
	sim_step(minf(delta, MAX_DELTA))
	sim_step_usec = Time.get_ticks_usec() - t0
	physics_ticks += 1


## One simulation tick (1/60 s in play). The only place the simulation advances, so a headless
## run (tests/helpers/sim_runner.gd) is the same simulation as play.
func sim_step(dt: float) -> void:
	if Clock.paused:
		return
	Clock.advance(dt)
	weather.tick(dt)
	Waves.time = Clock.sim_time
	Wind.main.step(dt)
	var sf: Vector2 = Wind.main.speed_from_at(_boat.physics.pos)
	Waves.phase_anchor = _boat.physics.pos
	Waves.update_sea_state(dt, sf.x, sf.y)
	_boat.sim_step(dt)


func boat() -> PlayerBoat:
	return _boat


func get_weather() -> Weather:
	return weather


func hud() -> Hud:
	return _hud


func pause_menu() -> PauseMenu:
	return _pause_menu


func _add_debug_root() -> void:
	var ps := load(DEBUG_ROOT_SCENE) as PackedScene
	if ps == null:
		return
	debug_root = ps.instantiate() as CanvasLayer
	debug_root.set("world", self)
	add_child(debug_root)


func _unhandled_key_input(event: InputEvent) -> void:
	if not Game.debug_build:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var w: Wind = Wind.main
	var speed: float = w.base_speed
	var from: float = w.base_from
	match key.keycode:
		KEY_BRACKETLEFT:
			speed = maxf(0.0, speed - DEBUG_SPEED_STEP_MPS)
		KEY_BRACKETRIGHT:
			speed += DEBUG_SPEED_STEP_MPS
		KEY_COMMA:
			from -= deg_to_rad(DEBUG_DIR_STEP_DEG)
		KEY_PERIOD:
			from += deg_to_rad(DEBUG_DIR_STEP_DEG)
		KEY_F9:
			set_test_seabed(not Seabed.depth_override.is_valid())
			get_viewport().set_input_as_handled()
			return
		KEY_K:
			weather.cycle_kind()
			get_viewport().set_input_as_handled()
			return
		_:
			return
	w.set_now(from, speed, w.gustiness)
	get_viewport().set_input_as_handled()


## Debug (F9, F2 menu): a flat 6 m sand bottom everywhere when on (try the anchor anywhere);
## off clears the override and the region's Seabed applies again.
func set_test_seabed(on: bool) -> void:
	if not on:
		Seabed.depth_override = Callable()
		Seabed.bottom_override = Callable()
		print("Debug seabed off")
		return
	Seabed.depth_override = func(_p: Vector2) -> float: return DEBUG_SEABED_DEPTH_M
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	print("Debug seabed: %.0f m of sand" % DEBUG_SEABED_DEPTH_M)
