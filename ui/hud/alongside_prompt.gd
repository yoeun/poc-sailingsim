class_name AlongsidePrompt
extends HudBox
## The alongside prompt (ticket 58, Learn): top centre under the compass tape, in the objective
## slot, the same pill as the docking banner (ticket 23). "Hold A: Secure" near a dock edge,
## "Hold A: Pick up mooring" near a ball, "Hold A: Cast off" while secured or moored. Fades in
## and out over FADE_S. Reads Hud.manual_docking (ManualDocking.prompt_kind()); the HUD's hold
## ring sits on it while A charges.

const ROW_H: float = 36.0
const TEXT_PX: float = 16.0
const PAD: float = 16.0
const GAP: float = 8.0
const FADE_S: float = 0.2
const KEYS: Dictionary = {
	&"secure": "ALONGSIDE_SECURE",
	&"mooring": "ALONGSIDE_PICK_UP_MOORING",
	&"cast_off": "ALONGSIDE_CAST_OFF",
}

var kind: StringName = &""  # the prompt showing (kept while it fades out)
var alpha: float = 0.0


func wanted_kind() -> StringName:
	if hud == null or hud.manual_docking == null or not is_instance_valid(hud.manual_docking):
		return &""
	return hud.manual_docking.prompt_kind()


## Still on screen (fully, or fading).
func showing() -> bool:
	return alpha > 0.0


func box_size() -> Vector2:
	var w: float = _row_w()
	return Vector2(roundf(w + PAD * 2.0), maxf(ROW_H, px(TEXT_PX) + 16.0))


func refresh() -> void:
	var s: Vector2 = box_size()
	if custom_minimum_size != s:
		custom_minimum_size = s
		size = s
	queue_redraw()


## The prompt's text without the button chip (tests), e.g. "Hold: Secure".
func plain_text() -> String:
	if kind == &"":
		return ""
	return tr("BANNER_HOLD") + ": " + tr(KEYS[kind])


func _process(delta: float) -> void:
	var w: StringName = wanted_kind()
	if w != &"":
		kind = w
	alpha = move_toward(alpha, 1.0 if w != &"" else 0.0, delta / FADE_S)
	if alpha <= 0.0:
		kind = &""
	modulate.a = alpha


func _row_w() -> float:
	if kind == &"":
		return 0.0
	var c: float = chip_size(&"engine").x
	return (
		text_w(tr("BANNER_HOLD"), &"semibold", TEXT_PX)
		+ GAP
		+ (c + GAP if c > 0.0 else 0.0)
		+ text_w(tr(KEYS[kind]), &"semibold", TEXT_PX)
	)


func _draw() -> void:
	if kind == &"":
		return
	draw_panel(Rect2(Vector2.ZERO, size))
	var x: float = roundf((size.x - _row_w()) * 0.5)
	var bl: float = baseline(0.0, size.y, &"semibold", TEXT_PX)
	x = text(tr("BANNER_HOLD"), Vector2(x, bl), &"semibold", TEXT_PX, HudStyle.TEXT) + GAP
	var w: float = draw_chip(&"engine", Vector2(x, size.y * 0.5))
	x += w + GAP if w > 0.0 else 0.0
	text(tr(KEYS[kind]), Vector2(x, bl), &"semibold", TEXT_PX, HudStyle.TEXT)
