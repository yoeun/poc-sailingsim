class_name ChartView
extends Control
## Draws the nautical chart of the loaded region (ticket 20) for a centre, scale and rotation:
## the baked base layer (ChartBaseBaker), soundings, symbols and island names (ChartData), then
## the live layers: track, anchor and swing circle, the boat, then `overlays`. Text and symbols
## stay upright whatever the rotation. Used by the round depth chart, the full chart (ticket 21)
## and the anchoring zoom, so a shoal is in the same place in all of them.
## Everything is drawn on an inner canvas (canvas()); `circular` masks it to a circle with an
## anti-aliased edge (this Control draws the mask and clips its children to it).

## Inside a Control "Anchor" names Control.Anchor, so the boat's Anchor class goes by this.
const BoatAnchor := preload("res://boat/anchor.gd")
var center: Vector2  # world x, z at the view centre
var m_per_px: float = 4.0  # metres per screen pixel
var rotation_rad: float = 0.0  # 0 = north up; boat-up uses -psi so the bow points up
var circular: bool = false:  # mask to a circle (depth chart)
	set(v):
		circular = v
		_apply_mask()
var show_wind_lines: bool = false  # ticket 21 draws them
## func(view: ChartView) -> void, called in the draw after the built-in live layers; draw on
## view.canvas() (the inner canvas item that is drawing).
var overlays: Array[Callable] = []
var physics: BoatPhysics  # boat position and heading; null = no boat icon
var anchor: BoatAnchor  # drop spot and swing circle while not UP; null = none
var track: TrackRecorder  # null = no track
var show_base: bool = true

var data: ChartData
var base: ImageTexture
var _region: RegionData
var _canvas: Control


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas = Control.new()
	_canvas.name = "Canvas"
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_canvas.draw.connect(_draw_chart)
	add_child(_canvas, false, Node.INTERNAL_MODE_FRONT)
	_apply_mask()


func _apply_mask() -> void:
	clip_children = CanvasItem.CLIP_CHILDREN_ONLY if circular else CanvasItem.CLIP_CHILDREN_DISABLED
	clip_contents = not circular
	queue_redraw()


## The canvas item the chart is drawn on (overlays draw here).
func canvas() -> Control:
	return _canvas


func _process(_delta: float) -> void:
	refresh()


## Picks up a newly loaded region (baking its base layer once) and redraws.
func refresh() -> void:
	if Seabed.region != _region or (data == null and Seabed.region != null):
		_region = Seabed.region
		data = ChartData.for_region(_region) if _region != null else null
		base = ChartBaseBaker.atlas_for(_region, self) if _region != null else null
	_canvas.queue_redraw()


func _draw() -> void:
	if circular:
		var r: float = minf(size.x, size.y) * 0.5
		draw_circle(size * 0.5, r, Color.WHITE, true, -1.0, true)


func world_to_view(p: Vector2) -> Vector2:
	return (p - center).rotated(rotation_rad) / m_per_px + size * 0.5


func view_to_world(q: Vector2) -> Vector2:
	return ((q - size * 0.5) * m_per_px).rotated(-rotation_rad) + center


## Radius (view px) of what is visible around the centre.
func view_radius_px() -> float:
	return minf(size.x, size.y) * 0.5 if circular else size.length() * 0.5


## World rectangle that bounds everything visible.
func visible_world_rect() -> Rect2:
	var r: float = view_radius_px() * m_per_px
	return Rect2(center - Vector2(r, r), Vector2(r, r) * 2.0)


func _visible(q: Vector2, margin: float) -> bool:
	if circular:
		return q.distance_to(size * 0.5) <= view_radius_px() + margin
	return Rect2(Vector2.ZERO, size).grow(margin).has_point(q)


func _draw_chart() -> void:
	var ci: Control = _canvas
	if circular:
		ci.draw_circle(size * 0.5, view_radius_px(), ChartStyle.BANDS[-1])
	else:
		ci.draw_rect(Rect2(Vector2.ZERO, size), ChartStyle.BANDS[-1])
	if show_base and base != null:
		_draw_base(ci)
	if data != null:
		# Text and symbols never overlap: labels, symbols and the boat take their space first,
		# then soundings, shallowest first, only where they fit.
		var taken: Array[Rect2] = []
		if physics != null:
			var bq: Vector2 = world_to_view(physics.pos)
			taken.append(Rect2(bq - Vector2(12, 12), Vector2(24, 24)))
		taken.append_array(_label_rects())
		_draw_symbols(ci, taken)
		_draw_soundings(ci, taken)
		_draw_labels(ci, taken)
	_draw_track(ci)
	_draw_anchor(ci)
	if physics != null:
		ChartSymbols.boat(ci, world_to_view(physics.pos), physics.heading + rotation_rad)
	for o: Callable in overlays:
		if o.is_valid():
			o.call(self)


func _draw_base(ci: Control) -> void:
	var rr: Rect2 = Seabed.rect()
	var k: float = ChartBaseBaker.ATLAS_M_PER_PX
	var tex_size: Vector2 = base.get_size()
	var vis: Rect2 = visible_world_rect().intersection(rr)
	if not vis.has_area():
		return
	# The atlas texels covering the visible rectangle, drawn under an atlas -> view transform.
	var src := Rect2((vis.position - rr.position) / k, vis.size / k)
	src = Rect2(src.position.floor(), src.end.ceil() - src.position.floor()).intersection(
		Rect2(Vector2.ZERO, tex_size)
	)
	ci.draw_set_transform_matrix(base_transform())
	ci.draw_texture_rect_region(base, src, src)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


## Atlas pixel coordinates -> view pixels (the base layer's draw transform).
func base_transform() -> Transform2D:
	var s: float = ChartBaseBaker.ATLAS_M_PER_PX / m_per_px
	var origin_v: Vector2 = world_to_view(Seabed.rect().position)
	return Transform2D(rotation_rad, Vector2(s, s), 0.0, origin_v)


func _draw_soundings(ci: Control, taken: Array[Rect2]) -> void:
	var lv: int = ChartData.level_for(m_per_px)
	var list: Array[Dictionary] = data.soundings(lv)
	var f: Font = ChartStyle.italic()
	var px: int = ChartStyle.SOUNDING_PX
	var idx: Array[int] = []
	for i: int in data.soundings_in(lv, visible_world_rect()):
		if _visible(world_to_view(list[i]["p"]), -6.0):
			idx.append(i)
	idx.sort_custom(
		func(a: int, b: int) -> bool: return float(list[a]["depth"]) < float(list[b]["depth"])
	)
	for i: int in idx:
		var e: Dictionary = list[i]
		var q: Vector2 = world_to_view(e["p"])
		var t: String = ChartStyle.sounding_text(float(e["depth"]))
		var w: float = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var r := Rect2(q + Vector2(-w * 0.5 - 1.0, -px * 0.5), Vector2(w + 2.0, px))
		if _overlaps(r, taken):
			continue
		taken.append(r)
		ci.draw_string(
			f,
			q + Vector2(-w * 0.5, px * 0.35),
			t,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			px,
			ChartStyle.SOUNDING
		)


static func _overlaps(r: Rect2, taken: Array[Rect2]) -> bool:
	for o: Rect2 in taken:
		if o.intersects(r):
			return true
	return false


func _draw_symbols(ci: Control, taken: Array[Rect2]) -> void:
	var lights: bool = m_per_px < ChartStyle.LIGHT_TEXT_MAX_M_PER_PX
	var f: Font = ChartStyle.font(&"medium")
	for e: Dictionary in data.symbols:
		var q: Vector2 = world_to_view(e["p"])
		if not _visible(q, 12.0):
			continue
		ChartSymbols.draw_symbol(ci, e, q, rotation_rad)
		taken.append(Rect2(q - Vector2(9, 9), Vector2(18, 18)))
		var light: String = String(e.get("light", ""))
		if lights and light != "":
			var lp: int = ChartStyle.LIGHT_TEXT_PX
			var at: Vector2 = q + Vector2(10.0, 14.0)
			var w: float = f.get_string_size(light, HORIZONTAL_ALIGNMENT_LEFT, -1, lp).x
			taken.append(Rect2(at - Vector2(0, lp), Vector2(w, lp + 2)))
			ci.draw_string(
				f, at, light, HORIZONTAL_ALIGNMENT_LEFT, -1, lp, ChartStyle.MAGENTA.darkened(0.25)
			)


## Island names (drawn last, on top); their space is reserved before the soundings.
func _draw_labels(ci: Control, _taken: Array[Rect2]) -> void:
	var f: Font = ChartStyle.font(&"bold")
	for e: Dictionary in data.labels:
		var r: Rect2 = _label_rect(e, f)
		if not _visible(r.get_center(), r.size.x * 0.5):
			continue
		var px: int = int(e["size"])
		var at: Vector2 = r.position + Vector2(2.0, px * 0.95)
		var t: String = String(e["text"])
		ci.draw_string_outline(
			f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 3, Color(1.0, 1.0, 1.0, 0.55)
		)
		ci.draw_string(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ChartStyle.LABEL)


## Where an island's name goes: centred just below the island (screen down, whatever the
## rotation), kept inside a rectangular view.
func _label_rect(e: Dictionary, f: Font) -> Rect2:
	var px: int = int(e["size"])
	var w: float = f.get_string_size(String(e["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 4.0
	var q: Vector2 = world_to_view(e["p"])
	var below: float = float(e.get("radius", 0.0)) / m_per_px + 3.0
	var r := Rect2(Vector2(q.x - w * 0.5, q.y + below), Vector2(w, px * 1.2))
	if not circular and r.position.x < 2.0:
		r.position.x = 2.0
	elif not circular and r.end.x > size.x - 2.0:
		r.position.x = size.x - 2.0 - w
	return r


## View rectangles of the island names (reserved before soundings are placed).
func _label_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var f: Font = ChartStyle.font(&"bold")
	for e: Dictionary in data.labels:
		out.append(_label_rect(e, f))
	return out


func _draw_track(ci: Control) -> void:
	if track == null:
		return
	var r: float = ChartStyle.TRACK_DOT_PX
	for p: Vector2 in track.points:
		var q: Vector2 = world_to_view(p)
		if _visible(q, r):
			ci.draw_circle(q, r, ChartStyle.TRACK, true, -1.0, true)


func _draw_anchor(ci: Control) -> void:
	if anchor == null or anchor.state == BoatAnchor.State.UP:
		return
	var q: Vector2 = world_to_view(anchor.anchor_pos)
	ChartSymbols.dashed_circle(
		ci, q, anchor.swing_radius() / m_per_px, ChartStyle.ANCHOR, ChartStyle.SWING_PX
	)
	ChartSymbols.anchor_glyph(ci, q, ChartStyle.ANCHOR, 1.0)
