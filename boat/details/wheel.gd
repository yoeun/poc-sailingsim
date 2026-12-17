class_name Wheel
extends Node3D
## Steering wheel on a pedestal at the aft end of the cockpit: it turns RATIO times the rudder
## angle (clockwise, seen from the helm behind it, for a positive rudder that turns the bow to
## starboard). Child of PlayerBoat (boat local: starboard +X, up +Y, forward -Z). #110:
## the pedestal stands at its boat type's pedestal_z. Issue #7: a boat type with steering
## &"tiller" gets a tiller on the rudder head at pedestal_z instead: a wooden arm reaching
## forward that swings to starboard for a positive rudder (the blade's trailing edge goes to
## port and the bow turns to starboard); wheel_angle() is then its angle about the vertical.

const RATIO: float = 3.0
const HUB_ABOVE_SOLE: float = 0.5  # #6: the sole is the cockpit well's floor
const RIM_TUBE: float = 0.025
const SPOKES: int = 6
const STEEL := Color(0.78, 0.79, 0.8)
const BLACK := Color(0.12, 0.12, 0.13)
const TILLER_ABOVE_DECK: float = 0.3  # the tiller arm's height over the deck
const TILLER_WOOD := Color(0.55, 0.38, 0.2)

var _wheel: Node3D  # the (first) wheel or the tiller
var _wheels: Array[Node3D] = []


## The cockpit sole and the wheel hub above the waterline, metres.
static func sole_y(t: BoatType) -> float:
	return HullMesh.sole_y(t)


static func hub_y(t: BoatType) -> float:
	return sole_y(t) + HUB_ABOVE_SOLE


func _ready() -> void:
	var t: BoatType = BoatTypes.of(self)
	if t.steering == &"tiller":
		_build_tiller(t)
		return
	for x: float in wheel_xs(t):
		_build_wheel(t, x)


## #6: the wheels' x (one on the centreline, or twin wheels at -wheel_x and +wheel_x).
static func wheel_xs(t: BoatType) -> Array[float]:
	if t.wheel_x > 0.0:
		return [-t.wheel_x, t.wheel_x]
	return [0.0]


func _build_wheel(t: BoatType, x: float) -> void:
	var hub_at: float = hub_y(t)
	var sole: float = sole_y(t)
	var r: float = t.wheel_r_m
	var ped := BoxMesh.new()
	ped.size = Vector3(0.14, hub_at - sole, 0.14)
	add_child(HullMesh.flat(ped, BLACK, Vector3(x, (hub_at + sole) * 0.5, t.pedestal_z - 0.1)))
	var w := Node3D.new()
	w.name = "Wheel" if _wheels.is_empty() else "Wheel%d" % (_wheels.size() + 1)
	w.position = Vector3(x, hub_at, t.pedestal_z + 0.06)  # aft of the pedestal
	add_child(w)
	_wheels.append(w)
	if _wheel == null:
		_wheel = w
	var rim := TorusMesh.new()
	rim.inner_radius = r - RIM_TUBE
	rim.outer_radius = r + RIM_TUBE
	rim.rings = 16
	rim.ring_segments = 4
	var rim_mi: MeshInstance3D = HullMesh.flat(rim, STEEL, Vector3.ZERO)
	rim_mi.rotation.x = PI * 0.5  # torus lies in XZ; stand it up facing the helm
	w.add_child(rim_mi)
	for i in SPOKES:
		var spoke := BoxMesh.new()
		spoke.size = Vector3(0.025, r, 0.025)
		var holder := Node3D.new()
		holder.rotation.z = TAU * float(i) / SPOKES
		holder.add_child(HullMesh.flat(spoke, STEEL, Vector3(0.0, r * 0.5, 0.0)))
		w.add_child(holder)
	var hub := BoxMesh.new()
	hub.size = Vector3(0.09, 0.09, 0.08)
	w.add_child(HullMesh.flat(hub, BLACK, Vector3.ZERO))


func _build_tiller(t: BoatType) -> void:
	var y: float = t.deck_y + TILLER_ABOVE_DECK
	var base: float = HullMesh.deck_height_at(t, t.pedestal_z)  # #6: aft of the well, on deck
	var head := BoxMesh.new()  # the rudder head the tiller fits over
	head.size = Vector3(0.08, y - base, 0.08)
	add_child(HullMesh.flat(head, BLACK, Vector3(0.0, (y + base) * 0.5, t.pedestal_z)))
	_wheel = Node3D.new()
	_wheel.name = "Tiller"
	_wheel.position = Vector3(0.0, y, t.pedestal_z)
	add_child(_wheel)
	var arm := BoxMesh.new()
	arm.size = Vector3(0.045, 0.045, t.tiller_length_m)
	_wheel.add_child(HullMesh.flat(arm, TILLER_WOOD, Vector3(0.0, 0.0, -t.tiller_length_m * 0.5)))
	var grip := BoxMesh.new()  # the tiller extension's hand grip at the forward end
	grip.size = Vector3(0.05, 0.05, 0.22)
	_wheel.add_child(HullMesh.flat(grip, BLACK, Vector3(0.0, 0.0, -t.tiller_length_m + 0.02)))


## Wheel angle (rad, about the boat's longitudinal axis) for a rudder angle.
static func angle_for(rudder: float) -> float:
	return -rudder * RATIO


## Tiller angle (rad, about the vertical) for a rudder angle: the tiller points forward (-Z), so
## swinging it to starboard (+X) is a negative rotation.
static func tiller_angle_for(rudder: float) -> float:
	return -rudder


func set_rudder(rudder: float) -> void:
	if _wheel.name == &"Tiller":
		_wheel.rotation.y = tiller_angle_for(rudder)
	else:
		for w: Node3D in _wheels:
			w.rotation.z = angle_for(rudder)


func wheel_angle() -> float:
	return _wheel.rotation.y if _wheel.name == &"Tiller" else _wheel.rotation.z
