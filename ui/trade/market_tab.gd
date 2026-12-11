class_name MarketTab
extends TradePage
## The Market tab (#56): one row per good the dock's market lists: name, "Buy $7.20",
## "Sell $6.10", stock, units aboard. A on Buy buys 1, A on Sell (or X anywhere in the row) sells
## 1; holding repeats every repeat_s. Header: money and the hold ("Hold 240 / 600 kg · 0.80 /
## 2.00 m³"). Refusals ("Not enough money", ...) show on the status line; nothing changes.

const NAME_W: float = 170.0
const BTN_W: float = 150.0
const NUM_W: float = 80.0

var market: Market
var rows: Dictionary = {}  # good_id -> { "buy": Button, "sell": Button, "stock": Label, "held": Label }

var _header: Label


func applies_to(d: DockData) -> bool:
	return Economy.main != null and Economy.main.market_for_dock(d) != null


func buy(good_id: StringName) -> void:
	show_result(econ.buy(market.id, good_id, 1))


func sell(good_id: StringName) -> void:
	show_result(econ.sell(market.id, good_id, 1))


func _build() -> void:
	market = econ.market_for_dock(dock) if econ != null else null
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"separation", 8)
	add_child(box)
	_header = label("", FONT_PX, HudStyle.MUTED)
	box.add_child(_header)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override(&"separation", 12)
	for t: Array in [
		["TRADE_COL_GOOD", NAME_W],
		["TRADE_COL_BUY", BTN_W],
		["TRADE_COL_SELL", BTN_W],
		["TRADE_COL_STOCK", NUM_W],
		["TRADE_COL_ABOARD", NUM_W]
	]:
		var l: Label = label(tr(String(t[0])), SMALL_PX, HudStyle.MUTED)
		l.custom_minimum_size = Vector2(float(t[1]), 0.0)
		cols.add_child(l)
	box.add_child(cols)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", 6)
	scroll.add_child(list)
	if market != null:
		for gid: StringName in market.good_ids():
			var g: Good = econ.good(gid)
			if g == null or g.contract_only:
				continue
			list.add_child(_row(g))
	box.add_child(make_status())


func _row(g: Good) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override(&"separation", 12)
	var name_l: Label = label(tr(g.name_key))
	name_l.custom_minimum_size = Vector2(NAME_W, 0.0)
	r.add_child(name_l)
	var b_buy: Button = button("", BTN_W)
	b_buy.name = "Buy_%s" % g.id
	b_buy.pressed.connect(buy.bind(g.id))
	set_repeat(b_buy, sell.bind(g.id))
	r.add_child(b_buy)
	var b_sell: Button = button("", BTN_W)
	b_sell.name = "Sell_%s" % g.id
	b_sell.pressed.connect(sell.bind(g.id))
	set_repeat(b_sell, sell.bind(g.id))
	r.add_child(b_sell)
	var stock_l: Label = label("")
	stock_l.custom_minimum_size = Vector2(NUM_W, 0.0)
	r.add_child(stock_l)
	var held_l: Label = label("")
	held_l.custom_minimum_size = Vector2(NUM_W, 0.0)
	r.add_child(held_l)
	rows[g.id] = {"buy": b_buy, "sell": b_sell, "stock": stock_l, "held": held_l}
	return r


func refresh() -> void:
	if econ == null or market == null:
		return
	var u: Vector2 = econ.hold_used()
	var cap: Vector2 = econ.hold_capacity()  # #8: this boat type's hold
	_header.text = tr("TRADE_HOLD") % [Economy.money_text(econ.money), u.x, cap.x, u.y, cap.y]
	for gid: Variant in rows:
		var r: Dictionary = rows[gid]
		(r["buy"] as Button).text = tr("TRADE_BUY") % Economy.price_text(market.price(gid))
		(r["sell"] as Button).text = tr("TRADE_SELL") % Economy.price_text(market.sell_price(gid))
		(r["stock"] as Label).text = str(floori(market.stock(gid)))
		(r["held"] as Label).text = str(econ.held(gid))
