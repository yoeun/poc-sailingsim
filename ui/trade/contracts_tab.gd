class_name ContractsTab
extends TradePage
## The Contracts tab (ticket 24): today's offers at this dock (A accepts: the shipper loads the
## cargo free) and the player's active contracts with their deadlines ("Day 3, 18:00 · 41 min").

var offer_buttons: Array[Button] = []

var _offers: VBoxContainer
var _active: VBoxContainer
var _active_title: Label
var _none: Label
var _shown: Array[Contract] = []


func applies_to(d: DockData) -> bool:
	var e: Economy = Economy.main
	return e != null and d != null and (e.market_for_dock(d) != null or not e.active.is_empty())


func accept(c: Contract) -> void:
	var had_focus: bool = _focused_button() != null
	show_result(econ.accept(c))
	if had_focus:
		_focus_first()


func _build() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"separation", 8)
	add_child(box)
	box.add_child(label(tr("TRADE_OFFERS"), SMALL_PX, HudStyle.MUTED))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	box.add_child(scroll)
	_offers = VBoxContainer.new()
	_offers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offers.add_theme_constant_override(&"separation", 6)
	scroll.add_child(_offers)
	_none = label(tr("TRADE_NO_OFFERS"), FONT_PX, HudStyle.MUTED)
	_offers.add_child(_none)
	_active_title = label("", SMALL_PX, HudStyle.MUTED)
	box.add_child(_active_title)
	_active = VBoxContainer.new()
	_active.add_theme_constant_override(&"separation", 2)
	box.add_child(_active)
	box.add_child(make_status())


func refresh() -> void:
	if econ == null:
		return
	var list: Array[Contract] = (
		econ.offers_at(dock.id) if econ.market_for_dock(dock) != null else [] as Array[Contract]
	)
	if list != _shown:
		_rebuild_offers(list)
	for i: int in offer_buttons.size():
		offer_buttons[i].text = offer_text(_shown[i])
	_active_title.text = tr("TRADE_ACTIVE") % [econ.active.size(), econ.cfg.max_active_contracts]
	for c: Node in _active.get_children():
		c.queue_free()
	for c: Contract in econ.active:
		_active.add_child(label(active_text(c), SMALL_PX))


func _rebuild_offers(list: Array[Contract]) -> void:
	_shown = list.duplicate()
	for b: Button in offer_buttons:
		b.queue_free()
	offer_buttons.clear()
	_none.visible = list.is_empty()
	for c: Contract in list:
		var b: Button = button("")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(accept.bind(c))
		_offers.add_child(b)
		offer_buttons.append(b)


func _focus_first() -> void:
	if not offer_buttons.is_empty():
		offer_buttons[0].call_deferred(&"grab_focus")


## "Mail × 12 → Palm Cay · 2.0 nm · $90" and under it "Due Day 1, 18:00 · 41 min · Before dark".
func offer_text(c: Contract) -> String:
	var t: float = c.deadline_if_accepted(Clock.game_time)
	var s: String = (
		tr("TRADE_OFFER")
		% [
			_good_title(c.good),
			c.qty,
			NavUtil.place_name(&"dock", c.to_dock),
			NavUtil.format_distance(c.distance_m),
			Economy.money_text(c.pay),
		]
	)
	s += "\n" + tr("TRADE_DUE") % [Economy.deadline_text(t), Economy.real_minutes_text(t)]
	if c.before_dark:
		s += " · " + tr("TRADE_BEFORE_DARK")
	return s


func active_text(c: Contract) -> String:
	return (
		tr("TRADE_ACTIVE_ROW")
		% [
			_good_title(c.good),
			c.qty,
			NavUtil.place_name(&"dock", c.to_dock),
			Economy.money_text(c.pay),
			Economy.deadline_text(c.deadline),
			Economy.real_minutes_text(c.deadline),
		]
	)


func _good_title(id: StringName) -> String:
	var g: Good = econ.good(id)
	return tr(g.name_key) if g != null else String(id)
