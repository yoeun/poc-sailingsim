class_name ContactShape
extends Node3D
## A solid the hull can touch (ticket 65): a box or a circle in the horizontal plane, registered
## with ContactWorld while in the tree. Docks, pilings, pontoons, slip fingers, breakwaters and
## moored boats carry them. Its horizontal placement is cached when registered and again when
## its transform changes; scale is ignored (size it with half_extents and radius).

enum Kind { BOX, CIRCLE }

@export var kind: Kind = Kind.BOX
## Half sizes, metres: x along the node's local X, y along its local Z.
@export var half_extents: Vector2 = Vector2(1, 1)
@export var radius: float = 0.15  # CIRCLE (pilings)
## Top above the node's y (mean sea level for fixed structures); the shape only touches while
## its top is above the water.
@export var top_height_m: float = 1.3
@export var floats: bool = false  # pontoons and boats: always at the waterline, any tide
## Ticket 58 (Learn manual docking): a box whose long faces a boat can secure to (dock decks,
## T-heads, quays, the fuel dock, walkways, finger piers), and the DockData id it belongs to.
@export var secure_edge: bool = false
@export var dock_id: StringName = &""

# Cached world placement (horizontal x, z), set by update_cache().
var center: Vector2 = Vector2.ZERO
var axis_x: Vector2 = Vector2.RIGHT  # world direction of the local +X
var axis_z: Vector2 = Vector2.DOWN  # world direction of the local +Z
var base_y: float = 0.0
var bounds: Rect2 = Rect2()
# ContactWorld bookkeeping.
var hash_cells: Rect2i = Rect2i()
var query_stamp: int = 0


func _enter_tree() -> void:
	set_notify_transform(true)
	ContactWorld.add(self)


func _exit_tree() -> void:
	ContactWorld.remove(self)


## Godot delivers transform changes at the end of the frame; a shape moved and used in the
## same frame calls this.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
		refresh()


## Re-registers the shape where it is now.
func refresh() -> void:
	ContactWorld.remove(self)
	ContactWorld.add(self)


## Reads the world transform into the cached horizontal placement and bounds.
func update_cache() -> void:
	var t: Transform3D = global_transform if is_inside_tree() else transform
	center = Vector2(t.origin.x, t.origin.z)
	base_y = t.origin.y
	var bx := Vector2(t.basis.x.x, t.basis.x.z)
	var bz := Vector2(t.basis.z.x, t.basis.z.z)
	axis_x = bx.normalized() if bx.length_squared() > 1e-12 else Vector2.RIGHT
	axis_z = bz.normalized() if bz.length_squared() > 1e-12 else Vector2.DOWN
	var ext := Vector2(radius, radius)
	if kind == Kind.BOX:
		ext = Vector2(
			absf(axis_x.x) * half_extents.x + absf(axis_z.x) * half_extents.y,
			absf(axis_x.y) * half_extents.x + absf(axis_z.y) * half_extents.y
		)
	bounds = Rect2(center - ext, ext * 2.0)


## Does the shape reach the water at this water level (world y)?
func reaches_water(level: float) -> bool:
	return floats or base_y + top_height_m > level


## The box's four corners in world x, z (counter-clockwise from +X+Z in the local frame).
func corners() -> PackedVector2Array:
	var ex: Vector2 = axis_x * half_extents.x
	var ez: Vector2 = axis_z * half_extents.y
	return PackedVector2Array(
		[center + ex + ez, center - ex + ez, center - ex - ez, center + ex - ez]
	)


## A box shape (helper for builders): centre and yaw basis from xf, half sizes in metres.
static func box(
	xf: Transform3D, half: Vector2, top_m: float, floating: bool = false
) -> ContactShape:
	var s := ContactShape.new()
	s.kind = Kind.BOX
	s.transform = xf
	s.half_extents = half
	s.top_height_m = top_m
	s.floats = floating
	return s


## Marks a box as a secure edge of dock `id` (ticket 58); returns it (builders chain it).
func as_edge(id: StringName) -> ContactShape:
	secure_edge = kind == Kind.BOX
	dock_id = id
	return self


## A circle shape (helper for builders): a piling of radius r at p.
static func circle(p: Vector3, r: float, top_m: float) -> ContactShape:
	var s := ContactShape.new()
	s.kind = Kind.CIRCLE
	s.position = p
	s.radius = r
	s.top_height_m = top_m
	return s
