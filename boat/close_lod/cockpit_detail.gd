class_name CockpitDetail
extends Node3D
## Close-up cockpit (ticket 33): seats, coamings, sheet winches and a pedestal compass whose
## card shows the heading under a lubber line. Shown only within CloseLod.RANGE_M of the
## camera; the wheel itself (boat/details/wheel.gd, 3x the rudder) is always drawn. Child of
## PlayerBoat (boat local: starboard +X, up +Y, forward -Z); reads the parent's `heading`.

const TEAK := HullMesh.TEAK
const GELCOAT := HullMesh.DECK
const WINCH_METAL := Color(0.72, 0.73, 0.75)
const BLACK := Color(0.1, 0.1, 0.11)
const CARD := Color(0.95, 0.93, 0.86)
const NORTH := Color(0.85, 0.15, 0.1)
const COCKPIT_Z := Vector2(1.6, 3.9)  # fore and aft ends of the cockpit
const SEAT_X: float = 1.0
const SEAT_W: float = 0.42
const SEAT_TOP: float = HullMesh.DECK_Y + 0.42
const COAMING_X: float = 1.3
const COAMING_TOP: float = HullMesh.DECK_Y + 0.62
const WINCH_Z: float = 1.8  # SailRig.WINCH, boat frame x -1.8
const COMPASS_Y: float = Wheel.HUB_Y + 0.2
const COMPASS_Z: float = Wheel.PEDESTAL_Z - 0.1
const COMPASS_R: float = 0.11

## null = follow CloseLod.is_close, true / false = forced (tests).
var close_override: Variant = null

var _card: Node3D


func _ready() -> void:
	var length: float = COCKPIT_Z.y - COCKPIT_Z.x
	var mid_z: float = (COCKPIT_Z.x + COCKPIT_Z.y) * 0.5
	for s: float in [-1.0, 1.0]:
		var seat := BoxMesh.new()
		seat.size = Vector3(SEAT_W, SEAT_TOP - HullMesh.DECK_Y, length)
		add_child(
			HullMesh.flat(
				seat, TEAK, Vector3(s * SEAT_X, (SEAT_TOP + HullMesh.DECK_Y) * 0.5, mid_z)
			)
		)
		var coaming := BoxMesh.new()
		coaming.size = Vector3(0.05, COAMING_TOP - HullMesh.DECK_Y, length + 0.4)
		add_child(
			HullMesh.flat(
				coaming,
				GELCOAT,
				Vector3(s * COAMING_X, (COAMING_TOP + HullMesh.DECK_Y) * 0.5, mid_z - 0.2)
			)
		)
		add_child(_winch(Vector3(s * (COAMING_X + 0.1), COAMING_TOP, WINCH_Z)))
		add_child(_winch(Vector3(s * (COAMING_X + 0.05), COAMING_TOP, COCKPIT_Z.x - 0.1)))
	_add_compass()


func _winch(base: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = base
	var drum := CylinderMesh.new()
	drum.top_radius = 0.07
	drum.bottom_radius = 0.09
	drum.height = 0.16
	drum.radial_segments = 10
	drum.rings = 1
	n.add_child(HullMesh.flat(drum, WINCH_METAL, Vector3(0.0, 0.08, 0.0)))
	var top := CylinderMesh.new()
	top.top_radius = 0.04
	top.bottom_radius = 0.07
	top.height = 0.05
	top.radial_segments = 10
	top.rings = 1
	n.add_child(HullMesh.flat(top, BLACK, Vector3(0.0, 0.185, 0.0)))
	return n


func _add_compass() -> void:
	var c := Node3D.new()
	c.name = "Compass"
	c.position = Vector3(0.0, COMPASS_Y, COMPASS_Z)
	add_child(c)
	var post := BoxMesh.new()
	post.size = Vector3(0.12, COMPASS_Y - Wheel.HUB_Y, 0.12)
	c.add_child(HullMesh.flat(post, BLACK, Vector3(0.0, -(COMPASS_Y - Wheel.HUB_Y) * 0.5, 0.0)))
	var bowl := CylinderMesh.new()
	bowl.top_radius = COMPASS_R + 0.02
	bowl.bottom_radius = COMPASS_R * 0.8
	bowl.height = 0.06
	bowl.radial_segments = 12
	bowl.rings = 1
	c.add_child(HullMesh.flat(bowl, BLACK, Vector3(0.0, 0.0, 0.0)))
	_card = Node3D.new()
	_card.name = "Card"
	_card.position = Vector3(0.0, 0.035, 0.0)
	c.add_child(_card)
	var disc := CylinderMesh.new()
	disc.top_radius = COMPASS_R
	disc.bottom_radius = COMPASS_R
	disc.height = 0.01
	disc.radial_segments = 16
	disc.rings = 1
	_card.add_child(HullMesh.flat(disc, CARD, Vector3.ZERO))
	# North arrow (toward card -Z), and marks every 30 deg.
	var arrow := PrismMesh.new()
	arrow.size = Vector3(0.05, 0.07, 0.004)
	var a: MeshInstance3D = HullMesh.flat(arrow, NORTH, Vector3(0.0, 0.007, -COMPASS_R * 0.55))
	a.rotation.x = -PI * 0.5
	_card.add_child(a)
	for i in 12:
		var ang: float = TAU * float(i) / 12.0
		var mark := BoxMesh.new()
		var cardinal: bool = i % 3 == 0
		mark.size = Vector3(0.008, 0.004, 0.035 if cardinal else 0.018)
		var r: float = COMPASS_R - mark.size.z * 0.5 - 0.004
		var mi: MeshInstance3D = HullMesh.flat(
			mark, BLACK, Vector3(sin(ang) * r, 0.007, -cos(ang) * r)
		)
		mi.rotation.y = -ang
		_card.add_child(mi)
	# Lubber line, fixed to the boat at the forward edge of the bowl.
	var lubber := BoxMesh.new()
	lubber.size = Vector3(0.008, 0.03, 0.02)
	c.add_child(HullMesh.flat(lubber, NORTH, Vector3(0.0, 0.05, -COMPASS_R - 0.005)))


func _process(_delta: float) -> void:
	var on: bool = CloseLod.is_close(self) if close_override == null else bool(close_override)
	visible = on
	if on:
		var h: Variant = get_parent().get(&"heading") if get_parent() != null else null
		set_heading(float(h) if h != null else 0.0)  # null: ticket 63's display boat


## Turns the card so its north arrow points north (the card stays still in the world while
## the boat turns under it); the lubber line then reads the heading.
func set_heading(heading: float) -> void:
	_card.rotation.y = heading


## Card angle relative to the boat (tests).
func card_angle() -> float:
	return _card.rotation.y
