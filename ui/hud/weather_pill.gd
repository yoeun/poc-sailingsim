class_name WeatherPill
extends HudBox
## Top right (#45): a 20 px weather icon (sun, sun with cloud, cloud, cloud with rain,
## cloud with lightning, hurricane spiral; simple vector shapes) and the kind's name, panel
## style. During a change it shows the kind the weather is changing to. #87: in Learn's
## thick fog, a fog icon (three grey bands) and "Fog · visibility 200 m".

const PILL_H: float = 32.0
const ICON_PX: float = 20.0
const TEXT_PX: float = 15.0
const PAD: float = 12.0
const ICON_GAP: float = 8.0
const SUN := Color("#ffd76a")
const CLOUD := Color("#e8f1f5")
const CLOUD_DARK := Color("#9fb3c0")
const RAIN := Color("#7fb6ff")
const BOLT := Color("#ffd76a")
const SPIRAL := Color("#ff7a66")
const MOON := Color("#e9e6c9")
const MOON_R: float = 4.5  # reference px at 20 px icon size
const MOON_INNER_R: float = 3.9
const MOON_INNER_DX: float = 2.8
const SPIRAL_TURNS: float = 1.75

var kind_id: StringName = &"sunny"
var label: String = ""


func box_size() -> Vector2:
	var w: float = PAD * 2.0 + px(ICON_PX) + ICON_GAP + text_w(_shown(), &"semibold", TEXT_PX)
	return Vector2(roundf(w), maxf(PILL_H, px(TEXT_PX) + 14.0))


func refresh() -> void:
	var w: Weather = Weather.main
	if w != null and w.target != null:
		kind_id = w.target.id
		label = tr(w.target.label_key)
		if w.in_fog():
			kind_id = &"fog"
			label = tr("WX_FOG_VISIBILITY") % fog_visibility_shown()
	var s: Vector2 = box_size()
	if custom_minimum_size != s:
		custom_minimum_size = s
		size = s
	redraw_if_changed()


func draw_key() -> Variant:
	return [shown_icon(), label]


func _draw() -> void:
	draw_style_box(HudStyle.box_panel(HudStyle.PANEL, int(size.y * 0.5)), Rect2(Vector2.ZERO, size))
	var ip: float = px(ICON_PX)
	draw_icon(self, shown_icon(), Vector2(PAD + ip * 0.5, size.y * 0.5), ip)
	var bl: float = baseline(0.0, size.y, &"semibold", TEXT_PX)
	text(_shown(), Vector2(PAD + ip + ICON_GAP, bl), &"semibold", TEXT_PX, HudStyle.TEXT)


## The label shortened to fit max_w (#112).
func _shown() -> String:
	var room: float = max_w - (PAD * 2.0 + px(ICON_PX) + ICON_GAP) if max_w != INF else INF
	return fit(label, &"semibold", TEXT_PX, room)


## The fog's visibility as the pill shows it: rounded down to 100 m (261 m: "200 m").
static func fog_visibility_shown() -> int:
	var vis: float = FogOverlay.main.visibility_m() if FogOverlay.main != null else 261.0
	return maxi(100, floori(vis / 100.0) * 100)


## The icon id shown now: the clear-sky kinds become their moon versions while the sun is down.
func shown_icon() -> StringName:
	return night_icon(kind_id, HudStyle.is_night())


static func night_icon(id: StringName, night: bool) -> StringName:
	if night and id == &"sunny":
		return &"moon"
	if night and id == &"partly_cloudy":
		return &"partly_cloudy_moon"
	return id


## Draws the icon of a weather kind centred at c, s pixels across.
static func draw_icon(ci: CanvasItem, id: StringName, c: Vector2, s: float) -> void:
	var u: float = s / 20.0
	match id:
		&"sunny":
			_sun(ci, c, 4.5 * u, u)
		&"partly_cloudy":
			_sun(ci, c + Vector2(-3.0, -3.0) * u, 3.5 * u, u)
			_cloud(ci, c + Vector2(2.0, 3.0) * u, 0.8 * u, CLOUD)
		&"moon":
			_moon(ci, c, MOON_R * 1.15 * u, u)
		&"partly_cloudy_moon":
			_moon(ci, c + Vector2(-3.0, -3.0) * u, MOON_R * u, u)
			_cloud(ci, c + Vector2(2.0, 3.0) * u, 0.8 * u, CLOUD)
		&"cloudy":
			_cloud(ci, c + Vector2(0.0, 1.0) * u, u, CLOUD)
		&"fog":
			for i in 3:
				var y: float = (-5.0 + 5.0 * float(i)) * u
				var dx: float = (1.5 if i == 1 else 0.0) * u
				ci.draw_line(
					c + Vector2(-8.0 * u + dx, y),
					c + Vector2(8.0 * u + dx, y),
					CLOUD_DARK if i == 1 else CLOUD,
					2.0 * maxf(u, 1.0)
				)
		&"rain":
			_cloud(ci, c + Vector2(0.0, -2.5) * u, 0.9 * u, CLOUD_DARK)
			for i in 3:
				var x: float = (-4.5 + 4.5 * float(i)) * u
				ci.draw_line(
					c + Vector2(x + 1.0 * u, 4.0 * u), c + Vector2(x - 1.0 * u, 9.0 * u), RAIN, 1.5
				)
		&"stormy":
			_cloud(ci, c + Vector2(0.0, -2.5) * u, 0.9 * u, CLOUD_DARK)
			var bolt := PackedVector2Array(
				[
					c + Vector2(1.0, 1.0) * u,
					c + Vector2(-2.5, 6.0) * u,
					c + Vector2(0.0, 6.0) * u,
					c + Vector2(-1.5, 10.0) * u,
					c + Vector2(3.0, 4.5) * u,
					c + Vector2(0.5, 4.5) * u,
					c + Vector2(2.5, 1.0) * u,
				]
			)
			ci.draw_colored_polygon(bolt, BOLT)
		_:
			_spiral(ci, c, 9.0 * u)


static func _sun(ci: CanvasItem, c: Vector2, r: float, u: float) -> void:
	ci.draw_circle(c, r, SUN)
	for i in 8:
		var d := Vector2.from_angle(TAU * float(i) / 8.0)
		ci.draw_line(c + d * (r + 1.5 * u), c + d * (r + 4.0 * u), SUN, 1.5 * maxf(u, 1.0))


## A crescent of outer radius r: the outer circle minus a smaller one shifted right.
static func _moon(ci: CanvasItem, c: Vector2, r: float, _u: float) -> void:
	var r2: float = r * MOON_INNER_R / MOON_R
	var dx: float = r * MOON_INNER_DX / MOON_R
	var x: float = (dx * dx + r * r - r2 * r2) / (2.0 * dx)
	var y: float = sqrt(maxf(r * r - x * x, 0.0))
	var th: float = atan2(y, x)
	var psi: float = atan2(y, x - dx)
	var pts := PackedVector2Array()
	var n: int = 16
	for i in n + 1:
		var a: float = lerpf(th, TAU - th, float(i) / float(n))
		pts.append(c + Vector2.from_angle(a) * r)
	for i in n + 1:
		var a: float = lerpf(TAU - psi, psi, float(i) / float(n))
		pts.append(c + Vector2(dx, 0.0) + Vector2.from_angle(a) * r2)
	ci.draw_colored_polygon(pts, MOON)


static func _cloud(ci: CanvasItem, c: Vector2, u: float, col: Color) -> void:
	ci.draw_circle(c + Vector2(-4.0, 1.0) * u, 3.5 * u, col)
	ci.draw_circle(c + Vector2(0.5, -1.5) * u, 5.0 * u, col)
	ci.draw_circle(c + Vector2(5.0, 1.5) * u, 3.0 * u, col)
	ci.draw_rect(Rect2(c + Vector2(-4.0, 0.5) * u, Vector2(9.0, 4.0) * u), col)


static func _spiral(ci: CanvasItem, c: Vector2, r: float) -> void:
	for arm in 2:
		var pts := PackedVector2Array()
		var n: int = 24
		for i in n + 1:
			var f: float = float(i) / float(n)
			var a: float = PI * float(arm) + TAU * SPIRAL_TURNS * f
			pts.append(c + Vector2.from_angle(a) * r * (0.15 + 0.85 * f))
		ci.draw_polyline(pts, SPIRAL, 2.0, true)
	ci.draw_circle(c, r * 0.18, SPIRAL)
