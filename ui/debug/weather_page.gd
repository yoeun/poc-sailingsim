class_name DebugWeatherPage
extends MenuList
## Pause menu > Debug weather (ticket 67, debug builds): wind speed (0-80 kn), direction
## (0-359 deg, where it blows from) and gustiness (0-1.5) sliders; each change calls
## Wind.main.set_target, so the wind ramps there over WindConfig.ramp_time_s. Ticket 13
## replaces this page with the six weather kinds.

const KN: float = 0.514444
const MAX_KN: float = 80.0
const MAX_GUST: float = 1.5

var speed: HSlider
var direction: HSlider
var gust: HSlider


func _init() -> void:
	super()
	name = "DebugWeatherPage"


func title_key() -> String:
	return "DEBUG_WEATHER"


func build() -> void:
	clear()
	var w: Wind = Wind.main
	var kn: float = w.base_speed / KN if w != null else 0.0
	var from_deg: float = fposmod(rad_to_deg(w.base_from), 360.0) if w != null else 0.0
	var g: float = w.gustiness if w != null else 0.0
	speed = add_slider(&"wind_speed", "", 0.0, MAX_KN, 1.0, roundf(kn), _on_changed)
	direction = add_slider(&"wind_dir", "", 0.0, 359.0, 1.0, roundf(from_deg), _on_changed)
	gust = add_slider(&"gustiness", "", 0.0, MAX_GUST, 0.05, g, _on_changed)
	_labels()


## The wind the sliders ask for now: (from rad, speed m/s, gustiness).
func target() -> Vector3:
	return Vector3(deg_to_rad(direction.value), speed.value * KN, gust.value)


func _on_changed(_v: float) -> void:
	_labels()
	if Wind.main != null:
		var t: Vector3 = target()
		Wind.main.set_target(t.x, t.y, t.z)


func _labels() -> void:
	_label(speed, tr("DEBUG_WIND_SPEED") % speed.value)
	_label(direction, tr("DEBUG_WIND_DIR") % direction.value)
	_label(gust, tr("DEBUG_GUSTINESS") % gust.value)


static func _label(s: HSlider, text: String) -> void:
	(s.get_parent().get_node("Label") as Label).text = text
