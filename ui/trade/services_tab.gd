class_name ServicesTab
extends TradePage
## The Services tab (ticket 24): fuel ("Fill up (32 L, $64)", "+10 L") and hull repair ("Repair
## hull (18%): $54", greyed at 0%) where the dock lists them, and at every dock the harbour
## office's forecast: the next 24 game hours from the weather plan as 8 rows (time, weather, wind
## kn and direction; ticket 40 adds the forecast screen).

var fill_button: Button
var add_button: Button
var repair_button: Button

var _fuel_l: Label
var _forecast: GridContainer


func applies_to(_d: DockData) -> bool:
	return Economy.main != null


func fill_up() -> void:
	show_result(econ.buy_fuel(econ.fuel_room_l()))


func add_fuel() -> void:
	show_result(econ.buy_fuel(econ.cfg.fuel_step_l))


func repair() -> void:
	show_result(econ.repair_hull())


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
	box.add_child(label(tr("TRADE_FORECAST"), SMALL_PX, HudStyle.MUTED))
	_forecast = GridContainer.new()
	_forecast.columns = 3
	_forecast.add_theme_constant_override(&"h_separation", 28)
	_forecast.add_theme_constant_override(&"v_separation", 2)
	box.add_child(_forecast)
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
	_fill_forecast()


func _fill_forecast() -> void:
	for c: Node in _forecast.get_children():
		c.queue_free()
	var w: Weather = Weather.main
	if w == null or w.plan == null:
		return
	for s: Dictionary in w.plan.forecast(0).slice(0, 8):
		var t: float = float(s["at_game_time"])
		var k: WeatherKind = w.kind(s["kind"])
		var mins: int = int(fmod(t, Economy.DAY_S) / 60.0)
		_forecast.add_child(label("%02d:%02d" % [mins / 60, mins % 60], SMALL_PX, HudStyle.MUTED))
		_forecast.add_child(label(tr(k.label_key) if k != null else String(s["kind"]), SMALL_PX))
		var kn: float = k.wind_kn if k != null else 0.0
		_forecast.add_child(label(tr("TRADE_WIND") % [kn, float(s["wind_from_deg"])], SMALL_PX))
