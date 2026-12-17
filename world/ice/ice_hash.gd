class_name IceHash
extends RefCounted
## A 32 m spatial hash of the contact pieces (#18). IceField moves a piece to its new cell when
## the piece re-hashes: a near piece every env_dt_s, any other piece when its own coarse_dt_s is
## up. A piece moves a little between those, so a query scans one cell more on every side: it
## finds any piece that has moved less than a cell (32 m) since its cell was set.

const CELL_M: float = 32.0

var _cells: Dictionary = {}  # Vector2i -> Array[IcePiece]
var _all: Array[IcePiece] = []


func clear() -> void:
	_cells.clear()
	_all.clear()


func size() -> int:
	return _all.size()


## Hashes list by each piece's position now.
func rebuild(list: Array[IcePiece]) -> void:
	_cells.clear()
	_all = list.duplicate()
	for p: IcePiece in list:
		_add(p)


func insert(p: IcePiece) -> void:
	_all.append(p)
	_add(p)


func remove(p: IcePiece) -> void:
	if not p.hashed:
		return
	_take(p)
	_all.erase(p)


## p has stepped: put it in the cell of its position now.
func moved(p: IcePiece) -> void:
	if p.hashed:  # (cell_of written out: this runs for every piece step)
		var cx: int = floori(p.pos.x / CELL_M)
		var cy: int = floori(p.pos.y / CELL_M)
		if cx != p.cell.x or cy != p.cell.y:
			_take(p)
			_add(p)


static func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL_M), floori(p.y / CELL_M))


func _add(p: IcePiece) -> void:
	p.cell = cell_of(p.pos)
	p.hashed = true
	var bucket: Array[IcePiece] = []
	if _cells.has(p.cell):
		bucket = _cells[p.cell]
	else:
		_cells[p.cell] = bucket
	bucket.append(p)


func _take(p: IcePiece) -> void:
	var bucket: Array[IcePiece] = _cells.get(p.cell, [] as Array[IcePiece])
	bucket.erase(p)
	if bucket.is_empty():
		_cells.erase(p.cell)
	p.hashed = false


## The pieces within radius_m of c (positions now).
func within(c: Vector2, radius_m: float) -> Array[IcePiece]:
	var out: Array[IcePiece] = []
	var lo: Vector2i = cell_of(c - Vector2(radius_m, radius_m)) - Vector2i.ONE
	var hi: Vector2i = cell_of(c + Vector2(radius_m, radius_m)) + Vector2i.ONE
	var r2: float = radius_m * radius_m
	if (hi.x - lo.x + 1) * (hi.y - lo.y + 1) > _all.size():
		for p: IcePiece in _all:
			if p.pos.distance_squared_to(c) <= r2:
				out.append(p)
		return out
	for x: int in range(lo.x, hi.x + 1):
		for y: int in range(lo.y, hi.y + 1):
			var key := Vector2i(x, y)
			if not _cells.has(key):
				continue
			var bucket: Array[IcePiece] = _cells[key]
			for p: IcePiece in bucket:
				if p.pos.distance_squared_to(c) <= r2:
					out.append(p)
	return out
