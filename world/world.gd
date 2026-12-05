extends Node3D
## Play scene. Later tickets add the boat, camera rig and HUD.

@onready var _ocean: Node3D = $Ocean
@onready var _camera: Camera3D = $Camera3D


func _ready() -> void:
	# Temporary camera until ticket 09's camera rig.
	_camera.look_at(Vector3.ZERO)
	_ocean.set("follow_target", _camera)
