class_name CockpitDetail
extends Node3D
## Close-up cockpit (#63): seats, coamings, sheet winches and a pedestal compass whose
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
const SEAT_ABOVE_DECK: float = 0.42
const COAMING_ABOVE_DECK: float = 0.62
const COMPASS_ABOVE_HUB: float = 0.2
const TILLER_COMPASS_BASE: float = 0.15  # tiller boats: the compass post's foot over the deck
const TILLER_COMPASS_FWD: float = 0.2  # ... and aft of the cockpit's forward end
const COMPASS_R: float = 0.11

## null = follow CloseLod.is_close, true / false = forced (tests).
var close_override: Variant = null

var _card: Node3D


func _ready() -> void:
	var t: BoatType = BoatTypes.of(self)
	var deck: float = t.deck_y
	var cz: Vector2 = t.cockpit_z
	var seat_top: float = seat_top_y(t)
	var coaming_top: float = coaming_top_y(t)
	var length: float = cz.y - cz.x
	var mid_z: float = (cz.x + cz.y) * 0.5
	for s: float in [-1.0, 1.0]:
		var seat := BoxMesh.new()
		seat.size = Vector3(SEAT_W, seat_top - deck, length)
		add_child(HullMesh.flat(seat, TEAK, Vector3(s * t.seat_x, (seat_top + deck) * 0.5, mid_z)))
		var coaming := BoxMesh.new()
		coaming.size = Vector3(0.05, coaming_top - deck, length + 0.4)
		add_child(
			HullMesh.flat(
				coaming, GELCOAT, Vector3(s * t.coaming_x, (coaming_top + deck) * 0.5, mid_z - 0.2)
			)
		)
		var winch_z: float = -t.winch.x  # the sheet winch (SailRig, boat frame)
		add_child(_winch(Vector3(s * (t.coaming_x + 0.1), coaming_top, winch_z)))
		add_child(_winch(Vector3(s * (t.coaming_x + 0.05), coaming_top, cz.x - 0.1)))
	_add_compass(t)


## Tops of the cockpit seats and coamings above the waterline (#110: per boat type).
static func seat_top_y(t: BoatType) -> float:
	return t.deck_y + SEAT_ABOVE_DECK


static func coaming_top_y(t: BoatType) -> float:
	return t.deck_y + COAMING_ABOVE_DECK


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


func _add_compass(t: BoatType) -> void:
	var hub: float = Wheel.hub_y(t)
	var compass_z: float = t.pedestal_z - 0.1
	if t.steering == &"tiller":  # issue #7: on the cockpit's forward bulkhead, clear of the tiller
		hub = t.deck_y + TILLER_COMPASS_BASE
		compass_z = t.cockpit_z.x + TILLER_COMPASS_FWD
	var compass_y: float = hub + COMPASS_ABOVE_HUB
	var c := Node3D.new()
	c.name = "Compass"
	c.position = Vector3(0.0, compass_y, compass_z)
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
		set_heading(float(h) if h != null else 0.0)  # null: #88's display boat


## Turns the card so its north arrow points north (the card stays still in the world while
## the boat turns under it); the lubber line then reads the heading.
func set_heading(heading: float) -> void:
	_card.rotation.y = heading


## Card angle relative to the boat (tests).
func card_angle() -> float:
	return _card.rotation.y
