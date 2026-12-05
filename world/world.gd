extends Node3D
## Play scene. Owns and steps the wind, holds the player boat. Later tickets add the camera rig
## and HUD.

const KN: float = 0.514444
const START_WIND_FROM_DEG: float = 75.0  # tropical prevailing wind
const START_WIND_KN: float = 11.0
const START_GUSTINESS: float = 0.6  # sunny
const DEBUG_SPEED_STEP_MPS: float = 1.0
const DEBUG_DIR_STEP_DEG: float = 10.0
const TEMP_CAMERA_OFFSET := Vector3(0.0, 12.0, 30.0)

@onready var _ocean: Node3D = $Ocean
@onready var _camera: Camera3D = $Camera3D
@onready var _boat: PlayerBoat = $PlayerBoat


func _ready() -> void:
	# After Ocean (-100), before the boat.
	process_physics_priority = -90
	process_priority = 10  # camera follows the boat after it is placed
	Wind.main = Wind.new(
		Game.rng_seed(Game.RNG_WIND),
		deg_to_rad(START_WIND_FROM_DEG),
		START_WIND_KN * KN,
		START_GUSTINESS
	)
	# Temporary camera until ticket 09's camera rig.
	_camera.look_at(Vector3.ZERO)
	_ocean.set("follow_target", _camera)


func _process(_delta: float) -> void:
	# Temporary chase until ticket 09: a fixed offset from the boat, looking at it.
	var target: Vector3 = _boat.position
	_camera.position = target + TEMP_CAMERA_OFFSET
	_camera.look_at(target + Vector3(0.0, 2.0, 0.0))


func _physics_process(delta: float) -> void:
	if Clock.paused:
		return
	Wind.main.step(delta)
	var follow: Vector3 = _camera.global_position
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
		_:
			return
	w.set_now(from, speed, w.gustiness)
	get_viewport().set_input_as_handled()
