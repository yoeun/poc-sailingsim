class_name CockpitDetail
extends Node3D
## Close-up cockpit (#63): benches along the cockpit well's sides (#6: the well, its walls and
## coamings are HullMesh's), sheet winches on the side decks and a pedestal compass whose
## card shows the heading under a lubber line. Shown only within CloseLod.RANGE_M of the
## camera; the wheel itself (boat/details/wheel.gd, 3x the rudder) is always drawn. Child of
## PlayerBoat (boat local: starboard +X, up +Y, forward -Z); reads the parent's `heading`.

const TEAK := HullMesh.TEAK
const GELCOAT := HullMesh.DECK
const WINCH_METAL := Color(0.72, 0.73, 0.75)
const BLACK := Color(0.1, 0.1, 0.11)
const CARD := Color(0.95, 0.93, 0.86)
const NORTH := Color(0.85, 0.15, 0.1)
const SEAT_W: float = 0.42
const SEAT_ABOVE_SOLE: float = 0.4  # #6: benches in the well
const COMPASS_ABOVE_HUB: float = 0.2
const TILLER_COMPASS_POST: float = 0.15  # tiller boats: the compass post on the forward coaming
const COMPASS_R: float = 0.11

## null = follow CloseLod.is_close, true / false = forced (tests).
var close_override: Variant = null

var _card: Node3D  # the (first) compass card
var _cards: Array[Node3D] = []


func _ready() -> void:
	var t: BoatType = BoatTypes.of(self)
	var w: Vector3 = HullMesh.well_rect(t)
	var sole: float = HullMesh.sole_y(t)
	var seat_top: float = seat_top_y(t)
	var length: float = w.z - w.y
	var mid_z: float = (w.y + w.z) * 0.5
	for s: float in [-1.0, 1.0]:
		var seat := BoxMesh.new()
		seat.size = Vector3(SEAT_W, seat_top - sole, length)
		var seat_mi: MeshInstance3D = HullMesh.flat(
			seat, TEAK, Vector3(s * (w.x - SEAT_W * 0.5), (seat_top + sole) * 0.5, mid_z)
		)
		seat_mi.mesh.surface_set_material(0, HullMesh.teak_material())  # #6: planks
		add_child(seat_mi)
		add_child(_winch(winch_base(t, s, -t.winch.x)))  # the sheet winch (SailRig, boat frame)
		add_child(_winch(winch_base(t, s, w.y + 0.15)))
	for x: float in [0.0] if t.steering == &"tiller" else Wheel.wheel_xs(t):
		_add_compass(t, x)


## Top of the cockpit benches above the waterline (#6: in the well).
static func seat_top_y(t: BoatType) -> float:
	return HullMesh.sole_y(t) + SEAT_ABOVE_SOLE


## A winch's foot on the side deck beside the well (side -1 port, +1 starboard) at z.
static func winch_base(t: BoatType, side: float, z: float) -> Vector3:
	var w: Vector3 = HullMesh.well_rect(t)
	return Vector3(side * (w.x + HullMesh.WELL_WALL_M + 0.12), HullMesh.deck_height_at(t, z), z)


## The cockpit compass (#6 tests): on the pedestal at x over the hub, or for a tiller on a post
## on the forward coaming.
static func compass_pos(t: BoatType, x: float = 0.0) -> Vector3:
	if t.steering == &"tiller":
		var w: Vector3 = HullMesh.well_rect(t)
		var top: float = HullMesh.deck_height_at(t, w.y) + HullMesh.WELL_COAMING_M
		return Vector3(0.0, top + TILLER_COMPASS_POST, w.y - HullMesh.WELL_WALL_M * 0.5)
	return Vector3(x, Wheel.hub_y(t) + COMPASS_ABOVE_HUB, t.pedestal_z - 0.1)


func _winch(base: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = base
	n.add_child(_disc(0.1, 0.1, 0.03, BLACK, 0.015))  # base flange
	n.add_child(_disc(0.075, 0.068, 0.12, WINCH_METAL, 0.09))  # drum
	for i in 3:  # turns of sheet
		n.add_child(_disc(0.079, 0.079, 0.012, SailRig.ROPE_CLOSE, 0.055 + 0.022 * i))
	n.add_child(_disc(0.082, 0.07, 0.05, BLACK, 0.175))  # self-tailer
	n.add_child(_disc(0.045, 0.05, 0.02, WINCH_METAL, 0.21))  # top cap
	n.add_child(_disc(0.014, 0.014, 0.012, BLACK, 0.226))  # handle socket
	return n


func _disc(top_r: float, bottom_r: float, height: float, color: Color, y: float) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = top_r
	c.bottom_radius = bottom_r
	c.height = height
	c.radial_segments = 14
	c.rings = 1
	return HullMesh.flat(c, color, Vector3(0.0, y, 0.0))


func _add_compass(t: BoatType, x: float) -> void:
	var at: Vector3 = compass_pos(t, x)
	var compass_y: float = at.y
	var hub: float = (
		compass_y - (TILLER_COMPASS_POST if t.steering == &"tiller" else COMPASS_ABOVE_HUB)
	)
	var compass_z: float = at.z
	var c := Node3D.new()
	c.name = "Compass"
	c.position = Vector3(at.x, compass_y, compass_z)
	add_child(c)
	var post := BoxMesh.new()
	post.size = Vector3(0.12, compass_y - hub, 0.12)
	c.add_child(HullMesh.flat(post, BLACK, Vector3(0.0, -(compass_y - hub) * 0.5, 0.0)))
	var bowl := CylinderMesh.new()
	bowl.top_radius = COMPASS_R + 0.02
	bowl.bottom_radius = COMPASS_R * 0.8
	bowl.height = 0.06
	bowl.radial_segments = 12
	bowl.rings = 1
	c.add_child(HullMesh.flat(bowl, BLACK, Vector3(0.0, 0.0, 0.0)))
	var card := Node3D.new()
	_cards.append(card)
	if _card == null:
		_card = card
	card.name = "Card"
	card.position = Vector3(0.0, 0.035, 0.0)
	c.add_child(card)
	var disc := CylinderMesh.new()
	disc.top_radius = COMPASS_R
	disc.bottom_radius = COMPASS_R
	disc.height = 0.01
	disc.radial_segments = 16
	disc.rings = 1
	card.add_child(HullMesh.flat(disc, CARD, Vector3.ZERO))
	# North arrow (toward card -Z), and marks every 30 deg.
	var arrow := PrismMesh.new()
	arrow.size = Vector3(0.05, 0.07, 0.004)
	var a: MeshInstance3D = HullMesh.flat(arrow, NORTH, Vector3(0.0, 0.007, -COMPASS_R * 0.55))
	a.rotation.x = -PI * 0.5
	card.add_child(a)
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
		card.add_child(mi)
	# Lubber line, fixed to the boat at the forward edge of the bowl.
	var lubber := BoxMesh.new()
	lubber.size = Vector3(0.008, 0.03, 0.02)
	c.add_child(HullMesh.flat(lubber, NORTH, Vector3(0.0, 0.05, -COMPASS_R - 0.005)))


func _process(_delta: float) -> void:
	var on: bool = CloseLod.is_close(self) if close_override == null else bool(close_override)
	visible = on
	if on:
		var h: Variant = get_parent().get(&"heading") if get_parent() != null else null
		set_heading(float(h) if h != null else 0.0)  # null: #88's display boat


## Turns the card so its north arrow points north (the card stays still in the world while
## the boat turns under it); the lubber line then reads the heading.
func set_heading(heading: float) -> void:
	for card: Node3D in _cards:
		card.rotation.y = heading


## Card angle relative to the boat (tests).
func card_angle() -> float:
	return _card.rotation.y
