class_name WindRose
extends HudBox
## The 184 px wind rose: light face, dark bezel, N and destination badges on the rim, true and
## apparent wind arrows pointing in from where each wind comes, the no-go and gybe-danger
## wedges, and the boat with its main and jib at their real angles. Boat-up or north-up follows
## the camera.

const D: float = 184.0
const BEZEL: float = 8.0
const BADGE_R: float = 9.0
const NO_GO_DEG: float = 42.0
const GYBE_TWA_DEG: float = 165.0
const GYBE_HALF_DEG: float = 15.0
const ARROW_LEN: float = 34.0
const LABEL_PX: float = 14.0
const IRONS_DEG: float = 30.0
const CLOSE_HAULED_DEG: float = 60.0
const CLOSE_REACH_DEG: float = 80.0
const BEAM_REACH_DEG: float = 100.0
const BROAD_REACH_DEG: float = 150.0
## Boat outline in the boat frame (x starboard, y aft), px.
const HULL: Array[Vector2] = [
	Vector2(0, -30),
	Vector2(7, -16),
	Vector2(10, 0),
	Vector2(9, 16),
	Vector2(6, 24),
	Vector2(-6, 24),
	Vector2(-9, 16),
	Vector2(-10, 0),
	Vector2(-7, -16),
]
const MAST := Vector2(0, -8)
const TACK := Vector2(0, -28)
const BOOM_LEN: float = 28.0
const JIB_LEN: float = 20.0

var heading: float = 0.0
var ref: float = 0.0  # compass bearing that points up on the rose
var twa: float = 0.0
var awa: float = 0.0
var tws: float = 0.0
var aws: float = 0.0
var boom: float = 0.0
var jib: float = 0.0
var main_up: bool = true
var jib_out: bool = true
var dest_bearing: float = NAN


## The caption under the rose from the signed TWA (+ = wind from starboard).
static func caption_text(twa_rad: float, motoring_sails_down: bool) -> String:
	if motoring_sails_down:
		return TranslationServer.translate("HUD_MOTORING_SAILS_DOWN")
	var a: float = absf(rad_to_deg(twa_rad))
	var key: String = "HUD_RUNNING"
	if a < IRONS_DEG:
		key = "HUD_IN_IRONS"
	elif a < CLOSE_HAULED_DEG:
		key = "HUD_CLOSE_HAULED"
	elif a < CLOSE_REACH_DEG:
		key = "HUD_CLOSE_REACH"
	elif a < BEAM_REACH_DEG:
		key = "HUD_BEAM_REACH"
	elif a < BROAD_REACH_DEG:
		key = "HUD_BROAD_REACH"
	var tack: String = "HUD_STBD_TACK" if twa_rad > 0.0 else "HUD_PORT_TACK"
	return TranslationServer.translate(key) + " · " + TranslationServer.translate(tack)


func box_size() -> Vector2:
	return Vector2(D, D)


func refresh() -> void:
	var p: BoatPhysics = hud.physics()
	if p == null:
		return
	heading = p.heading
	ref = heading if hud.boat_up() else 0.0
	twa = p.twa
	awa = p.awa
	tws = p.tws
	aws = p.aws
	boom = p.boom
	jib = p.jib_angle
	main_up = p.main_hoist > 0.05
	jib_out = p.jib_furl > 0.05
	dest_bearing = hud.dest_bearing()
	redraw_if_changed()


func draw_key() -> Variant:
	return [
		angle_key(rad_to_deg(ref)),
		angle_key(rad_to_deg(heading - ref)),
		angle_key(rad_to_deg(heading + twa)),
		angle_key(rad_to_deg(heading + awa)),
		absf(rad_to_deg(twa)) > GYBE_TWA_DEG,
		_tw_text(),
		_aw_text(),
		snappedf(_aw_len(), 0.5),
		jib_out,
		angle_key(rad_to_deg(jib)),
		main_up,
		angle_key(rad_to_deg(boom)),
		angle_key(rad_to_deg(dest_bearing))
	]


func _tw_text() -> String:
	return tr("HUD_TW") % (tws / HudStyle.KN)


func _aw_text() -> String:
	return tr("HUD_AW") % (aws / HudStyle.KN)


func _aw_len() -> float:
	return ARROW_LEN * clampf(aws / maxf(tws, 0.1), 0.35, 1.2)


func _dir(bearing: float) -> Vector2:
	var a: float = bearing - ref
	return Vector2(sin(a), -cos(a))


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var r_out: float = D * 0.5
	var r_face: float = r_out - BEZEL
	draw_circle(c, r_out, HudStyle.ROSE_BEZEL, true, -1.0, true)
	if HudStyle.is_night():
		var w: float = float(HudStyle.NIGHT_EDGE_PX)
		draw_arc(c, r_out - w * 0.5, 0.0, TAU, 64, HudStyle.NIGHT_EDGE, w, true)
	draw_circle(c, r_face, HudStyle.ROSE_FACE, true, -1.0, true)
	for i in 36:
		var d: Vector2 = _dir(deg_to_rad(i * 10.0))
		var inner: float = r_face - (9.0 if i % 3 == 0 else 5.0)
		draw_line(c + d * inner, c + d * (r_face - 1.0), HudStyle.ROSE_TICK, 1.5, true)
	var tw_from: float = heading + twa
	_wedge(c, r_face - 2.0, tw_from, NO_GO_DEG, HudStyle.NO_GO)
	if absf(rad_to_deg(twa)) > GYBE_TWA_DEG:
		var amber: Color = HudStyle.AMBER
		amber.a = 0.55
		_wedge(c, r_face - 2.0, heading + PI, GYBE_HALF_DEG, amber)
	_draw_boat(c)
	_arrow(c, r_face, tw_from, ARROW_LEN, HudStyle.TRUE_WIND_ON_FACE)
	_arrow(c, r_face, heading + awa, _aw_len(), HudStyle.APP_WIND_ON_FACE)
	var tw_t: String = _tw_text()
	var aw_t: String = _aw_text()
	var fs: float = LABEL_PX
	text(
		tw_t,
		Vector2(0, c.y + 44.0),
		&"bold",
		fs,
		HudStyle.TRUE_WIND_ON_FACE,
		HORIZONTAL_ALIGNMENT_CENTER,
		D
	)
	text(
		aw_t,
		Vector2(0, c.y + 44.0 + px(15.0)),
		&"bold",
		fs,
		HudStyle.APP_WIND_ON_FACE,
		HORIZONTAL_ALIGNMENT_CENTER,
		D
	)
	var rim: float = r_out - BEZEL * 0.5
	var n_pos: Vector2 = c + _dir(0.0) * rim
	draw_circle(n_pos, BADGE_R, HudStyle.RED.lightened(0.05), true, -1.0, true)
	draw_circle(n_pos, BADGE_R, Color.WHITE, false, 1.5, true)
	var f: Font = HudStyle.font(&"bold")
	var nfs: int = 11
	draw_string(
		f,
		Vector2(n_pos.x - BADGE_R, n_pos.y + (f.get_ascent(nfs) - f.get_descent(nfs)) * 0.5),
		"N",
		HORIZONTAL_ALIGNMENT_CENTER,
		BADGE_R * 2.0,
		nfs,
		Color.WHITE
	)
	if not is_nan(dest_bearing):
		var dp: Vector2 = c + _dir(dest_bearing) * rim
		SpeedBox.draw_dest_icon(self, dp, BADGE_R, dest_bearing - ref)


func _wedge(c: Vector2, r: float, bearing: float, half_deg: float, color: Color) -> void:
	var pts := PackedVector2Array([c])
	var n: int = maxi(6, int(half_deg / 3.0))
	for i in n + 1:
		var b: float = bearing + deg_to_rad(lerpf(-half_deg, half_deg, float(i) / float(n)))
		pts.append(c + _dir(b) * r)
	draw_colored_polygon(pts, color)


func _arrow(c: Vector2, r_face: float, from_bearing: float, length: float, color: Color) -> void:
	var d: Vector2 = _dir(from_bearing)
	var tail: Vector2 = c + d * (r_face - 6.0)
	var tip: Vector2 = c + d * (r_face - 6.0 - length)
	draw_line(tail, tip + d * 6.0, color, 3.5, true)
	var side := Vector2(-d.y, d.x)
	draw_colored_polygon(
		PackedVector2Array([tip, tip + d * 10.0 + side * 6.0, tip + d * 10.0 - side * 6.0]), color
	)


func _draw_boat(c: Vector2) -> void:
	var xf := Transform2D(heading - ref, c)
	var hull := PackedVector2Array()
	for v: Vector2 in HULL:
		hull.append(xf * v)
	draw_colored_polygon(hull, Color.WHITE)
	hull.append(hull[0])
	draw_polyline(hull, HudStyle.ROSE_BEZEL, 1.5, true)
	if jib_out:
		var clew: Vector2 = TACK + JIB_LEN * Vector2(sin(jib), cos(jib))
		draw_line(xf * TACK, xf * clew, HudStyle.JIB, 3.0, true)
	if main_up:
		var end: Vector2 = MAST + BOOM_LEN * Vector2(sin(boom), cos(boom))
		draw_line(xf * MAST, xf * end, HudStyle.MAIN, 3.0, true)
