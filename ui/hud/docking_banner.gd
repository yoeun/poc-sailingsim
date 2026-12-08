class_name DockingBanner
extends HudBox
## The docking banner at the top centre (ticket 23, in the HUD's objective slot; it replaces the
## objective pill while it shows): "A Dock", "A Pick up mooring", "Docking… B Cancel",
## "Casting off…", "A Trade · Hold A Cast off" while docked, and at a marina the berth picker
## "◀ Cargo quay · Fuel dock · Visitor slip ▶" with the choice highlighted (also under the
## docking line while docking there). Reads Hud.docking (DockingSequence.banner_kind()).

const ROW_H: float = 36.0
const TEXT_PX: float = 16.0
const PAD: float = 16.0
const GAP: float = 8.0
const SEP: String = "  ·  "

var kind: StringName = &""

var _rows: Array = []  # each row: Array of [&"text" | &"chip" | &"pick", value, color]


func wanted() -> bool:
	return hud != null and hud.docking != null and hud.docking.banner_kind() != &""


func box_size() -> Vector2:
	var w: float = 0.0
	for row: Array in _rows:
		w = maxf(w, _row_w(row))
	var h: float = maxf(ROW_H, px(TEXT_PX) + 16.0) * maxf(_rows.size(), 1)
	return Vector2(roundf(w + PAD * 2.0), h)


func refresh() -> void:
	_rows.clear()
	var seq: DockingSequence = hud.docking if hud != null else null
	kind = seq.banner_kind() if seq != null else &""
	var t: Color = HudStyle.TEXT
	match kind:
		&"prompt_dock":
			_rows.append([[&"chip", &"engine"], [&"text", tr("BANNER_DOCK"), t]])
		&"prompt_mooring":
			_rows.append([[&"chip", &"engine"], [&"text", tr("BANNER_PICK_UP_MOORING"), t]])
		&"docking", &"casting_off", &"mooring":
			var key: String = {
				&"docking": "BANNER_DOCKING",
				&"casting_off": "BANNER_CASTING_OFF",
				&"mooring": "BANNER_MOORING"
			}[kind]
			_rows.append(
				[
					[&"text", tr(key), HudStyle.GREEN],
					[&"text", "   ", t],
					[&"chip", &"reef_out"],
					[&"text", tr("BANNER_CANCEL"), HudStyle.MUTED]
				]
			)
		&"docked":
			_rows.append(
				[
					[&"chip", &"engine"],
					[&"text", tr("BANNER_TRADE") + SEP + tr("BANNER_HOLD"), t],
					[&"chip", &"engine"],
					[&"text", tr("BANNER_CAST_OFF"), t]
				]
			)
		&"moored":
			_rows.append(
				[
					[&"text", tr("BANNER_MOORED") + SEP + tr("BANNER_HOLD"), t],
					[&"chip", &"engine"],
					[&"text", tr("BANNER_CAST_OFF"), t]
				]
			)
	var gate: MarinaGate = seq.picker() if seq != null else null
	if gate != null and (kind == &"picker" or kind == &"docking"):
		_rows.append(_picker_row(gate))
	var s: Vector2 = box_size()
	if custom_minimum_size != s:
		custom_minimum_size = s
		size = s
	queue_redraw()


func row_count() -> int:
	return _rows.size()


## The plain text of the banner (tests).
func plain_text() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for row: Array in _rows:
		for it: Array in row:
			if it[0] != &"chip":
				parts.append(String(it[1]))
	return " ".join(parts)


func _picker_row(gate: MarinaGate) -> Array:
	var row: Array = [[&"chip", &"anchor"]]
	var names: Array[String] = gate.choice_names()
	for i: int in names.size():
		if i > 0:
			row.append([&"text", SEP, HudStyle.MUTED])
		var on: bool = i == gate.choice
		row.append([&"pick" if on else &"text", names[i], HudStyle.AMBER if on else HudStyle.MUTED])
	row.append([&"chip", &"helm_lock"])
	return row


func _item_w(it: Array) -> float:
	if it[0] == &"chip":
		var w: float = chip_size(it[1]).x
		return w + GAP if w > 0.0 else 0.0
	var k: StringName = &"bold" if it[0] == &"pick" else &"semibold"
	return text_w(String(it[1]), k, TEXT_PX) + (GAP if it[0] == &"pick" else 0.0)


func _row_w(row: Array) -> float:
	var w: float = 0.0
	for it: Array in row:
		w += _item_w(it)
	return w


func _draw() -> void:
	draw_panel(Rect2(Vector2.ZERO, size))
	var rh: float = size.y / maxf(_rows.size(), 1)
	for r: int in _rows.size():
		var row: Array = _rows[r]
		var x: float = roundf((size.x - _row_w(row)) * 0.5)
		var top: float = rh * r
		var bl: float = baseline(top, rh, &"semibold", TEXT_PX)
		for it: Array in row:
			if it[0] == &"chip":
				var w: float = draw_chip(it[1], Vector2(x, top + rh * 0.5))
				x += w + GAP if w > 0.0 else 0.0
				continue
			var k: StringName = &"bold" if it[0] == &"pick" else &"semibold"
			var c: Color = it[2]
			if it[0] == &"pick":
				var tw: float = text_w(String(it[1]), k, TEXT_PX) + GAP
				var pr := Rect2(x - 2.0, top + 5.0, tw, rh - 10.0)
				draw_style_box(HudStyle.panel(Color(1.0, 0.84, 0.42, 0.18), 6), pr)
				x += GAP * 0.5 - 2.0
			x = text(String(it[1]), Vector2(x, bl), k, TEXT_PX, c)
			if it[0] == &"pick":
				x += GAP * 0.5 + 2.0
