class_name Habitat
extends RefCounted
## Where marine life can live (ticket 29): distance grids at CELL_M over the loaded region,
## built once at region load from Seabed's bottom image: distance to land, and to sand, coral and
## rock. Also places the static reef fish schools along the coral reef edges. Without a region
## the sea is open sand: no land, no reefs.

const CELL_M: float = 32.0
const FAR_M: float = 1.0e6
## Fish schools: one per this many metres of coral reef edge, at most MAX_SCHOOLS, at least
## SCHOOL_SPACING_M apart, over coral or rock in SCHOOL_DEPTH_M of water (the depth nearest
## SCHOOL_PREF_DEPTH_M of a few samples in the cell).
const SCHOOL_EDGE_M: float = 150.0
const MAX_SCHOOLS: int = 60
const SCHOOL_SPACING_M: float = 100.0
const SCHOOL_DEPTH_M := Vector2(1.5, 11.0)
const SCHOOL_PREF_DEPTH_M: float = 4.0
const SITE_SAMPLES: int = 3  # per cell side

var rect := Rect2()  # world rectangle of the grid (empty: no region)
var w: int = 0
var h: int = 0
var build_ms: float = 0.0
var _dist: Dictionary = {}  # Seabed.Bottom -> PackedFloat32Array (m)


## Builds the grids from the loaded Seabed (no region: empty grids).
func build() -> void:
	var t0: int = Time.get_ticks_usec()  # load time print only
	_dist.clear()
	var gs: Vector2i = Seabed.grid_size()
	if gs.x == 0:
		w = 0
		h = 0
		rect = Rect2()
		return
	rect = Seabed.rect()
	var px: float = Seabed.grid_px_m()
	w = ceili(rect.size.x / CELL_M)
	h = ceili(rect.size.y / CELL_M)
	var codes: PackedByteArray = Seabed.bottom_grid()
	var kinds: Array[int] = [
		Seabed.Bottom.LAND, Seabed.Bottom.SAND, Seabed.Bottom.CORAL, Seabed.Bottom.ROCK
	]
	var masks: Array[PackedByteArray] = []
	for k: int in kinds.size():
		var m := PackedByteArray()
		m.resize(w * h)
		masks.append(m)
	for cy: int in h:
		for cx: int in w:
			var i: int = cy * w + cx
			# 2 x 2 samples per cell, at the quarter points.
			for sy: int in 2:
				var py: int = mini(floori((cy + 0.25 + 0.5 * sy) * CELL_M / px), gs.y - 1)
				for sx: int in 2:
					var pxi: int = mini(floori((cx + 0.25 + 0.5 * sx) * CELL_M / px), gs.x - 1)
					var b: int = Seabed.CODE_TO_BOTTOM[mini(codes[py * gs.x + pxi], 5)]
					for k: int in kinds.size():
						if b == kinds[k]:
							masks[k][i] = 1
	for k: int in kinds.size():
		_dist[kinds[k]] = _distance(masks[k])
	build_ms = float(Time.get_ticks_usec() - t0) / 1000.0


func has_grid() -> bool:
	return w > 0


## Distance (m) from p to the nearest land.
func land_distance(p: Vector2) -> float:
	return _lookup(Seabed.Bottom.LAND, p)


## Distance (m) from p to the nearest of these bottoms (empty = 0).
func bottom_distance(p: Vector2, bottoms: Array[int]) -> float:
	if bottoms.is_empty():
		return 0.0
	var best: float = FAR_M
	for b: int in bottoms:
		best = minf(best, _lookup(b, p))
	return best


func _lookup(b: int, p: Vector2) -> float:
	if w == 0:
		return 0.0 if b == Seabed.Bottom.SAND else FAR_M
	var grid: Variant = _dist.get(b)
	if grid == null:
		return FAR_M
	var g: PackedFloat32Array = grid
	var fx: float = (p.x - rect.position.x) / CELL_M
	var fy: float = (p.y - rect.position.y) / CELL_M
	var cx: int = clampi(floori(fx), 0, w - 1)
	var cy: int = clampi(floori(fy), 0, h - 1)
	var d: float = g[cy * w + cx]
	if fx < 0.0 or fy < 0.0 or fx >= w or fy >= h:
		# Outside the region: open sand, as far again as the edge cell is.
		if b == Seabed.Bottom.SAND:
			return 0.0
		var c := Vector2((cx + 0.5) * CELL_M, (cy + 0.5) * CELL_M) + rect.position
		d += p.distance_to(c)
	return d


## Two-pass chamfer distance transform (cells, 1 and √2 steps) in metres.
func _distance(mask: PackedByteArray) -> PackedFloat32Array:
	var d := PackedFloat32Array()
	d.resize(w * h)
	for i: int in w * h:
		d[i] = 0.0 if mask[i] == 1 else FAR_M
	var a: float = CELL_M
	var b: float = CELL_M * sqrt(2.0)
	for y: int in h:
		for x: int in w:
			var i: int = y * w + x
			var v: float = d[i]
			if v == 0.0:
				continue
			if x > 0:
				v = minf(v, d[i - 1] + a)
			if y > 0:
				v = minf(v, d[i - w] + a)
				if x > 0:
					v = minf(v, d[i - w - 1] + b)
				if x < w - 1:
					v = minf(v, d[i - w + 1] + b)
			d[i] = v
	for y: int in range(h - 1, -1, -1):
		for x: int in range(w - 1, -1, -1):
			var i: int = y * w + x
			var v: float = d[i]
			if v == 0.0:
				continue
			if x < w - 1:
				v = minf(v, d[i + 1] + a)
			if y < h - 1:
				v = minf(v, d[i + w] + a)
				if x < w - 1:
					v = minf(v, d[i + w + 1] + b)
				if x > 0:
					v = minf(v, d[i + w - 1] + b)
			d[i] = v
	return d


## Fish school sites (x, z) along the coral reef edges: reef (coral or rock) cells next to open
## water, one per SCHOOL_EDGE_M of edge, each over coral or rock in SCHOOL_DEPTH_M of water.
func fish_school_sites() -> PackedVector2Array:
	var out := PackedVector2Array()
	if w == 0:
		return out
	var coral: PackedFloat32Array = _dist[Seabed.Bottom.CORAL]
	var rock: PackedFloat32Array = _dist[Seabed.Bottom.ROCK]
	var land: PackedFloat32Array = _dist[Seabed.Bottom.LAND]
	var acc: float = SCHOOL_EDGE_M  # the first edge cell gets a school
	var cands := PackedVector2Array()
	for y: int in h:
		for x: int in w:
			var i: int = y * w + x
			if coral[i] > 0.0 and rock[i] > 0.0:
				continue
			if not _open_neighbour(coral, rock, land, x, y):
				continue
			acc += CELL_M
			if acc < SCHOOL_EDGE_M:
				continue
			var site: Vector2 = _school_site(x, y)
			if not site.is_finite():
				continue
			var near: bool = false
			for q: Vector2 in cands:
				if q.distance_squared_to(site) < SCHOOL_SPACING_M * SCHOOL_SPACING_M:
					near = true
					break
			if near:
				continue
			cands.append(site)
			acc = 0.0
	if cands.size() <= MAX_SCHOOLS:
		return cands
	# Evenly thinned to the cap.
	for k: int in MAX_SCHOOLS:
		out.append(cands[floori(float(k) * float(cands.size()) / float(MAX_SCHOOLS))])
	return out


func _open_neighbour(
	coral: PackedFloat32Array, rock: PackedFloat32Array, land: PackedFloat32Array, x: int, y: int
) -> bool:
	for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = x + o.x
		var ny: int = y + o.y
		if nx < 0 or ny < 0 or nx >= w or ny >= h:
			continue
		var j: int = ny * w + nx
		if coral[j] > 0.0 and rock[j] > 0.0 and land[j] > 0.0:
			return true
	return false


## The sample in cell (x, y) over coral or rock whose depth is nearest SCHOOL_PREF_DEPTH_M, or
## Vector2.INF when none is in SCHOOL_DEPTH_M.
func _school_site(x: int, y: int) -> Vector2:
	var best := Vector2.INF
	var best_e: float = INF
	for sy: int in SITE_SAMPLES:
		for sx: int in SITE_SAMPLES:
			var p: Vector2 = (
				rect.position
				+ Vector2(
					(x + (sx + 0.5) / SITE_SAMPLES) * CELL_M,
					(y + (sy + 0.5) / SITE_SAMPLES) * CELL_M
				)
			)
			var b: Seabed.Bottom = Seabed.bottom(p)
			if b != Seabed.Bottom.CORAL and b != Seabed.Bottom.ROCK:
				continue
			var d: float = Seabed.depth(p)
			if d < SCHOOL_DEPTH_M.x or d > SCHOOL_DEPTH_M.y:
				continue
			var e: float = absf(d - SCHOOL_PREF_DEPTH_M)
			if e < best_e:
				best_e = e
				best = p
	return best
