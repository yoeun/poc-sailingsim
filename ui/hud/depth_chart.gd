class_name DepthChart
extends Control
## The round depth chart at the bottom of the HUD's left column (#52): a 200 px circular
## ChartView centred on the boat (400 m radius; 150 m centred on the anchor while anchoring),
## turning with the camera's boat-up / north-up mode, a 2 px ring, a red N badge on the rim at
## north and the depth under the keel (amber while the ahead alarm is on, red while the
## under-keel alarm is on). #53: the course line to the destination, its badge on the rim
## when the destination is outside the circle.

## Inside a Control "Anchor" names Control.Anchor, so the boat's Anchor class goes by this.
const BoatAnchor := preload("res://boat/anchor.gd")
const RADIUS_M: float = 400.0
const ANCHOR_RADIUS_M: float = 150.0
const ZOOM_S: float = 0.5
const REDRAW_HZ: float = 20.0  # enough for a 200 px chart that creeps (#117)

var hud: Hud
var alarm: ShallowAlarm  # depth number and alarm colours; null = depth read directly
var track: TrackRecorder
## #18: the ice layer, present only while the world has an IceField (set_ice_field).
var ice_layer: IceLayer

var _from_m: float = RADIUS_M
var _to_m: float = RADIUS_M
var _from_c: Vector2 = Vector2.ZERO
var _zoom_t: float = 1.0
var _anchor_mode: bool = false
var _depth: float = NAN
var _drawn_color := Color.TRANSPARENT  # depth_color() at the last redraw
var _course := CourseLine.new()
var _ice_field: IceField

@onready var chart: ChartView = $Chart
@onready var _overlay: Control = $Overlay


func _ready() -> void:
	chart.circular = true
	chart.redraw_hz = REDRAW_HZ
	chart.redrawn.connect(_on_chart_redrawn)
	chart.overlays.append(_course.draw)
	ice_layer = IceLayer.attach(chart, ice_layer, _ice_field, false)
	_overlay.draw.connect(_draw_overlay)
	update_view(0.0)


func _process(delta: float) -> void:
	update_view(delta)


## #18: shows the ice zone of f on the chart; null (no field in this world) takes the layer off.
func set_ice_field(f: IceField) -> void:
	_ice_field = f
	if chart != null:
		ice_layer = IceLayer.attach(chart, ice_layer, f, false)


## Radius in metres the chart shows now (eases between 400 and 150 m over ZOOM_S).
func radius_m() -> float:
	return lerpf(_from_m, _to_m, smoothstep(0.0, 1.0, _zoom_t))


func update_view(delta: float) -> void:
	var p: BoatPhysics = hud.physics() if hud != null else null
	var a: BoatAnchor = hud.anchor() if hud != null else null
	chart.physics = p
	chart.anchor = a
	chart.track = track
	_course.autopilot = hud.autopilot() if hud != null else null
	var anchoring: bool = a != null and a.state != BoatAnchor.State.UP
	var target_c: Vector2 = p.pos if p != null else Vector2.ZERO
	if anchoring and a.state != BoatAnchor.State.DROPPING:
		target_c = a.anchor_pos
	if anchoring != _anchor_mode:
		_anchor_mode = anchoring
		_from_m = radius_m()
		_to_m = ANCHOR_RADIUS_M if anchoring else RADIUS_M
		_from_c = chart.center
		_zoom_t = 0.0
	_zoom_t = minf(1.0, _zoom_t + delta / ZOOM_S)
	var s: float = smoothstep(0.0, 1.0, _zoom_t)
	chart.center = _from_c.lerp(target_c, s) if _zoom_t < 1.0 else target_c
	chart.m_per_px = radius_m() / (minf(size.x, size.y) * 0.5)
	var boat_up: bool = hud == null or hud.boat_up()
	chart.rotation_rad = -hud.heading() if boat_up and hud != null else 0.0
	if alarm != null and not is_nan(alarm.depth_m):
		_depth = alarm.depth_m
	elif p != null:
		_depth = Seabed.depth(p.pos) - p.cfg.draft_m
	if depth_color() != _drawn_color:  # the alarm changed: at once
		chart.refresh()


## The overlay is drawn with the chart, so the N badge and the chart turn together.
func _on_chart_redrawn() -> void:
	_drawn_color = depth_color()
	chart.reserved = overlay_rects()
	_overlay.queue_redraw()


## Issue #112: where the overlay prints (the N badge and the depth number); chart labels keep
## clear of them.
func overlay_rects() -> Array[Rect2]:
	var c: Vector2 = size * 0.5
	var r: float = minf(size.x, size.y) * 0.5
	var n: Vector2 = c + Vector2(0.0, -1.0).rotated(chart.rotation_rad) * (r - 1.0)
	var br: float = ChartStyle.BADGE_PX * 0.5 + 1.0
	var out: Array[Rect2] = [Rect2(n - Vector2(br, br), Vector2(br, br) * 2.0)]
	var d: String = depth_text()
	if d != "":
		var dp: int = ChartStyle.DEPTH_TEXT_PX
		var dw: float = (
			HudStyle.font(&"num").get_string_size(d, HORIZONTAL_ALIGNMENT_LEFT, -1, dp).x
		)
		var cy: float = size.y - ChartStyle.DEPTH_TEXT_UP_PX
		out.append(Rect2(c.x - dw * 0.5 - 6.0, cy - dp * 0.75, dw + 12.0, dp * 1.5))
	return out


## The depth number's colour: red (under-keel alarm), amber (ahead alarm) or white.
func depth_color() -> Color:
	if alarm != null and alarm.under_keel_active:
		return HudStyle.RED
	if alarm != null and alarm.ahead_active:
		return HudStyle.AMBER
	return HudStyle.TEXT


func depth_text() -> String:
	if hud != null and not hud.instruments_on():  # #85: the instruments breaker is off
		return "—"
	if is_nan(_depth):
		return ""
	return tr("CHART_DEPTH_M") % ChartStyle.sounding_text(_depth)


func _draw_overlay() -> void:
	var c: Vector2 = size * 0.5
	var r: float = minf(size.x, size.y) * 0.5
	_overlay.draw_arc(
		c, r - ChartStyle.RING_PX * 0.5, 0.0, TAU, 96, ChartStyle.RING, ChartStyle.RING_PX, true
	)
	# N badge on the rim at north
	var n: Vector2 = c + Vector2(0.0, -1.0).rotated(chart.rotation_rad) * (r - 1.0)
	var br: float = ChartStyle.BADGE_PX * 0.5
	_overlay.draw_circle(n, br, ChartStyle.RED, true, -1.0, true)
	var f: Font = HudStyle.font(&"bold")
	var t: String = tr("CHART_NORTH")
	var px: int = 12
	var w: float = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	_overlay.draw_string(
		f, n + Vector2(-w * 0.5, px * 0.36), t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color.WHITE
	)
	# depth under the keel
	var d: String = depth_text()
	if d == "":
		return
	var nf: Font = HudStyle.font(&"num")
	var dp: int = ChartStyle.DEPTH_TEXT_PX
	var dw: float = nf.get_string_size(d, HORIZONTAL_ALIGNMENT_LEFT, -1, dp).x
	var at := Vector2(c.x - dw * 0.5, size.y - ChartStyle.DEPTH_TEXT_UP_PX + dp * 0.36)
	_overlay.draw_string_outline(
		nf, at, d, HORIZONTAL_ALIGNMENT_LEFT, -1, dp, 4, Color(0.04, 0.09, 0.14, 0.9)
	)
	_overlay.draw_string(nf, at, d, HORIZONTAL_ALIGNMENT_LEFT, -1, dp, depth_color())
