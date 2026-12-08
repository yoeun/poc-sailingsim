class_name ContactWorld
extends RefCounted
## Registry of the ContactShapes in the tree (ticket 65), hashed in CELL_M square cells so a boat
## only tests the shapes near it, and the outlines of moving boats.

const CELL_M: float = 16.0

## Moving boats (AI traffic, ticket 36): objects with pos: Vector2, heading: float (compass rad),
## vel: Vector2 (world x, z, m/s), outline: PackedVector2Array (HullOutline frame), mass: float
## (kg); optional yaw_rate: float and add_contact_force(force: Vector2, at: Vector2) (world).
static var moving: Array = []

static var _cells: Dictionary = {}  # Vector2i -> Array[ContactShape]
static var _shapes: Array[ContactShape] = []
static var _stamp: int = 0


static func add(s: ContactShape) -> void:
	if _shapes.has(s):
		return
	s.update_cache()
	s.hash_cells = _cell_range(s.bounds)
	for cx: int in range(s.hash_cells.position.x, s.hash_cells.end.x):
		for cz: int in range(s.hash_cells.position.y, s.hash_cells.end.y):
			var key := Vector2i(cx, cz)
			if not _cells.has(key):
				var arr: Array[ContactShape] = []
				_cells[key] = arr
			(_cells[key] as Array[ContactShape]).append(s)
	_shapes.append(s)


static func remove(s: ContactShape) -> void:
	var i: int = _shapes.find(s)
	if i < 0:
		return
	_shapes.remove_at(i)
	for cx: int in range(s.hash_cells.position.x, s.hash_cells.end.x):
		for cz: int in range(s.hash_cells.position.y, s.hash_cells.end.y):
			var key := Vector2i(cx, cz)
			if not _cells.has(key):
				continue
			var arr: Array[ContactShape] = _cells[key]
			arr.erase(s)
			if arr.is_empty():
				_cells.erase(key)


## The shapes whose bounds overlap aabb (world x, z), each once.
static func query(aabb: Rect2) -> Array[ContactShape]:
	var out: Array[ContactShape] = []
	if _shapes.is_empty():
		return out
	_stamp += 1
	var r: Rect2i = _cell_range(aabb)
	for cx: int in range(r.position.x, r.end.x):
		for cz: int in range(r.position.y, r.end.y):
			var arr: Variant = _cells.get(Vector2i(cx, cz))
			if arr == null:
				continue
			for s: ContactShape in arr as Array[ContactShape]:
				if s.query_stamp == _stamp:
					continue
				s.query_stamp = _stamp
				if s.bounds.intersects(aabb):
					out.append(s)
	return out


static func count() -> int:
	return _shapes.size()


static func all_shapes() -> Array[ContactShape]:
	return _shapes.duplicate()


## Forgets every shape and moving boat (tests).
static func clear() -> void:
	_cells.clear()
	_shapes.clear()
	moving.clear()


static func _cell_range(r: Rect2) -> Rect2i:
	var a := Vector2i(floori(r.position.x / CELL_M), floori(r.position.y / CELL_M))
	var b := Vector2i(floori(r.end.x / CELL_M) + 1, floori(r.end.y / CELL_M) + 1)
	return Rect2i(a, b - a)
