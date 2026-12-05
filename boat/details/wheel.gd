class_name Wheel
extends Node3D
## Steering wheel on a pedestal at the aft end of the cockpit: it turns RATIO times the rudder
## angle (clockwise, seen from the helm behind it, for a positive rudder that turns the bow to
## starboard). Child of PlayerBoat (boat local: starboard +X, up +Y, forward -Z).

const RATIO: float = 3.0
const PEDESTAL_Z: float = 3.3
const SOLE_Y: float = HullMesh.DECK_Y + 0.06
const HUB_Y: float = HullMesh.DECK_Y + 0.6
const RIM_R: float = 0.42
const RIM_TUBE: float = 0.025
const SPOKES: int = 6
const STEEL := Color(0.78, 0.79, 0.8)
const BLACK := Color(0.12, 0.12, 0.13)

var _wheel: Node3D


func _ready() -> void:
	var ped := BoxMesh.new()
	ped.size = Vector3(0.14, HUB_Y - SOLE_Y, 0.14)
	add_child(HullMesh.flat(ped, BLACK, Vector3(0.0, (HUB_Y + SOLE_Y) * 0.5, PEDESTAL_Z - 0.1)))
	_wheel = Node3D.new()
	_wheel.name = "Wheel"
	_wheel.position = Vector3(0.0, HUB_Y, PEDESTAL_Z + 0.06)  # aft of the pedestal
	add_child(_wheel)
	var rim := TorusMesh.new()
	rim.inner_radius = RIM_R - RIM_TUBE
	rim.outer_radius = RIM_R + RIM_TUBE
	rim.rings = 16
	rim.ring_segments = 4
	var rim_mi: MeshInstance3D = HullMesh.flat(rim, STEEL, Vector3.ZERO)
	rim_mi.rotation.x = PI * 0.5  # torus lies in XZ; stand it up facing the helm
	_wheel.add_child(rim_mi)
	for i in SPOKES:
		var spoke := BoxMesh.new()
		spoke.size = Vector3(0.025, RIM_R, 0.025)
		var holder := Node3D.new()
		holder.rotation.z = TAU * float(i) / SPOKES
		holder.add_child(HullMesh.flat(spoke, STEEL, Vector3(0.0, RIM_R * 0.5, 0.0)))
		_wheel.add_child(holder)
	var hub := BoxMesh.new()
	hub.size = Vector3(0.09, 0.09, 0.08)
	_wheel.add_child(HullMesh.flat(hub, BLACK, Vector3.ZERO))


## Wheel angle (rad, about the boat's longitudinal axis) for a rudder angle.
static func angle_for(rudder: float) -> float:
	return -rudder * RATIO


func set_rudder(rudder: float) -> void:
	_wheel.rotation.z = angle_for(rudder)


func wheel_angle() -> float:
	return _wheel.rotation.z
