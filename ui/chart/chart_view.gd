class_name ChartView
extends Control
## Draws the nautical chart of the loaded region (#52) for a centre, scale and rotation:
## the baked base layer (ChartBaseBaker), `underlays`, soundings, symbols and island names
## (ChartData), then the live layers: track, anchor and swing circle, the boat, then `overlays`.
## Text and symbols stay upright whatever the rotation. Used by the round depth chart, the full chart (#53)
## and the anchoring zoom, so a shoal is in the same place in all of them.
## Everything is drawn on an inner canvas (canvas()); `circular` masks it to a circle with an
## anti-aliased edge (this Control draws the mask and clips its children to it).

signal redrawn  # #117: the chart will be drawn again this frame

## Inside a Control "Anchor" names Control.Anchor, so the boat's Anchor class goes by this.
const BoatAnchor := preload("res://boat/anchor.gd")
## Label priorities (#112): a lower number is placed first and wins a collision.
const PRIO_ISLAND: int = 0
const PRIO_HARBOUR: int = 1
const PRIO_LIGHTHOUSE: int = 2
const PRIO_NUMBER: int = 3
const PRIO_BUOY: int = 4
const NUMBER_PX: int = 11  # mark numbers, legible on the 200 px round chart
const BOAT_HALF := Vector2(12.0, 12.0)
const SYMBOL_HALF := Vector2(9.0, 9.0)
var center: Vector2  # world x, z at the view centre
var m_per_px: float = 4.0  # metres per screen pixel
var rotation_rad: float = 0.0  # 0 = north up; boat-up uses -psi so the bow points up
var circular: bool = false:  # mask to a circle (depth chart)
	set(v):
		circular = v
		_apply_mask()
var show_wind_lines: bool = false  # #53 draws them
## func(view: ChartView) -> void, called in the draw after the built-in live layers; draw on
## view.canvas() (the inner canvas item that is drawing).
var overlays: Array[Callable] = []
## Same signature, called right after the base layer, under every sounding, symbol, label, the
## track, boat and `overlays` (#18: the ice zone, so it never tints the boat or the course line;
## #120: the wind streaks).
var underlays: Array[Callable] = []
var physics: BoatPhysics  # boat position and heading; null = no boat icon
var anchor: BoatAnchor  # drop spot and swing circle while not UP; null = none
var track: TrackRecorder  # null = no track
var show_base: bool = true
## Issue #117: > 0 = redraw at most this many times a second, but at once when the region or the
## scale changes; 0 = every frame.
var redraw_hz: float = 0.0

## Issue #112: view rects labels keep clear of (the depth chart's depth number and N badge).
var reserved: Array[Rect2] = []
## The labels the last draw placed (place_labels()); the layout test reads their rects.
var placed_labels: Array[Dictionary] = []

var data: ChartData
var base: ImageTexture
var _region: RegionData
var _canvas: Control
var _since_s: float = 0.0  # since the last redraw
var _drawn_m_per_px: float = NAN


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


func _process(delta: float) -> void:
	_since_s += delta
	if (
		redraw_hz <= 0.0
		or _since_s >= 1.0 / redraw_hz - 1e-4
		or m_per_px != _drawn_m_per_px
		or Seabed.region != _region
	):
		refresh()


## Picks up a newly loaded region (baking its base layer once) and redraws.
func refresh() -> void:
	if Seabed.region != _region or (data == null and Seabed.region != null):
		_region = Seabed.region
		data = ChartData.for_region(_region) if _region != null else null
		base = ChartBaseBaker.atlas_for(_region, self) if _region != null else null
	_since_s = 0.0
	_drawn_m_per_px = m_per_px
	_canvas.queue_redraw()
	redrawn.emit()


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
	_call_layers(underlays)
	placed_labels = []
	if data != null:
		# Text and symbols never overlap (#112): the boat, the symbols and `reserved` take
		# their space first, then the labels by priority (a label that fits nowhere is hidden),
		# then the soundings, shallowest first, only where they fit.
		placed_labels = place_labels()
		var taken: Array[Rect2] = _symbol_space()
		for l: Dictionary in placed_labels:
			taken.append(l["rect"])
		_draw_symbols(ci)
		_draw_soundings(ci, taken)
		_draw_labels(ci, placed_labels)
	_draw_track(ci)
	_draw_anchor(ci)
	if physics != null:
		ChartSymbols.boat(ci, world_to_view(physics.pos), physics.heading + rotation_rad)
	_call_layers(overlays)


func _call_layers(layers: Array[Callable]) -> void:
	for o: Callable in layers:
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


func _draw_symbols(ci: Control) -> void:
	for e: Dictionary in data.symbols:
		var q: Vector2 = world_to_view(e["p"])
		if _visible(q, 12.0):
			ChartSymbols.draw_symbol(ci, e, q, rotation_rad, false)


## The boat icon, the visible symbols and `reserved`: the space labels keep clear of.
func _symbol_space() -> Array[Rect2]:
	var out: Array[Rect2] = reserved.duplicate()
	if physics != null:
		var bq: Vector2 = world_to_view(physics.pos)
		out.append(Rect2(bq - BOAT_HALF, BOAT_HALF * 2.0))
	if data == null:
		return out
	for e: Dictionary in data.symbols:
		var q: Vector2 = world_to_view(e["p"])
		if _visible(q, 12.0):
			out.append(Rect2(q - SYMBOL_HALF, SYMBOL_HALF * 2.0))
	return out


## Every label this view would print, in priority order (#112): island names, harbour
## names, lighthouse lights, mark numbers, then the other marks' lights. Each is
## { "text", "font", "px", "color", "outline", "prio", "rects": candidate rects, first preferred,
## "island": bool }.
func label_candidates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if data == null:
		return out
	var bold: Font = ChartStyle.font(&"bold")
	for e: Dictionary in data.labels:
		var px: int = int(e["size"])
		var t: String = String(e["text"])
		var w: float = bold.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 4.0
		var sz := Vector2(w, px * 1.2)
		var q: Vector2 = world_to_view(e["p"])
		var gap: float = float(e.get("radius", 0.0)) / m_per_px + 3.0
		var rects: Array[Rect2] = [
			Rect2(Vector2(q.x - w * 0.5, q.y + gap), sz),  # below the island (the usual place)
			Rect2(Vector2(q.x - w * 0.5, q.y - gap - sz.y), sz),
			Rect2(Vector2(q.x + gap, q.y - sz.y * 0.5), sz),
			Rect2(Vector2(q.x - gap - w, q.y - sz.y * 0.5), sz),
		]
		var keep: Array[Rect2] = []
		for r: Rect2 in rects:
			keep.append(_clamp_rect(r))
		var prio: int = PRIO_HARBOUR if bool(e.get("harbour", false)) else PRIO_ISLAND
		out.append(_candidate(t, bold, px, ChartStyle.LABEL, prio, keep, true))
	var lights: bool = m_per_px < ChartStyle.LIGHT_TEXT_MAX_M_PER_PX
	var medium: Font = ChartStyle.font(&"medium")
	var num: Font = ChartStyle.font(&"num_semibold")
	for e: Dictionary in data.symbols:
		var q: Vector2 = world_to_view(e["p"])
		if not _visible(q, 12.0):
			continue
		var kind: StringName = StringName(e["kind"])
		var number: String = ChartSymbols.number_text(e)
		if number != "":
			out.append(
				_candidate(
					number,
					num,
					NUMBER_PX,
					ChartSymbols.number_color(kind),
					PRIO_NUMBER,
					_around(q, num, number, NUMBER_PX),
					false
				)
			)
		var light: String = String(e.get("light", ""))
		if not lights or light == "":
			continue
		var lighthouse: bool = kind in [&"lighthouse", &"breakwater_light"]
		# The round chart prints a numbered mark's number only; its light is for the full chart.
		if circular and number != "":
			continue
		out.append(
			_candidate(
				light,
				medium,
				ChartStyle.LIGHT_TEXT_PX,
				ChartStyle.MAGENTA.darkened(0.25),
				PRIO_LIGHTHOUSE if lighthouse else PRIO_BUOY,
				_around(q, medium, light, ChartStyle.LIGHT_TEXT_PX),
				false
			)
		)
	# stable sort by priority (sort_custom is not stable): data order breaks ties
	for i: int in out.size():
		out[i]["order"] = i
	out.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if int(a["prio"]) != int(b["prio"]):
				return int(a["prio"]) < int(b["prio"])
			return int(a["order"]) < int(b["order"])
	)
	return out


static func _candidate(
	t: String, f: Font, px: int, col: Color, prio: int, rects: Array[Rect2], island: bool
) -> Dictionary:
	return {
		"text": t,
		"font": f,
		"px": px,
		"color": col,
		"prio": prio,
		"rects": rects,
		"island": island,
	}


## A mark label's places beside its symbol: right (the usual place), left, below, above.
func _around(q: Vector2, f: Font, t: String, px: int) -> Array[Rect2]:
	var w: float = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 2.0
	var sz := Vector2(w, px + 2.0)
	var h: Vector2 = SYMBOL_HALF
	return [
		Rect2(Vector2(q.x + h.x, q.y - sz.y * 0.5), sz),
		Rect2(Vector2(q.x - h.x - w, q.y - sz.y * 0.5), sz),
		Rect2(Vector2(q.x - w * 0.5, q.y + h.y), sz),
		Rect2(Vector2(q.x - w * 0.5, q.y - h.y - sz.y), sz),
	]


## A rectangular view keeps island names inside its sides.
func _clamp_rect(r: Rect2) -> Rect2:
	if circular:
		return r
	if r.position.x < 2.0:
		r.position.x = 2.0
	elif r.end.x > size.x - 2.0:
		r.position.x = size.x - 2.0 - r.size.x
	return r


## Places the labels (#112): in priority order, each at its first candidate place that
## is on the chart and clear of the labels placed before it, the boat icon and `reserved`
## (mark labels also keep clear of the symbols); a label with no such place is hidden. Returns
## the placed ones: the candidate entries plus "rect".
func place_labels() -> Array[Dictionary]:
	var placed: Array[Dictionary] = []
	var hard: Array[Rect2] = reserved.duplicate()
	if physics != null:
		var bq: Vector2 = world_to_view(physics.pos)
		hard.append(Rect2(bq - BOAT_HALF, BOAT_HALF * 2.0))
	var syms: Array[Rect2] = _symbol_space().slice(hard.size())
	var used: Array[Rect2] = []
	for c: Dictionary in label_candidates():
		var island: bool = bool(c["island"])
		for r: Rect2 in c["rects"] as Array[Rect2]:
			if not _label_on_view(r, island):
				continue
			if _overlaps(r, hard) or _overlaps(r, used):
				continue
			if not island and _overlaps(r, syms):
				continue
			used.append(r)
			var p: Dictionary = c.duplicate()
			p["rect"] = r
			placed.append(p)
			break
	return placed


## Labels show only when wholly inside a round chart; on a rectangular one island names may run
## past the edge while their middle is on it.
func _label_on_view(r: Rect2, island: bool) -> bool:
	if island and not circular:
		return _visible(r.get_center(), r.size.x * 0.5)
	if circular:  # inside the circle (an island name cut by the rim reads badly)
		var c: Vector2 = size * 0.5
		var rr: float = view_radius_px() - 2.0
		for p: Vector2 in [
			r.position, r.end, Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y)
		]:
			if p.distance_to(c) > rr:
				return false
		return true
	return Rect2(Vector2.ZERO, size).encloses(r)


## Draws the placed labels (on top of the symbols and soundings).
func _draw_labels(ci: Control, placed: Array[Dictionary]) -> void:
	for l: Dictionary in placed:
		var r: Rect2 = l["rect"]
		var f: Font = l["font"]
		var px: int = int(l["px"])
		var t: String = String(l["text"])
		var at: Vector2
		var outline: int = 3
		if bool(l["island"]):
			at = r.position + Vector2(2.0, px * 0.95)
		else:
			at = r.position + Vector2(1.0, (r.size.y + f.get_ascent(px) - f.get_descent(px)) * 0.5)
			outline = 2
		ci.draw_string_outline(
			f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, outline, Color(1.0, 1.0, 1.0, 0.55)
		)
		ci.draw_string(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, l["color"])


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
