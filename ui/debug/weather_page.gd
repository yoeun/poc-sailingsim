class_name DebugWeatherPage
extends MenuList
## Pause menu > Debug weather (ticket 67's page, ticket 13's content; debug builds): the six
## weather kinds (each blends there with Weather.set_kind), "Next step now" (the next plan step
## happens at once) and "Force hurricane warning" (the step 24 game hours ahead becomes a
## hurricane, with its warning). A line on top shows the kind now and the next planned step.

var status: Label


func _init() -> void:
	super()
	name = "DebugWeatherPage"


func title_key() -> String:
	return "DEBUG_WEATHER"


func build() -> void:
	clear()
	status = add_text("")
	for id: StringName in WeatherPlan.ORDER:
		var k: WeatherKind = Weather.main.kind(id) if Weather.main != null else null
		var key: String = k.label_key if k != null else String(id)
		add_button(id, tr(key), set_kind.bind(id))
	add_button(&"next_step", tr("DEBUG_WX_NEXT_STEP"), next_step)
	add_button(&"force_hurricane", tr("DEBUG_WX_FORCE_HURRICANE"), force_hurricane)
	_refresh()


func set_kind(id: StringName) -> void:
	if Weather.main != null:
		Weather.main.set_kind(id)
	_refresh()


func next_step() -> void:
	if Weather.main != null:
		Weather.main.next_step_now()
	_refresh()


func force_hurricane() -> void:
	if Weather.main != null:
		Weather.main.force_hurricane_warning()
	_refresh()


func _refresh() -> void:
	var w: Weather = Weather.main
	if status == null or w == null or w.plan == null or w.plan.steps.is_empty():
		return
	var s: Dictionary = w.plan.steps[0]
	var nk: WeatherKind = w.kind(s["kind"])
	var tod: float = fposmod(float(s["at_game_time"]), WeatherPlan.DAY_S) / 3600.0
	status.text = (
		tr("DEBUG_WX_NOW")
		% [tr(w.target.label_key), tr(nk.label_key), "%02d:%02d" % [int(tod), int(tod * 60.0) % 60]]
	)
