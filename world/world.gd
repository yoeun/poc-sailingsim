extends Node3D
## Play scene. Owns and steps the wind, holds the player boat, the chase camera rig and the HUD.

const KN: float = 0.514444
const START_WIND_FROM_DEG: float = 75.0  # tropical prevailing wind
const START_WIND_KN: float = 11.0
const START_GUSTINESS: float = 0.6  # sunny
const DEBUG_SPEED_STEP_MPS: float = 1.0
const DEBUG_DIR_STEP_DEG: float = 10.0
const DEBUG_SEABED_DEPTH_M: float = 6.0  # F9: test anchorage, 6 m of sand everywhere

@onready var _ocean: Node3D = $Ocean
@onready var _rig: CameraRig = $CameraRig
@onready var _boat: PlayerBoat = $PlayerBoat
@onready var _hud: Hud = $Hud


func _ready() -> void:
	# After Ocean (-100), before the boat.
	process_physics_priority = -90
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


func _physics_process(delta: float) -> void:
	if Clock.paused:
		return
	Wind.main.step(delta)
	var follow: Vector3 = _rig.look_point()
	var sf: Vector2 = Wind.main.speed_from_at(Vector2(follow.x, follow.z))
	Waves.update_sea_state(delta, sf.x, sf.y)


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
