class_name CloseLod
extends RefCounted
## Close-up level of detail (ticket 33): within RANGE_M of the active camera (always in first
## person) the boat draws its cockpit detail and the close-up sails.

const RANGE_M: float = 15.0


## True when the viewport's current camera is within RANGE_M of the node.
static func is_close(node: Node3D) -> bool:
	if node == null or not node.is_inside_tree():
		return false
	var cam: Camera3D = node.get_viewport().get_camera_3d()
	if cam == null:
		return false
	return cam.global_position.distance_to(node.global_position) < RANGE_M
