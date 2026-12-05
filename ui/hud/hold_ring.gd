class_name HoldRing
extends Control
## A 22 px ring filling clockwise from the top while a hold action charges
## (InputRouter.hold_progress), drawn on the box the action belongs to.

const D: float = 22.0
const WIDTH: float = 3.5

var fraction: float = 0.0
var target: StringName = &""  # the box it sits on


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(D, D)
	visible = false


func set_progress(f: float) -> void:
	fraction = clampf(f, 0.0, 1.0)
	visible = fraction > 0.0 and fraction < 1.0
	queue_redraw()


func _draw() -> void:
	var c := Vector2(D, D) * 0.5
	var r: float = D * 0.5 - WIDTH * 0.5
	draw_circle(c, D * 0.5, Color(HudStyle.PANEL, 0.9), true, -1.0, true)
	draw_arc(c, r, 0.0, TAU, 32, HudStyle.TRACK, WIDTH, true)
	if fraction > 0.0:
		var a0: float = -PI * 0.5
		draw_arc(
			c, r, a0, a0 + TAU * fraction, maxi(4, int(32 * fraction)), HudStyle.TEXT, WIDTH, true
		)
