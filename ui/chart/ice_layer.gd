class_name IceLayer
extends RefCounted
## Chart layer (#18): the charted ice zone, on the round depth chart and the full chart. One
## Callable (`draw`), added with IceLayer.attach to the chart's `underlays` (drawn right after the
## base layer, so under the boat, the symbols and every overlay) only when a world has an
## IceField; with none there is no layer at all.
## The zone grid is an Image with a pixel per cell: scattered cells in pale ice blue
## (ChartStyle.ICE_FILL), thick cells denser (ICE_THICK); a cell on land is left clear. The texture
## is that image enlarged SMOOTH times with cubic filtering, so the cell steps are soft. The edge is
## a line with teeth pointing into the ice, in ICE_EDGE (a red unlike every contour), along the
## zone's outline against open water (not against the shore), the cell borders rounded by two
## Chaikin passes. Both are rebuilt only when
## `zone.version` changes. Single pieces are never drawn.
## On the full chart (`show_label`) "Ice" is written at the largest thick cluster, and
## `text_at` gives the cursor text.

const SMOOTH: int = 4  # the texture is the cell image this many times larger
const SMOOTH_MAX_PX: int = 1024  # ... at most this wide or high
const EDGE_PX: float = 2.0  # the edge line's width on the chart
const TOOTH_PX: float = 16.0  # the teeth along the edge: one every this many pixels ...
const TOOTH_W_PX: float = 9.0  # ... this wide at the base ...
const TOOTH_H_PX: float = 7.0  # ... and this tall, pointing into the zone
const CHAIKIN_PASSES: int = 2

var field: IceField  # null = nothing is drawn
var show_label: bool = false
var rebuilds: int = 0  # textures built (tests)
var draws: int = 0  # draws that put the texture on the chart (tests)

var _tex: ImageTexture
var _img: Image
var _k: int = 1  # the enlargement of the last build
var _lines: Array[PackedVector2Array] = []  # the edge line(s), in cell units
var _norms: Array[PackedVector2Array] = []  # per edge point: the unit normal pointing into the zone
var _built_zone: IceZone
var _built_version: int = -1


func _init(f: IceField = null) -> void:
	field = f


## True when view has an IceLayer among its underlays or overlays.
static func in_overlays(view: ChartView) -> bool:
	for list: Array[Callable] in [view.underlays, view.overlays]:
		for o: Callable in list:
			if o.get_object() is IceLayer:
				return true
	return false


## Puts a layer for f on view (in its underlays) in place of `current`, and returns
## it; null f takes the layer off and returns null.
static func attach(view: ChartView, current: IceLayer, f: IceField, label: bool) -> IceLayer:
	if current != null:
		view.underlays.erase(current.draw)
	if f == null:
		return null
	var layer := IceLayer.new(f)
	layer.show_label = label
	view.underlays.append(layer.draw)
	return layer


func zone() -> IceZone:
	return field.zone if field != null else null


## The ImageTexture of the zone as built last (null before the first build).
func texture() -> ImageTexture:
	return _tex


func image() -> Image:
	return _img


## Builds the texture when the zone is not empty and new (its version, or another zone object).
func sync() -> void:
	var z: IceZone = zone()
	if z == null or z.is_empty():
		return
	if _tex != null and z == _built_zone and z.version == _built_version:
		return
	_built_zone = z
	_built_version = z.version
	rebuilds += 1
	var size: Vector2i = z.size_cells()
	# Clear pixels carry the edge colour at alpha 0: the chart filters textures linearly, and a
	# (0, 0, 0, 0) neighbour would blend the cells next to them toward black (a dark halo).
	var img: Image = Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	img.fill(Color(ChartStyle.ICE_EDGE, 0.0))
	var drawn := PackedByteArray()  # 1 = a cell of the zone that is not on land
	drawn.resize(size.x * size.y)
	for cy: int in z.rows:
		for wi: int in z.words:
			var i: int = cy * z.words + wi
			var word: int = z.bits[i]
			if word == 0:
				continue
			var thick_w: int = z.thick_bits[i]
			for b: int in 64:
				if (word >> b) & 1 == 0:
					continue
				var cx: int = wi * 64 + b
				if _land(z, cx, cy):
					continue  # ice over the shore is not drawn
				img.set_pixel(
					cx, cy, ChartStyle.ICE_THICK if (thick_w >> b) & 1 == 1 else ChartStyle.ICE_FILL
				)
				drawn[cy * size.x + cx] = 1
	_lines = _outline(z, drawn, size)
	_norms = _inward(_lines, drawn, size)
	_img = img
	_k = maxi(1, mini(SMOOTH, SMOOTH_MAX_PX / maxi(maxi(size.x, size.y), 1)))
	var big: Image = img.duplicate()
	if _k > 1:
		big.resize(size.x * _k, size.y * _k, Image.INTERPOLATE_CUBIC)
	if _tex != null and _tex.get_size() == Vector2(big.get_size()):
		_tex.update(big)
	else:
		_tex = ImageTexture.create_from_image(big)


static func _land(z: IceZone, cx: int, cy: int) -> bool:
	return Seabed.is_land((Vector2(z.ix0 + cx, z.iy0 + cy) + Vector2(0.5, 0.5)) * z.grid_m)


## The edge line(s): the cell borders between a drawn cell and a clear cell that is not land, joined
## into polylines (closed ones end where they began) and rounded. Cell units, corners at integers.
func _outline(z: IceZone, drawn: PackedByteArray, size: Vector2i) -> Array[PackedVector2Array]:
	var segs: Array[Array] = []  # [Vector2i corner a, Vector2i corner b]
	var at: Dictionary = {}  # corner -> indices of the segments that touch it
	for cy: int in size.y:
		for cx: int in size.x:
			if drawn[cy * size.x + cx] == 0:
				continue
			for d: int in 4:
				var nx: int = cx + (1 if d == 0 else (-1 if d == 1 else 0))
				var ny: int = cy + (1 if d == 2 else (-1 if d == 3 else 0))
				if (
					nx >= 0
					and ny >= 0
					and nx < size.x
					and ny < size.y
					and drawn[ny * size.x + nx] == 1
				):
					continue
				if _land(z, nx, ny):
					continue
				var a: Vector2i
				var b: Vector2i
				match d:
					0:
						a = Vector2i(cx + 1, cy)
						b = Vector2i(cx + 1, cy + 1)
					1:
						a = Vector2i(cx, cy)
						b = Vector2i(cx, cy + 1)
					2:
						a = Vector2i(cx, cy + 1)
						b = Vector2i(cx + 1, cy + 1)
					_:
						a = Vector2i(cx, cy)
						b = Vector2i(cx + 1, cy)
				segs.append([a, b])
				for p: Vector2i in [a, b]:
					if not at.has(p):
						at[p] = []
					(at[p] as Array).append(segs.size() - 1)
	var used := PackedByteArray()
	used.resize(segs.size())
	var out: Array[PackedVector2Array] = []
	for first: int in segs.size():
		if used[first] == 1:
			continue
		used[first] = 1
		var chain: Array[Vector2i] = [segs[first][0], segs[first][1]]
		for forward: bool in [true, false]:
			while true:
				var tip: Vector2i = chain[chain.size() - 1] if forward else chain[0]
				var next: int = -1
				for k: int in at[tip]:
					if used[k] == 0:
						next = k
						break
				if next < 0:
					break
				used[next] = 1
				var other: Vector2i = segs[next][1] if segs[next][0] == tip else segs[next][0]
				if forward:
					chain.append(other)
				else:
					chain.push_front(other)
		var pts := PackedVector2Array()
		for p: Vector2i in chain:
			pts.append(Vector2(p))
		out.append(_chaikin(pts))
	return out


## Corner cutting: every segment is replaced by its points at a quarter and three quarters; the
## ends of an open line stay.
static func _chaikin(pts: PackedVector2Array) -> PackedVector2Array:
	var cur: PackedVector2Array = pts
	for pass_i: int in CHAIKIN_PASSES:
		if cur.size() < 3:
			break
		var closed: bool = cur[0] == cur[cur.size() - 1]
		var nxt := PackedVector2Array()
		if not closed:
			nxt.append(cur[0])
		for i: int in cur.size() - 1:
			nxt.append(cur[i].lerp(cur[i + 1], 0.25))
			nxt.append(cur[i].lerp(cur[i + 1], 0.75))
		if closed:
			nxt.append(nxt[0])
		else:
			nxt.append(cur[cur.size() - 1])
		cur = nxt
	return cur


## Per point of each line, the unit normal that points to the side with ice in it.
static func _inward(
	lines: Array[PackedVector2Array], drawn: PackedByteArray, size: Vector2i
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for line: PackedVector2Array in lines:
		var ns := PackedVector2Array()
		for i: int in line.size():
			var a: Vector2 = line[maxi(i - 1, 0)]
			var b: Vector2 = line[mini(i + 1, line.size() - 1)]
			var t: Vector2 = (b - a).normalized()
			var n := Vector2(-t.y, t.x)
			var q: Vector2 = line[i] + n * 0.6
			var cx: int = floori(q.x)
			var cy: int = floori(q.y)
			var inside: bool = (
				cx >= 0 and cy >= 0 and cx < size.x and cy < size.y and drawn[cy * size.x + cx] == 1
			)
			ns.append(n if inside else -n)
		out.append(ns)
	return out


## The edge line(s) as built last, in cell units (tests).
func outline() -> Array[PackedVector2Array]:
	return _lines


## Texture pixel -> view pixel: cell (cx, cy) of the zone's grid is the square from
## `cell_origin() + (cx, cy) * grid_m`, so a texel's corner is that world point seen by `view`.
func transform_for(view: ChartView, z: IceZone) -> Transform2D:
	var s: float = z.grid_m / view.m_per_px
	return Transform2D(view.rotation_rad, Vector2(s, s), 0.0, view.world_to_view(z.cell_origin()))


## The overlay: the zone's texture under the view's transform, then the label.
func draw(view: ChartView) -> void:
	var z: IceZone = zone()
	if z == null or z.is_empty():
		return
	var origin: Vector2 = z.cell_origin()
	var extent: Vector2 = Vector2(z.size_cells()) * z.grid_m
	if not view.visible_world_rect().intersects(Rect2(origin, extent)):
		return
	sync()
	var ci: Control = view.canvas()
	var t: Transform2D = transform_for(view, z)
	ci.draw_set_transform_matrix(t.scaled_local(Vector2.ONE / float(_k)))
	ci.draw_texture(_tex, Vector2.ZERO)
	ci.draw_set_transform_matrix(t)
	var w: float = EDGE_PX / maxf(z.grid_m / view.m_per_px, 1e-3)  # EDGE_PX in cell units
	var px_per_cell: float = maxf(z.grid_m / view.m_per_px, 1e-3)
	for li: int in _lines.size():
		var line: PackedVector2Array = _lines[li]
		if line.size() > 1:
			ci.draw_polyline(line, ChartStyle.ICE_EDGE, w, true)
			_draw_teeth(ci, line, _norms[li], px_per_cell)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	draws += 1
	if show_label:
		_draw_label(view)


## Small triangles along the edge, pointing into the ice: the ice limit's look, unlike a contour.
## The canvas is in cell units here.
static func _draw_teeth(
	ci: Control, line: PackedVector2Array, norms: PackedVector2Array, px_per_cell: float
) -> void:
	var gap: float = TOOTH_PX / px_per_cell
	var half: float = TOOTH_W_PX * 0.5 / px_per_cell
	var height: float = TOOTH_H_PX / px_per_cell
	var acc: float = gap * 0.5
	for i: int in line.size() - 1:
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		var len_i: float = a.distance_to(b)
		if len_i < 1e-6:
			continue
		var t: Vector2 = (b - a) / len_i
		var d: float = gap - acc
		while d <= len_i:
			var at: Vector2 = a + t * d
			var n: Vector2 = norms[i].lerp(norms[i + 1], d / len_i).normalized()
			var tri := PackedVector2Array([at - t * half, at + t * half, at + n * height])
			ci.draw_colored_polygon(tri, ChartStyle.ICE_EDGE)
			d += gap
		acc = len_i - (d - gap)


## Where "Ice" goes: the largest cluster of thick cells; INF when none is thick.
func label_world() -> Vector2:
	var z: IceZone = zone()
	return z.thick_centre() if z != null else Vector2.INF


func _draw_label(view: ChartView) -> void:
	var c: Vector2 = label_world()
	if is_inf(c.x):
		return
	var q: Vector2 = view.world_to_view(c)
	if not Rect2(Vector2.ZERO, view.size).grow(-8.0).has_point(q):
		return
	var ci: Control = view.canvas()
	var f: Font = ChartStyle.font(&"bold")
	var px: int = ChartStyle.LABEL_BIG_PX
	var t: String = tr("CHART_ICE")
	var w: float = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := Vector2(q.x - w * 0.5, q.y + px * 0.36)
	ci.draw_string_outline(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color.WHITE)
	ci.draw_string(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ChartStyle.ICE_LABEL)


## "Ice: thick" or "Ice: scattered" when p is in the zone, else "" (the full chart's info panel).
func text_at(p: Vector2) -> String:
	var z: IceZone = zone()
	if z == null or not z.contains(p):
		return ""
	return tr("CHART_ICE_THICK") if z.thick(p) else tr("CHART_ICE_SCATTERED")
