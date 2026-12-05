extends Node3D
## Play scene. Owns the simulation step (sim_step: clock, waves, wind, boat systems, physics in
## a fixed order), holds the player boat, the chase camera rig, the HUD, the birds and the pause
## menu.

const KN: float = 0.514444
const START_WIND_FROM_DEG: float = 75.0  # tropical prevailing wind
const START_WIND_KN: float = 11.0
const START_GUSTINESS: float = 0.6  # sunny
const DEBUG_SPEED_STEP_MPS: float = 1.0
const DEBUG_DIR_STEP_DEG: float = 10.0
const DEBUG_SEABED_DEPTH_M: float = 6.0  # F9: test anchorage, 6 m of sand everywhere
const MAX_DELTA: float = 0.1  # a long frame never advances the simulation more than this

@onready var _ocean: Node3D = $Ocean
@onready var _rig: CameraRig = $CameraRig
@onready var _boat: PlayerBoat = $PlayerBoat
@onready var _hud: Hud = $Hud
@onready var _birds: Birds = $Birds
@onready var _pause_menu: PauseMenu = $PauseMenu


func _ready() -> void:
	Wind.main = Wind.new(
		Game.rng_seed(Game.RNG_WIND),
		deg_to_rad(START_WIND_FROM_DEG),
		START_WIND_KN * KN,
		START_GUSTINESS
	)
	_rig.target = _boat
	_ocean.set("follow_target", _rig.look_target)
	_hud.boat = _boat
	_hud.rig = _rig
	_pause_menu.autopilot = _boat.autopilot
	_birds.boat = _boat  # islands come from the region (ticket 54): _birds.setup(islands)


func _physics_process(delta: float) -> void:
	sim_step(minf(delta, MAX_DELTA))


## One simulation tick (1/60 s in play). The only place the simulation advances, so a headless
## run (tests/helpers/sim_runner.gd) is the same simulation as play.
func sim_step(dt: float) -> void:
	if Clock.paused:
		return
	Clock.advance(dt)
	Waves.time = Clock.sim_time
	Wind.main.step(dt)
	var sf: Vector2 = Wind.main.speed_from_at(_boat.physics.pos)
	Waves.update_sea_state(dt, sf.x, sf.y)
	_boat.sim_step(dt)


func boat() -> PlayerBoat:
	return _boat


func _unhandled_key_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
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
			_toggle_test_seabed()
			get_viewport().set_input_as_handled()
			return
		_:
			return
	w.set_now(from, speed, w.gustiness)
	get_viewport().set_input_as_handled()


## Debug: toggles a flat 6 m sand bottom everywhere (for trying the anchor before real
## region data exists, ticket 54).
func _toggle_test_seabed() -> void:
	if Seabed.depth_override.is_valid():
		Seabed.depth_override = Callable()
		Seabed.bottom_override = Callable()
		print("Debug seabed off")
		return
	Seabed.depth_override = func(_p: Vector2) -> float: return DEBUG_SEABED_DEPTH_M
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	print("Debug seabed: %.0f m of sand" % DEBUG_SEABED_DEPTH_M)
