class_name IceZone
extends RefCounted
## The charted ice zone (#18): a grid_m grid of cells that lie within zone_pad_m of a bergy bit
## or growler, closed so that scattered pieces make one field, and the cells that are thick (at
## least thick_count contact pieces within 200 m). IceZoneBuilder builds it; IceField owns it and
## swaps in each finished grid at once, so a query never sees a half-built one.
##
## The grid is stored as bit rows (64 cells per word), cropped to the zone and aligned to the
## world's cell grid and to 64 columns, so the same set of cells is always the same arrays and
## `version` bumps only when the zone really changes.

## first_on_line samples a line every this many metres (spec: "every 25 m").
const SAMPLE_M: float = 25.0

static var _bytes_set: PackedByteArray = _make_popcount()

## Bumps when the grid changes (the chart rebuilds its texture).
var version: int = 0
var grid_m: float = 50.0
## World cell index of bit 0 of word 0 (a multiple of 64) and of row 0.
var ix0: int = 0
var iy0: int = 0
var words: int = 0  # words per row
var rows: int = 0
var bits := PackedInt64Array()  # rows * words; bit x of word w = column w * 64 + x
var thick_bits := PackedInt64Array()  # a subset of bits
## func(p: Vector2) -> float: metres up the nearest inlet from its mouth at p (< 0 = seaward of
## it). Set by IceField for `beyond`.
var along_fn: Callable = Callable()

var _cache_version: int = -1
var _area: float = 0.0
var _cells := PackedVector2Array()
var _cluster := Vector2.INF
var _beyond_version: int = -1
var _beyond_t: float = NAN
var _beyond: bool = false
var _edge := PackedInt64Array()
var _edge_version: int = -1


static func _make_popcount() -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(256)
	for i: int in 256:
		var n: int = 0
		for b: int in 8:
			n += (i >> b) & 1
		t[i] = n
	return t


func is_empty() -> bool:
	return rows == 0


## False when p is farther than `margin_m` outside the box the zone's cells lie in (a cheap
## first test for the AI boats: the answer true says nothing more than "maybe").
func reaches(p: Vector2, margin_m: float) -> bool:
	if rows == 0:
		return false
	var x0: float = float(ix0) * grid_m - margin_m
	var y0: float = float(iy0) * grid_m - margin_m
	return (
		p.x >= x0
		and p.y >= y0
		and p.x <= x0 + float(words * 64) * grid_m + 2.0 * margin_m
		and p.y <= y0 + float(rows) * grid_m + 2.0 * margin_m
	)


## True when p is in the zone.
func contains(p: Vector2) -> bool:
	return _cell_bit(bits, floori(p.x / grid_m), floori(p.y / grid_m))


## True when p is in the zone and in a thick cell.
func thick(p: Vector2) -> bool:
	var cx: int = floori(p.x / grid_m)
	var cy: int = floori(p.y / grid_m)
	return _cell_bit(bits, cx, cy) and _cell_bit(thick_bits, cx, cy)


## 0 = clear, 1 = scattered ice, 2 = thick ice, for the cell (cx, cy) of this grid (column,
## row from its top-left corner, cell_origin()).
func state(cx: int, cy: int) -> int:
	if cx < 0 or cy < 0 or cx >= words * 64 or cy >= rows:
		return 0
	var i: int = cy * words + (cx >> 6)
	var b: int = cx & 63
	if (bits[i] >> b) & 1 == 0:
		return 0
	return 2 if (thick_bits[i] >> b) & 1 == 1 else 1


## World position of the top-left corner of cell (0, 0) of this grid.
func cell_origin() -> Vector2:
	return Vector2(ix0, iy0) * grid_m


## Columns and rows of this grid.
func size_cells() -> Vector2i:
	return Vector2i(words * 64, rows)


func _cell_bit(a: PackedInt64Array, cx: int, cy: int) -> bool:
	cx -= ix0
	cy -= iy0
	if cx < 0 or cy < 0 or cy >= rows or cx >= words * 64:
		return false
	return (a[cy * words + (cx >> 6)] >> (cx & 63)) & 1 == 1


## Metres from p along dir (unit or not) to the first sample in the zone, INF when the line is
## clear for length_m. Samples every SAMPLE_M along the centre line and, with half_w_m above 0,
## along the two lines half_w_m to either side.
func first_on_line(p: Vector2, dir: Vector2, length_m: float, half_w_m: float = 0.0) -> float:
	if rows == 0 or dir.length_squared() < 1e-12:
		return INF
	var d: Vector2 = dir.normalized()
	var n := Vector2(-d.y, d.x) * half_w_m
	var steps: int = floori(length_m / SAMPLE_M + 1e-9)
	for k: int in steps + 1:
		var q: Vector2 = p + d * (k * SAMPLE_M)
		if contains(q):
			return k * SAMPLE_M
		if half_w_m > 0.0 and (contains(q + n) or contains(q - n)):
			return k * SAMPLE_M
	return INF


## True when some zone cell lies within r_m of p (any direction, the nearest point of the cell:
## so a point inside the zone, or on a cell's edge, is within 0). Scans only the cells of the
## circle's box that the grid covers, so far from the zone it costs next to nothing.
func within(p: Vector2, r_m: float) -> bool:
	if rows == 0:
		return false
	var cx0: int = maxi(floori((p.x - r_m) / grid_m) - ix0, 0)
	var cx1: int = mini(floori((p.x + r_m) / grid_m) - ix0, words * 64 - 1)
	var cy0: int = maxi(floori((p.y - r_m) / grid_m) - iy0, 0)
	var cy1: int = mini(floori((p.y + r_m) / grid_m) - iy0, rows - 1)
	if cx0 > cx1 or cy0 > cy1:
		return false
	var r2: float = r_m * r_m
	for cy: int in range(cy0, cy1 + 1):
		var y0: float = (iy0 + cy) * grid_m
		var dy: float = maxf(maxf(y0 - p.y, p.y - (y0 + grid_m)), 0.0)
		if dy * dy > r2:
			continue
		for cx: int in range(cx0, cx1 + 1):
			if (bits[cy * words + (cx >> 6)] >> (cx & 63)) & 1 == 0:
				continue
			var x0: float = (ix0 + cx) * grid_m
			var dx: float = maxf(maxf(x0 - p.x, p.x - (x0 + grid_m)), 0.0)
			if dx * dx + dy * dy <= r2:
				return true
	return false


## True when some zone cell lies within r_m of the line from p along dir for length_m. Samples
## the line every SAMPLE_M / 2 and widens the radius by a quarter of SAMPLE_M, so the answer is
## never kinder than the exact one (it may refuse a line up to 6 m inside r_m).
func line_within(p: Vector2, dir: Vector2, length_m: float, r_m: float) -> bool:
	if rows == 0 or dir.length_squared() < 1e-12:
		return false
	var d: Vector2 = dir.normalized()
	var step: float = SAMPLE_M * 0.5
	var steps: int = ceili(length_m / step)
	for k: int in steps + 1:
		if within(p + d * minf(k * step, length_m), r_m + step * 0.5):
			return true
	return false


func area_km2() -> float:
	_refresh()
	return _area


## Centres of the cells in the zone (world).
func cells() -> PackedVector2Array:
	_refresh()
	return _cells


## The centre of the largest cluster of thick cells (4-connected), INF when none is thick.
func thick_centre() -> Vector2:
	_refresh()
	return _cluster


## True when any zone cell lies seaward of an inlet mouth: its along value (metres up the inlet
## from the mouth, as along_fn gives it) is under shape_mouth_t. The forecast passes 0.
func beyond(shape_mouth_t: float) -> bool:
	_refresh()
	if _beyond_version == version and _beyond_t == shape_mouth_t:
		return _beyond
	_beyond_version = version
	_beyond_t = shape_mouth_t
	_beyond = false
	if along_fn.is_valid():
		for c: Vector2 in _cells:
			if float(along_fn.call(c)) < shape_mouth_t:
				_beyond = true
				break
	return _beyond


## The zone's edge cells as bit rows (a zone cell with a clear 4-neighbour), recomputed once per
## version; the chart draws them in the edge colour.
func edge_bits() -> PackedInt64Array:
	if _edge_version == version:
		return _edge
	_edge_version = version
	_edge = PackedInt64Array()
	_edge.resize(bits.size())
	for y: int in rows:
		for wi: int in words:
			var a: int = bits[y * words + wi]
			var left: int = a << 1
			var right: int = (a >> 1) & 0x7FFFFFFFFFFFFFFF
			if wi > 0:
				left |= (bits[y * words + wi - 1] >> 63) & 1
			if wi < words - 1:
				right |= bits[y * words + wi + 1] << 63
			var up: int = bits[(y - 1) * words + wi] if y > 0 else 0
			var down: int = bits[(y + 1) * words + wi] if y < rows - 1 else 0
			_edge[y * words + wi] = a & ~(left & right & up & down)
	return _edge


## Replaces the grid. false (and no new version) when it is the same grid.
func set_grid(
	nx0: int, ny0: int, nwords: int, nrows: int, nbits: PackedInt64Array, nthick: PackedInt64Array
) -> bool:
	if (
		nx0 == ix0
		and ny0 == iy0
		and nwords == words
		and nrows == rows
		and nbits == bits
		and nthick == thick_bits
	):
		return false
	ix0 = nx0
	iy0 = ny0
	words = nwords
	rows = nrows
	bits = nbits
	thick_bits = nthick
	version += 1
	return true


## Recomputed once per version: area, cell centres, the thick cluster.
func _refresh() -> void:
	if _cache_version == version:
		return
	_cache_version = version
	_cells = PackedVector2Array()
	_cluster = Vector2.INF
	var count: int = 0
	var thick_cells: Dictionary = {}
	for cy: int in rows:
		for wi: int in words:
			var word: int = bits[cy * words + wi]
			if word == 0:
				continue
			for b: int in 64:
				if (word >> b) & 1 == 1:
					var cx: int = wi * 64 + b
					count += 1
					_cells.append((Vector2(ix0 + cx, iy0 + cy) + Vector2(0.5, 0.5)) * grid_m)
					if (thick_bits[cy * words + wi] >> b) & 1 == 1:
						thick_cells[Vector2i(cx, cy)] = true
	_area = count * grid_m * grid_m / 1.0e6
	_cluster = _largest_cluster(thick_cells)


func _largest_cluster(cells_set: Dictionary) -> Vector2:
	var best: int = 0
	var best_sum := Vector2.ZERO
	var seen: Dictionary = {}
	for start: Vector2i in cells_set:
		if seen.has(start):
			continue
		var stack: Array[Vector2i] = [start]
		seen[start] = true
		var n: int = 0
		var sum := Vector2.ZERO
		while not stack.is_empty():
			var k: Vector2i = stack.pop_back()
			n += 1
			sum += Vector2(k)
			for nb: Vector2i in [
				k + Vector2i.LEFT, k + Vector2i.RIGHT, k + Vector2i.UP, k + Vector2i.DOWN
			]:
				if cells_set.has(nb) and not seen.has(nb):
					seen[nb] = true
					stack.append(nb)
		if n > best:
			best = n
			best_sum = sum
	if best == 0:
		return Vector2.INF
	var mean: Vector2 = best_sum / float(best)
	return (Vector2(ix0, iy0) + mean + Vector2(0.5, 0.5)) * grid_m


## base64 of raw bytes; Marshalls refuses an empty array, so that is "".
static func b64(raw: PackedByteArray) -> String:
	return "" if raw.is_empty() else Marshalls.raw_to_base64(raw)


## Exact save: ints as raw bytes in base64 (JSON text only keeps 53 bits of an integer).
func to_dict() -> Dictionary:
	return {
		"version": version,
		"ix0": ix0,
		"iy0": iy0,
		"words": words,
		"rows": rows,
		"bits": b64(bits.to_byte_array()),
		"thick": b64(thick_bits.to_byte_array()),
	}


func from_dict(d: Dictionary) -> void:
	version = int(d["version"])
	ix0 = int(d["ix0"])
	iy0 = int(d["iy0"])
	words = int(d["words"])
	rows = int(d["rows"])
	bits = Marshalls.base64_to_raw(str(d["bits"])).to_int64_array()
	thick_bits = Marshalls.base64_to_raw(str(d["thick"])).to_int64_array()
	_cache_version = -1
	_edge_version = -1


## The popcount of the bit rows (tests).
func cell_count() -> int:
	var n: int = 0
	for b: int in bits.to_byte_array():
		n += _bytes_set[b]
	return n
