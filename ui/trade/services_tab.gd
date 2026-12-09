class_name ServicesTab
extends TradePage
## The Services tab (ticket 24): fuel ("Fill up (32 L, $64)", "+10 L") and hull repair ("Repair
## hull (18%): $54", greyed at 0%) where the dock lists them, and at every dock the harbour
## office's forecast board (ticket 40's ForecastBoard, two rows of 4 blocks: the next 24 game
## hours from the weather plan).
## Ticket 61: "Breakdown repairs $X" at every dock while something is broken (Emergencies).

var fill_button: Button
var add_button: Button
var repair_button: Button
var breakdown_button: Button  # ticket 61
var board: ForecastBoard

var _fuel_l: Label


func applies_to(_d: DockData) -> bool:
	return Economy.main != null


func fill_up() -> void:
	show_result(econ.buy_fuel(econ.fuel_room_l()))


func add_fuel() -> void:
	show_result(econ.buy_fuel(econ.cfg.fuel_step_l))


func repair() -> void:
	show_result(econ.repair_hull())


func repair_breakdowns() -> void:
	show_result(econ.repair_breakdowns())
	refresh()


func _build() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"separation", 8)
	add_child(box)
	if dock != null and dock.services.has("fuel"):
		var r := HBoxContainer.new()
		r.add_theme_constant_override(&"separation", 12)
		_fuel_l = label("")
		_fuel_l.custom_minimum_size = Vector2(170.0, 0.0)
		r.add_child(_fuel_l)
		fill_button = button("", 240.0)
		fill_button.pressed.connect(fill_up)
		r.add_child(fill_button)
		add_button = button("", 140.0)
		add_button.pressed.connect(add_fuel)
		set_repeat(add_button)
		r.add_child(add_button)
		box.add_child(r)
	if dock != null and dock.services.has("repair"):
		repair_button = button("", 300.0)
		repair_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		repair_button.pressed.connect(repair)
		box.add_child(repair_button)
	breakdown_button = button("", 300.0)
	breakdown_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	breakdown_button.pressed.connect(repair_breakdowns)
	box.add_child(breakdown_button)
	board = ForecastBoard.new()
	board.layout = ForecastBoard.Layout.GRID
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(board)
	box.add_child(make_status())


func refresh() -> void:
	if econ == null:
		return
	if fill_button != null and econ.motor != null:
		var room: float = econ.fuel_room_l()
		_fuel_l.text = tr("TRADE_FUEL") % [econ.motor.fuel_l, econ.motor.cfg.tank_l]
		fill_button.text = (
			tr("TRADE_FILL_UP")
			% [room, Economy.money_text(ceilf(room * econ.cfg.fuel_price_per_l))]
		)
		add_button.text = tr("TRADE_ADD_FUEL") % econ.cfg.fuel_step_l
		fill_button.disabled = room <= 0.01
		add_button.disabled = room <= 0.01
	if repair_button != null and econ.hull != null:
		var pct: float = econ.physics.hull_damage if econ.physics != null else 0.0
		repair_button.text = (
			tr("TRADE_REPAIR") % [pct, Economy.money_text(econ.hull.repair_cost())]
		)
		repair_button.disabled = econ.hull.repair_cost() <= 0.0
	if breakdown_button != null:
		var cost: int = econ.emergencies.repair_cost() if econ.emergencies != null else 0
		breakdown_button.visible = cost > 0
		breakdown_button.text = tr("TRADE_BREAKDOWN_REPAIR") % Economy.money_text(float(cost))
		breakdown_button.disabled = cost <= 0
	_fill_forecast()


func _fill_forecast() -> void:
	if board != null:
		board.show_from(Clock.game_time)
