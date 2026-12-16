class_name MobPill
extends HudBox
## The MOB pill under the compass tape (#65, in the HUD's objective slot): while a dummy is
## in the water, a red crew-overboard badge and "MOB 45 m · 210°M · 0:42" (distance from the boat,
## magnetic bearing to the dummy, time since the drop). It replaces the objective pill (and the
## banners) while it shows. `source` (-> String) gives the text: MobPractice.pill_text in Cruise,
## a lesson's own in Learn (#89); "" hides the pill.

const H: float = 40.0
const TEXT_PX: float = 17.0
const BADGE_R: float = 11.0
const PAD_L: float = 9.0
const PAD_R: float = 18.0
const GAP: float = 10.0

var source: Callable = Callable()
var label: String = ""


## The label shortened to fit max_w (#112).
func _shown() -> String:
	var room: float = max_w - (PAD_L + BADGE_R * 2.0 + GAP + PAD_R) if max_w != INF else INF
	return fit(label, &"bold", TEXT_PX, room)


## Whether the pill shows now (a dummy is in the water).
func wanted() -> bool:
	return source.is_valid() and String(source.call()) != ""


func box_size() -> Vector2:
	var w: float = PAD_L + BADGE_R * 2.0 + GAP + text_w(_shown(), &"bold", TEXT_PX) + PAD_R
	return Vector2(roundf(w), maxf(H, px(TEXT_PX) + 16.0))


func refresh() -> void:
	label = String(source.call()) if source.is_valid() else ""
	var s: Vector2 = box_size()
	if custom_minimum_size != s:
		custom_minimum_size = s
		size = s
	redraw_if_changed()


func draw_key() -> Variant:
	return [label]


func _draw() -> void:
	draw_panel(Rect2(Vector2.ZERO, size), HudStyle.PANEL)
	ChartSymbols.mob(self, Vector2(PAD_L + BADGE_R, size.y * 0.5), BADGE_R)
	var x: float = PAD_L + BADGE_R * 2.0 + GAP
	text(
		_shown(),
		Vector2(x, baseline(0.0, size.y, &"bold", TEXT_PX)),
		&"bold",
		TEXT_PX,
		HudStyle.TEXT
	)
