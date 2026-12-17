extends GutTest
## Issue #18: the ice layer on the round depth chart and the full chart: one overlay Callable, a
## texture rebuilt only when the zone's version changes, the colours, the "Ice" label and the
## cursor text on the full chart, and nothing at all without a field.

const FULL_CHART := preload("res://ui/chart/full_chart.tscn")
const DEPTH_CHART := preload("res://ui/hud/depth_chart.tscn")

var _cfg: IceConfig
var _fields: Array[IceField] = []


func before_all() -> void:
	_cfg = load("res://data/ice_config.tres") as IceConfig


func after_each() -> void:
	for f: IceField in _fields:
		f.free()
	_fields.clear()


func _field() -> IceField:
	var r := RegionData.new()
	var f := IceField.new()
	f.setup(r, _cfg)
	f.contact_on = true
	_fields.append(f)
	return f


func _add(f: IceField, at: Vector2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var p: IcePiece = IcePiece.make(IcePiece.Kind.GROWLER, _cfg, rng, at)
	p.grounded = true
	f.pieces.append(p)


## Eight pieces in a clump (thick) and one on its own, 1 km away (scattered).
func _ice_field() -> IceField:
	var f: IceField = _field()
	for i: int in 8:
		_add(f, Vector2(float(i) * 20.0, 0.0))
	_add(f, Vector2(1000.0, 0.0))
	f.rebuild_zone()
	return f


func _count_layers(view: ChartView) -> int:
	var n: int = 0
	for list: Array[Callable] in [view.underlays, view.overlays]:
		for o: Callable in list:
			if o.get_object() is IceLayer:
				n += 1
	return n


func test_the_texture_is_rebuilt_only_when_the_zone_version_changes() -> void:
	var f: IceField = _ice_field()
	var layer := IceLayer.new(f)
	assert_eq(layer.rebuilds, 0)
	layer.sync()
	assert_eq(layer.rebuilds, 1)
	assert_not_null(layer.texture())
	layer.sync()
	layer.sync()
	assert_eq(layer.rebuilds, 1, "the same version: the same texture")
	f.rebuild_zone()
	layer.sync()
	assert_eq(layer.rebuilds, 1, "a rebuild that changes nothing changes nothing")
	_add(f, Vector2(0.0, 2000.0))
	f.rebuild_zone()
	layer.sync()
	assert_eq(layer.rebuilds, 2, "a new zone: a new texture")


func test_the_pixels_are_scattered_or_thick_colours_and_the_edge_is_a_line() -> void:
	var f: IceField = _ice_field()
	var layer := IceLayer.new(f)
	layer.sync()
	var img: Image = layer.image()
	var z: IceZone = f.zone
	assert_eq(img.get_size(), Vector2i(z.size_cells()))
	var n_fill: int = 0
	var n_thick: int = 0
	for cy: int in z.rows:
		for cx: int in z.size_cells().x:
			var s: int = z.state(cx, cy)
			var px: Color = img.get_pixel(cx, cy)
			if s == 0:
				assert_eq(px.a, 0.0, "clear water is transparent")
				continue
			var want: Color = ChartStyle.ICE_THICK if s == 2 else ChartStyle.ICE_FILL
			var tag: String = "cell %d,%d" % [cx, cy]
			assert_almost_eq(float(px.r8), float(want.r8), 1.0, tag)
			assert_almost_eq(float(px.g8), float(want.g8), 1.0, tag)
			assert_almost_eq(float(px.b8), float(want.b8), 1.0, tag)
			assert_almost_eq(float(px.a8), float(want.a8), 1.0, tag)
			if s == 2:
				n_thick += 1
			else:
				n_fill += 1
	assert_gt(n_fill, 0)
	assert_gt(n_thick, 0)
	assert_almost_eq(ChartStyle.ICE_FILL.a, 0.35, 1e-6)
	assert_almost_eq(ChartStyle.ICE_THICK.a, 0.6, 1e-6)
	# The edge: a closed line round the zone, along its outer cell borders, with rounded corners.
	var lines: Array[PackedVector2Array] = layer.outline()
	assert_gt(lines.size(), 0, "an edge line")
	var points: int = 0
	var size: Vector2i = z.size_cells()
	for line: PackedVector2Array in lines:
		points += line.size()
		for p: Vector2 in line:
			assert_between(p.x, -0.01, float(size.x) + 0.01)
			assert_between(p.y, -0.01, float(size.y) + 0.01)
	assert_gt(points, 40, "rounded: more points than the cell corners")
	var longest: PackedVector2Array = lines[0]
	for line: PackedVector2Array in lines:
		if line.size() > longest.size():
			longest = line
	assert_eq(longest[0], longest[longest.size() - 1], "the zone's outline is closed")


func test_an_empty_zone_builds_nothing() -> void:
	var f: IceField = _field()
	f.contact_on = false
	_add(f, Vector2.ZERO)
	f.rebuild_zone()
	var layer := IceLayer.new(f)
	layer.sync()
	assert_eq(layer.rebuilds, 0)
	assert_null(layer.texture())


func test_without_a_field_the_layer_does_nothing() -> void:
	var layer := IceLayer.new(null)
	layer.sync()
	assert_eq(layer.rebuilds, 0)
	assert_null(layer.texture())
	assert_eq(layer.text_at(Vector2.ZERO), "")
	assert_eq(layer.label_world(), Vector2.INF)
	var v := ChartView.new()
	v.overlays.append(layer.draw)
	add_child_autofree(v)
	v.size = Vector2(300, 300)
	await wait_process_frames(3)
	assert_eq(layer.draws, 0)


func test_the_layer_draws_in_a_chart_and_only_what_is_in_view() -> void:
	var f: IceField = _ice_field()
	var layer := IceLayer.new(f)
	var v := ChartView.new()
	v.overlays.append(layer.draw)
	add_child_autofree(v)
	v.size = Vector2(300, 300)
	v.m_per_px = 4.0
	v.center = Vector2(100.0, 0.0)
	await wait_process_frames(3)
	assert_gt(layer.draws, 0, "drawn with the ice in view")
	var d0: int = layer.draws
	v.center = Vector2(100000.0, 100000.0)
	await wait_process_frames(3)
	assert_eq(layer.draws, d0, "not drawn with the zone far out of view")
	assert_eq(layer.rebuilds, 1)


func test_the_ice_text_is_thick_scattered_or_nothing() -> void:
	var f: IceField = _ice_field()
	var layer := IceLayer.new(f)
	assert_eq(layer.text_at(Vector2(70.0, 0.0)), tr("CHART_ICE_THICK"))
	assert_eq(layer.text_at(Vector2(1000.0, 0.0)), tr("CHART_ICE_SCATTERED"))
	assert_eq(layer.text_at(Vector2(500.0, 0.0)), "")
	assert_eq(tr("CHART_ICE"), "Ice")
	assert_eq(tr("CHART_ICE_THICK"), "Ice: thick")
	assert_eq(tr("CHART_ICE_SCATTERED"), "Ice: scattered")


func test_the_label_is_at_the_thick_cluster_and_never_at_a_single_piece() -> void:
	var f: IceField = _ice_field()
	var layer := IceLayer.new(f)
	assert_lt(layer.label_world().distance_to(Vector2(70.0, 0.0)), 100.0)
	var g: IceField = _field()
	_add(g, Vector2.ZERO)
	g.rebuild_zone()
	assert_eq(IceLayer.new(g).label_world(), Vector2.INF, "scattered ice only: no label")


func test_the_depth_chart_gets_the_layer_only_with_a_field() -> void:
	var dc := DEPTH_CHART.instantiate() as DepthChart
	add_child_autofree(dc)
	assert_eq(_count_layers(dc.chart), 0, "no field, no layer")
	assert_false(IceLayer.in_overlays(dc.chart))
	var f: IceField = _ice_field()
	dc.set_ice_field(f)
	assert_eq(_count_layers(dc.chart), 1)
	dc.set_ice_field(f)
	assert_eq(_count_layers(dc.chart), 1, "never twice")
	assert_true(IceLayer.in_overlays(dc.chart))
	assert_false(dc.ice_layer.show_label, "no label on the round chart")
	dc.set_ice_field(null)
	assert_eq(_count_layers(dc.chart), 0)
	assert_null(dc.ice_layer)


func test_a_field_set_before_the_chart_is_ready_is_picked_up() -> void:
	var dc := DEPTH_CHART.instantiate() as DepthChart
	dc.set_ice_field(_ice_field())
	add_child_autofree(dc)
	assert_eq(_count_layers(dc.chart), 1)


func test_the_full_chart_gets_the_layer_label_and_cursor_text() -> void:
	var fc := FULL_CHART.instantiate() as FullChart
	add_child_autofree(fc)
	assert_eq(_count_layers(fc.chart), 0)
	assert_eq(fc.ice_line(), "")
	var f: IceField = _ice_field()
	fc.set_ice_field(f)
	assert_eq(_count_layers(fc.chart), 1)
	fc.set_ice_field(f)
	assert_eq(_count_layers(fc.chart), 1)
	assert_true(fc.ice_layer.show_label, "the Ice label is the full chart's")
	fc.cursor_world = Vector2(70.0, 0.0)
	assert_eq(fc.ice_line(), tr("CHART_ICE_THICK"))
	fc.cursor_world = Vector2(1000.0, 0.0)
	assert_eq(fc.ice_line(), tr("CHART_ICE_SCATTERED"))
	fc.cursor_world = Vector2(500.0, 0.0)
	assert_eq(fc.ice_line(), "")
	fc.set_ice_field(null)
	assert_eq(_count_layers(fc.chart), 0)
	fc.cursor_world = Vector2(70.0, 0.0)
	assert_eq(fc.ice_line(), "")


func test_the_info_panel_is_taller_over_ice_and_unchanged_without() -> void:
	var fc := FULL_CHART.instantiate() as FullChart
	add_child_autofree(fc)
	var plain: float = fc.info_height()
	fc.set_ice_field(_ice_field())
	fc.cursor_world = Vector2(500.0, 0.0)
	assert_eq(fc.info_height(), plain, "over clear water: as before")
	fc.cursor_world = Vector2(70.0, 0.0)
	assert_eq(
		fc.info_height(),
		plain + FullChart.INFO_MARK_GAP + FullChart.INFO_LINE,
		"one line more over ice"
	)


func test_the_layer_is_drawn_under_the_boat_and_the_other_overlays() -> void:
	var f: IceField = _ice_field()
	var fc := FULL_CHART.instantiate() as FullChart
	add_child_autofree(fc)
	var before: Array[Callable] = fc.chart.overlays.duplicate()
	var under: int = fc.chart.underlays.size()  # #120: the wind streaks are one already
	fc.set_ice_field(f)
	assert_eq(fc.chart.overlays, before, "the other overlays are as they were")
	assert_eq(fc.chart.underlays.size(), under + 1)
	# One chart, a marker overlay and the ice underlay: the underlay draws first, and the boat
	# (a built-in layer) after it.
	var order: Array[String] = []
	var v := ChartView.new()
	v.underlays.append(func(_v: ChartView) -> void: order.append("under"))
	v.overlays.append(func(_v: ChartView) -> void: order.append("over"))
	add_child_autofree(v)
	v.size = Vector2(100, 100)
	await wait_process_frames(3)
	assert_gt(order.size(), 1)
	assert_eq(order[0], "under")
	assert_eq(order[1], "over")


## Pins every cell to where it is drawn: the layer's texture transform, applied to a texel's
## centre, is where the view puts the cell's world centre, and a pixel is ice exactly where
## the zone contains the world point under it. An L-shaped zone (long in x, then long in z, one
## clump thick) so that a flipped row order or a swapped axis fails.
func _check_drawn_where_it_is(rotation: float, m_per_px: float) -> void:
	var at: String = "rotation %.1f" % rotation
	var f: IceField = _field()
	for i: int in 5:
		_add(f, Vector2(float(i) * 150.0, 0.0))
	for i: int in 4:
		_add(f, Vector2(0.0, 300.0 + float(i) * 200.0))
	for i: int in 7:
		_add(f, Vector2(600.0 + float(i) * 10.0, 40.0))
	f.rebuild_zone()
	var z: IceZone = f.zone
	var layer := IceLayer.new(f)
	layer.sync()
	var v := ChartView.new()
	v.size = Vector2(500.0, 400.0)
	v.center = Vector2(250.0, 450.0)
	v.m_per_px = m_per_px
	v.rotation_rad = rotation
	var t: Transform2D = layer.transform_for(v, z)
	var img: Image = layer.image()
	var checked: int = 0
	for cy: int in z.rows:
		for cx: int in z.size_cells().x:
			if z.state(cx, cy) == 0:
				continue
			var centre: Vector2 = z.cell_origin() + (Vector2(cx, cy) + Vector2(0.5, 0.5)) * z.grid_m
			var want: Vector2 = v.world_to_view(centre)
			var got: Vector2 = t * (Vector2(cx, cy) + Vector2(0.5, 0.5))
			assert_almost_eq(got.x, want.x, 1e-3, "%s: cell %d,%d x" % [at, cx, cy])
			assert_almost_eq(got.y, want.y, 1e-3, "%s: cell %d,%d y" % [at, cx, cy])
			assert_true(z.contains(centre), "%s: cell %d,%d in the zone" % [at, cx, cy])
			checked += 1
	assert_gt(checked, 100, "%s: cells checked" % at)
	# The other way round: world point -> view -> texel -> pixel, against contains(world).
	var inv: Transform2D = t.affine_inverse()
	var mismatches: int = 0
	var seen_ice: int = 0
	for gy: int in 60:
		for gx: int in 70:
			var w := Vector2(-200.0 + gx * 17.3, -200.0 + gy * 21.7)
			var texel: Vector2 = inv * v.world_to_view(w)
			var px: int = floori(texel.x)
			var py: int = floori(texel.y)
			var is_ice: bool = false
			if px >= 0 and py >= 0 and px < img.get_width() and py < img.get_height():
				is_ice = img.get_pixel(px, py).a > 0.0
			if is_ice != z.contains(w):
				mismatches += 1
			if is_ice:
				seen_ice += 1
	assert_eq(
		mismatches, 0, "%s: pixels are ice exactly where the zone contains the world point" % at
	)
	assert_gt(seen_ice, 100, "%s: ice pixels seen" % at)
	v.free()


func test_cells_are_drawn_where_they_are_north_up_and_rotated() -> void:
	_check_drawn_where_it_is(0.0, 3.0)
	_check_drawn_where_it_is(0.7, 3.0)


func test_the_edge_has_teeth_pointing_into_the_ice_and_a_colour_unlike_the_contours() -> void:
	# A 6 x 6 grid, ice in cells 2..3 on both axes: its outline is the square (2, 2) to (4, 4).
	var drawn := PackedByteArray()
	drawn.resize(36)
	for cy: int in [2, 3]:
		for cx: int in [2, 3]:
			drawn[cy * 6 + cx] = 1
	var line := PackedVector2Array(
		[Vector2(2, 2), Vector2(2, 3), Vector2(2, 4), Vector2(3, 4), Vector2(4, 4), Vector2(2, 2)]
	)
	var lines: Array[PackedVector2Array] = [line]
	var norms: Array[PackedVector2Array] = IceLayer._inward(lines, drawn, Vector2i(6, 6))
	assert_eq(norms[0].size(), line.size())
	assert_gt(norms[0][1].x, 0.9, "on the left side the teeth point right, into the ice")
	assert_gt(norms[0][3].y, -1.1)
	assert_lt(norms[0][3].y, -0.9, "on the bottom side they point up (smaller y), into the ice")
	var edge: Color = ChartStyle.ICE_EDGE
	assert_gt(edge.r - edge.b, 0.4, "a red limit, not a blue contour")


func test_clear_pixels_carry_the_edge_colour_at_alpha_zero() -> void:
	var f: IceField = _ice_field()
	var layer := IceLayer.new(f)
	layer.sync()
	var img: Image = layer.image()
	var z: IceZone = f.zone
	var clear: int = 0
	for cy: int in z.rows:
		for cx: int in z.size_cells().x:
			if z.state(cx, cy) != 0:
				continue
			var px: Color = img.get_pixel(cx, cy)
			assert_eq(px.a8, 0)
			assert_almost_eq(
				float(px.r8),
				float(ChartStyle.ICE_EDGE.r8),
				1.0,
				"no black halo under linear filtering"
			)
			assert_almost_eq(float(px.g8), float(ChartStyle.ICE_EDGE.g8), 1.0)
			assert_almost_eq(float(px.b8), float(ChartStyle.ICE_EDGE.b8), 1.0)
			clear += 1
	assert_gt(clear, 100)
