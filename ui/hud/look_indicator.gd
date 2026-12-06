class_name LookIndicator
extends Control
## First-person look indicator (ticket 33): for 2 s after any look input, a 120 x 90 panel in
## the top-right slot with a top-down boat icon and the view cone, and a vertical pitch bar
## (-45 to +70 deg) with the current head pitch.

const SIZE := Vector2(120.0, 90.0)
const BOAT := Color("#e8f1f5")
const CONE := Color(1.0, 0.843, 0.416, 0.45)  # HudStyle.APP_WIND, translucent
const CONE_EDGE := HudStyle.APP_WIND
const BAR_X: float = 100.0
const BAR_TOP: float = 12.0
const BAR_BOTTOM: float = 78.0
const BOAT_C := Vector2(50.0, 45.0)
const BOAT_LEN: float = 56.0
const BOAT_BEAM: float = 20.0
const CONE_LEN: float = 34.0

var hud: Hud


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = SIZE
	size = SIZE
	visible = false


func _rig() -> FirstPersonRig:
	if hud == null or hud.rig == null or not hud.first_person():
		return null
	return hud.rig.first_person


## Shows itself while in first person and within LOOK_SHOW_S of the last look input.
func refresh() -> void:
	var fp: FirstPersonRig = _rig()
	var on: bool = fp != null and fp.look_input_age < FirstPersonRig.LOOK_SHOW_S
	if on != visible:
		visible = on
	if on:
		queue_redraw()


func _draw() -> void:
	draw_style_box(HudStyle.box_panel(HudStyle.PANEL, HudStyle.RADIUS), Rect2(Vector2.ZERO, SIZE))
	var fp: FirstPersonRig = _rig()
	var yaw: float = fp.look_yaw if fp != null else 0.0
	var pitch: float = fp.look_pitch if fp != null else 0.0
	var side: float = float(fp.side) if fp != null else 1.0
	# Boat, bow up.
	var h: float = BOAT_LEN * 0.5
	var b: float = BOAT_BEAM * 0.5
	var hull := PackedVector2Array(
		[
			BOAT_C + Vector2(0.0, -h),
			BOAT_C + Vector2(b, -h * 0.25),
			BOAT_C + Vector2(b * 0.85, h),
			BOAT_C + Vector2(-b * 0.85, h),
			BOAT_C + Vector2(-b, -h * 0.25),
		]
	)
	draw_colored_polygon(hull, Color(BOAT, 0.25))
	hull.append(hull[0])
	draw_polyline(hull, BOAT, 1.5, true)
	# View cone from the helm (aft, windward side).
	var eye: Vector2 = BOAT_C + Vector2(side * b * 0.45, h * 0.62)
	var half: float = deg_to_rad(FirstPersonRig.FOV * 0.5 * SIZE.x / SIZE.y * 0.75)
	var pts := PackedVector2Array([eye])
	for i in 9:
		var a: float = -yaw - half + 2.0 * half * float(i) / 8.0  # + yaw looks to port (left)
		pts.append(eye + Vector2(sin(a), -cos(a)) * CONE_LEN)
	draw_colored_polygon(pts, CONE)
	draw_line(eye, eye + Vector2(sin(-yaw), -cos(-yaw)) * CONE_LEN, CONE_EDGE, 1.5, true)
	draw_circle(eye, 2.5, CONE_EDGE)
	# Pitch bar.
	draw_line(Vector2(BAR_X, BAR_TOP), Vector2(BAR_X, BAR_BOTTOM), HudStyle.TRACK, 4.0)
	var y0: float = pitch_y(0.0)
	draw_line(Vector2(BAR_X - 6.0, y0), Vector2(BAR_X + 6.0, y0), HudStyle.MUTED, 1.0)
	var y: float = pitch_y(pitch)
	draw_rect(Rect2(BAR_X - 6.0, y - 2.0, 12.0, 4.0), CONE_EDGE)


## Bar y for a head pitch (top = PITCH_MAX, bottom = PITCH_MIN).
static func pitch_y(pitch: float) -> float:
	var t: float = inverse_lerp(FirstPersonRig.PITCH_MAX, FirstPersonRig.PITCH_MIN, pitch)
	return lerpf(BAR_TOP, BAR_BOTTOM, clampf(t, 0.0, 1.0))
