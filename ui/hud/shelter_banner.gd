class_name ShelterBanner
extends HudBox
## The red "Seek shelter" banner under the compass (#45, in the HUD's objective slot):
## shown from a hurricane warning until the hurricane arrives, unless the boat is docked; with
## the time left (#71).

const BANNER_H: float = 34.0
const TEXT_PX: float = 16.0
const PAD: float = 18.0

var docked: bool = false


func _ready() -> void:
	if not Events.docked.is_connected(_on_docked):
		Events.docked.connect(_on_docked)
		Events.cast_off.connect(_on_cast_off)


func _exit_tree() -> void:
	if Events.docked.is_connected(_on_docked):
		Events.docked.disconnect(_on_docked)
		Events.cast_off.disconnect(_on_cast_off)


## "Seek shelter · Hurricane in 7 h" (#71): the hours left, rounded up.
func label() -> String:
	var t: String = tr("BANNER_SEEK_SHELTER")
	if Weather.main == null or not Weather.main.warning_active():
		return t
	var h: int = maxi(1, ceili((Weather.main.warning_at - Clock.game_time) / 3600.0 - 1e-6))
	return t + " · " + tr("BANNER_HURRICANE_IN") % h


## The label shortened to fit max_w (#112).
func _shown() -> String:
	return fit(label(), &"bold", TEXT_PX, max_w - PAD * 2.0 if max_w != INF else INF)


## Whether the banner should show now.
func wanted() -> bool:
	return Weather.main != null and Weather.main.warning_active() and not docked


func box_size() -> Vector2:
	var w: float = PAD * 2.0 + text_w(_shown(), &"bold", TEXT_PX)
	return Vector2(roundf(w), maxf(BANNER_H, px(TEXT_PX) + 14.0))


func refresh() -> void:
	var s: Vector2 = box_size()
	if custom_minimum_size != s:
		custom_minimum_size = s
		size = s
	redraw_if_changed()


func draw_key() -> Variant:
	return [label()]


func _draw() -> void:
	draw_panel(Rect2(Vector2.ZERO, size), HudStyle.RED)
	var bl: float = baseline(0.0, size.y, &"bold", TEXT_PX)
	text(
		_shown(),
		Vector2(0.0, bl),
		&"bold",
		TEXT_PX,
		HudStyle.TEXT,
		HORIZONTAL_ALIGNMENT_CENTER,
		size.x
	)


func _on_docked(_dock_id: StringName) -> void:
	docked = true


func _on_cast_off() -> void:
	docked = false
