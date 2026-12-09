class_name DockZone
extends Node3D
## The dock zone of a single-dock island (ticket 23): a RADIUS circle around the dock's approach
## point. Drawn on the water as a dashed gold ring with white floats, fading in from 400 m to
## 250 m, with a "Dock zone · enter below 3 kn" label until the boat is inside; green while
## docking here; after cast off it fades out over 3 s once the boat leaves the zone.
## Inside below 3 kn the prompt "A: Dock" shows for 2 s, then docking starts (A at once). After
## B cancels, it is not offered again until the boat leaves the zone or goes over 3 kn and back
## below; after a cast off, until the boat leaves. With auto-sail bound for this dock, docking
## starts on entering. While auto-sail motors clear to hoist (ticket 85) the prompt does not run
## out on its own. DockingSequence ticks it after the boat step.

const RADIUS: float = 40.0  # DockingConfig.zone_radius_m; ticket 08 reads this
const KN: float = 0.514444
const GOLD := Color("#e2b33c")
const GREEN := Color("#4ec96b")

var dock: DockData
var sequence: DockingSequence
var center: Vector2 = Vector2.ZERO
var inside: bool = false

var _prompt_t: float = 0.0
var _suppressed: bool = false
var _cancel_rule: bool = false  # suppressed by B: going over 3 kn and back below re-arms
var _was_fast: bool = false
var _after_cast: bool = false
var _fade_t: float = 0.0
var _ring: WaterRibbon
var _floats: Array[MeshInstance3D] = []
var _label: Label3D


func _ready() -> void:
	center = DockPath.approach_point(dock)
	var c: DockingConfig = sequence.cfg
	_ring = WaterRibbon.new()
	_ring.name = "Ring"
	_ring.points = WaterRibbon.circle(center, radius(), c.ring_vertices)
	_ring.closed = true
	_ring.width = c.ring_width_m
	_ring.dashes = c.ring_dashes
	add_child(_ring)
	for i: int in c.ring_floats:
		var f: MeshInstance3D = WaterRibbon.make_float()
		add_child(f)
		_floats.append(f)
	_label = Label3D.new()
	_label.text = tr("DOCK_ZONE_LABEL")
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 64
	_label.outline_size = 12
	_label.pixel_size = c.label_text_m / 64.0
	_label.fixed_size = false
	_label.no_depth_test = false
	_label.modulate = Color(1, 1, 1)
	_label.outline_modulate = Color(0.04, 0.1, 0.15, 0.85)
	add_child(_label)
	visible = false


func radius() -> float:
	return sequence.cfg.zone_radius_m


func tick(dt: float) -> void:
	var p: BoatPhysics = sequence.boat.physics
	var c: DockingConfig = sequence.cfg
	inside = p.pos.distance_to(center) < radius()
	var slow: bool = p.sog < c.trigger_kn * KN
	if not inside:
		_suppressed = false
		_was_fast = false
	elif _suppressed and _cancel_rule:
		if not slow:
			_was_fast = true
		elif _was_fast:
			_suppressed = false
	if sequence.state != DockingSequence.State.NONE or Game.mode != &"cruise":
		_drop_prompt()
		return
	if inside and _auto_bound():
		_drop_prompt()
		sequence.dock_at_best(dock)
		return
	var anchored: bool = sequence.boat.anchor.state != Anchor.State.UP
	if inside and slow and not _suppressed and not anchored:
		if sequence.offer_prompt(self, &"dock"):
			_prompt_t += dt
			if _prompt_t >= c.prompt_s - 1e-6 and not sequence.boat.autopilot.leaving():
				accept()
		return
	_drop_prompt()


## A on the prompt, or the prompt's time ran out.
func accept() -> void:
	_drop_prompt()
	sequence.dock_at_best(dock)


## Autopilot.request_docking: starts when it names this dock.
func auto_request(id: StringName) -> bool:
	if id != dock.id or _suppressed:
		return false
	return sequence.dock_at_best(dock)


func on_ended(id: StringName, reason: StringName) -> void:
	if id != dock.id:
		return
	_suppressed = true
	_cancel_rule = reason == &"cancel"
	_was_fast = false
	if reason == &"cast_off":
		_after_cast = true
		_fade_t = 0.0


func prompting() -> bool:
	return sequence.prompt_owner == self


func _auto_bound() -> bool:
	var ap: Autopilot = sequence.boat.autopilot
	return (
		not _suppressed
		and ap.enabled
		and ap.destination_kind == &"dock"
		and ap.destination_id == dock.id
	)


func _drop_prompt() -> void:
	_prompt_t = 0.0
	sequence.withdraw_prompt(self)


func _process(delta: float) -> void:
	if sequence == null or sequence.boat == null:
		return
	var c: DockingConfig = sequence.cfg
	var bp: BoatPhysics = sequence.boat.physics
	var d: float = bp.pos.distance_to(dock.position)
	var a: float = clampf((c.ring_far_m - d) / maxf(c.ring_far_m - c.ring_near_m, 1.0), 0.0, 1.0)
	if _after_cast:
		if not inside:
			_fade_t += delta
		a *= 1.0 - clampf(_fade_t / maxf(c.ring_after_fade_s, 1e-3), 0.0, 1.0)
		if d > c.ring_far_m:
			_after_cast = false
	visible = a > 0.001 and Game.mode == &"cruise"
	if not visible:
		return
	var docking_here: bool = (
		sequence.state == DockingSequence.State.APPROACHING and sequence.dock == dock
	)
	_ring.set_color(GREEN if docking_here else GOLD)
	_ring.set_alpha(a)
	_ring.rebuild()
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	for i: int in _floats.size():
		var ang: float = TAU * (float(i) + 0.5) / float(_floats.size())
		var q: Vector2 = center + Vector2(sin(ang), -cos(ang)) * radius()
		_floats[i].position = Vector3(q.x, Waves.height(q) + 0.05, q.y)
		_floats[i].scale = Vector3.ONE * WaterRibbon.far_scale(cam, _floats[i].position, c)
		_floats[i].visible = not (Seabed.has_region() and Seabed.is_land(q))
	_label.visible = not inside and not docking_here
	if _label.visible:
		var dir: Vector2 = bp.pos - center
		var q: Vector2 = (
			center + (dir.normalized() if dir.length() > 0.1 else Vector2.UP) * radius()
		)
		_label.position = Vector3(q.x, Waves.height(q) + c.label_height_m, q.y)
		_label.scale = Vector3.ONE * WaterRibbon.label_scale(cam, _label.position, c)
		_label.modulate.a = a
		_label.outline_modulate.a = 0.85 * a
