class_name CourseLine
extends RefCounted
## Chart overlay (ticket 21): a 2 px dashed purple line from the boat to the destination and
## the destination badge (the HUD's destination icon). Drawn by the full chart and the round
## depth chart; on a round chart a destination outside the circle puts its badge on the ring
## (like the N badge), clear of the depth number inside the bottom of the circle.
## Use `draw` as a ChartView overlay; set `autopilot` (the one owner of the destination).

var autopilot: Autopilot


func draw(view: ChartView) -> void:
	if autopilot == null or autopilot.destination_kind == &"" or view.physics == null:
		return
	var ci: Control = view.canvas()
	var a: Vector2 = view.world_to_view(view.physics.pos)
	var b: Vector2 = view.world_to_view(autopilot.destination)
	var r: float = ChartStyle.DEST_BADGE_R
	var badge: Vector2 = b
	if view.circular:
		var c: Vector2 = view.size * 0.5
		var rim: float = view.view_radius_px() - ChartStyle.RING_PX * 0.5
		if badge.distance_to(c) > rim - r:
			badge = c + (badge - c).normalized() * rim
			r = ChartStyle.BADGE_PX * 0.5
	else:
		var inner := Rect2(Vector2.ZERO, view.size).grow(-(r + 2.0))
		badge = badge.clamp(inner.position, inner.end)
	if a.distance_to(b) > 1.0:
		var end: Vector2 = b if badge == b else badge
		ci.draw_dashed_line(
			a, end, ChartStyle.COURSE, ChartStyle.COURSE_PX, ChartStyle.COURSE_DASH_PX, true, true
		)
	ChartSymbols.dest_badge(ci, badge, r)
