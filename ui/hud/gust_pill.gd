class_name GustPill
extends HudBox
## The gust pill (#49), in the HUD's gust slot under the top-right pills: "Gust in 10 s ·
## 17 kn" in an amber outline, shown when the wind 10 s upwind (sampled along the line the air
## travels, every second) is at least 1.15 x the true wind now, kept until the coming wind falls
## under 1.10 x or the gust has arrived. The `hud` setting gust_warning hides it (#77).

const PILL_H: float = 32.0
const TEXT_PX: float = 15.0
const PAD: float = 14.0
const OUTLINE_PX: int = 2
const SETTING := "gust_warning"

var shown: bool = false  # a gust is coming
var seconds: int = 0  # until it arrives
var kn: float = 0.0  # its peak speed

var _label: String = ""
var _outline: StyleBoxFlat


## The coming gust along the wind from `pos`: (seconds until the first sample at or over
## `ratio` x the wind now, the peak speed in knots from there on), or (-1, 0) with none. Samples
## 1..lookahead s upwind of pos; each is the point the air at pos will have come from by then.
static func scan(w: Wind, pos: Vector2, cfg: SquallConfig, ratio: float) -> Vector2:
	var v: Vector2 = w.velocity_at(pos)
	var now: float = v.length()
	if now < 0.5:
		return Vector2(-1.0, 0.0)
	var dir: Vector2 = v / now
	var first: float = -1.0
	var peak: float = 0.0
	var steps: int = maxi(int(cfg.gust_lookahead_s), 1)
	for s in range(1, steps + 1):
		var sp: float = w.velocity_at(pos - dir * now * float(s)).length()
		if first < 0.0 and sp >= ratio * now:
			first = float(s)
		if first >= 0.0:
			peak = maxf(peak, sp)
	return Vector2(first, peak / Squalls.KN)


## One look at the wind: sets shown, seconds and kn (with the show / hide hysteresis).
func update_from(w: Wind, pos: Vector2, cfg: SquallConfig) -> void:
	var ratio: float = cfg.gust_hide_ratio if shown else cfg.gust_warn_ratio
	var g: Vector2 = scan(w, pos, cfg, ratio)
	shown = g.x >= 0.0
	if shown:
		seconds = int(g.x)
		kn = g.y


func refresh() -> void:
	var p: BoatPhysics = hud.physics() if hud != null else null
	var cfg: SquallConfig = Squalls.main.config if Squalls.main != null else null
	var on: bool = bool(Settings.get_value(Hud.SECTION, SETTING, true))
	if p == null or cfg == null or Wind.main == null or not on:
		shown = false
	else:
		update_from(Wind.main, p.pos, cfg)
	visible = shown
	if shown:
		_label = tr("HUD_GUST_PILL") % [seconds, roundi(kn)]
		var s: Vector2 = box_size()
		if custom_minimum_size != s:
			custom_minimum_size = s
			size = s
	redraw_if_changed()


func draw_key() -> Variant:
	return [shown, _label]


## The label shortened to fit max_w (#112).
func _shown() -> String:
	return fit(_label, &"semibold", TEXT_PX, max_w - PAD * 2.0 if max_w != INF else INF)


func box_size() -> Vector2:
	var w: float = PAD * 2.0 + text_w(_shown(), &"semibold", TEXT_PX)
	return Vector2(roundf(w), maxf(PILL_H, px(TEXT_PX) + 14.0))


func _draw() -> void:
	if not shown:
		return
	var r: int = int(size.y * 0.5)
	draw_style_box(HudStyle.box_panel(HudStyle.PANEL, r), Rect2(Vector2.ZERO, size))
	if _outline == null:
		_outline = StyleBoxFlat.new()
		_outline.draw_center = false
		_outline.set_border_width_all(OUTLINE_PX)
		_outline.border_color = HudStyle.AMBER
		_outline.anti_aliasing = true
	_outline.set_corner_radius_all(r)
	draw_style_box(_outline, Rect2(Vector2.ZERO, size))
	var bl: float = baseline(0.0, size.y, &"semibold", TEXT_PX)
	text(
		_shown(),
		Vector2(0.0, bl),
		&"semibold",
		TEXT_PX,
		HudStyle.TEXT,
		HORIZONTAL_ALIGNMENT_CENTER,
		size.x
	)
