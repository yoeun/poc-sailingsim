class_name MooringPickup
extends Node3D
## Mooring balls in Cruise (ticket 23, spec I18: picked up automatically, free): each MOORING
## mark has a pickup zone (no ring; the ball shows a small gold halo within 150 m). Entering it
## below 2 kn shows "A: Pick up mooring" for 2 s (A at once), then DockingSequence glides the
## boat to its bow 3 m downwind of the ball and moors it. After a cast off from a ball it is not
## offered again until the boat has left that ball's zone. While auto-sail motors clear to hoist
## (ticket 85) the prompt does not run out on its own (A still picks up). DockingSequence ticks it.

const KN: float = 0.514444
const GOLD := Color("#e2b33c")
const HALO_R: float = 1.3
const HALO_POINTS: int = 20

var sequence: DockingSequence
var balls: Array[MarkData] = []
var candidate: MarkData

var _prompt_t: float = 0.0
var _suppressed: StringName = &""
var _halos: Array[WaterRibbon] = []


func _ready() -> void:
	for b: MarkData in balls:
		var h := WaterRibbon.new()
		h.name = "Halo_%s" % b.id
		h.points = WaterRibbon.circle(b.position, HALO_R, HALO_POINTS)
		h.closed = true
		h.width = 0.28
		h.set_duty(1.0)
		h.set_color(GOLD)
		h.visible = false
		add_child(h)
		_halos.append(h)


func tick(dt: float) -> void:
	var p: BoatPhysics = sequence.boat.physics
	var c: DockingConfig = sequence.cfg
	var near: MarkData = nearest(p.pos)
	if _suppressed != &"" and (near == null or near.id != _suppressed):
		_suppressed = &""
	if sequence.state != DockingSequence.State.NONE or Game.mode != &"cruise":
		_drop()
		return
	var slow: bool = p.sog < c.mooring_trigger_kn * KN
	var anchored: bool = sequence.boat.anchor.state != Anchor.State.UP
	if near != null and near.id != _suppressed and slow and not anchored:
		if sequence.offer_prompt(self, &"mooring"):
			candidate = near
			_prompt_t += dt
			if _prompt_t >= c.prompt_s - 1e-6 and not sequence.boat.autopilot.leaving():
				accept()
		return
	_drop()


## The ball whose pickup zone the boat is in (the nearest), or null.
func nearest(pos: Vector2) -> MarkData:
	var best: MarkData = null
	var best_d: float = sequence.cfg.mooring_zone_m
	for b: MarkData in balls:
		var d: float = pos.distance_to(b.position)
		if d < best_d:
			best_d = d
			best = b
	return best


func accept() -> void:
	var b: MarkData = candidate
	_drop()
	if b != null:
		sequence.start_mooring(b)


func on_ended(id: StringName, _reason: StringName) -> void:
	for b: MarkData in balls:
		if b.id == id:
			_suppressed = id


func _drop() -> void:
	_prompt_t = 0.0
	sequence.withdraw_prompt(self)


func _process(_delta: float) -> void:
	if sequence == null or sequence.boat == null:
		return
	var pos: Vector2 = sequence.boat.physics.pos
	var on: bool = Game.mode == &"cruise"
	for i: int in balls.size():
		var h: WaterRibbon = _halos[i]
		var d: float = pos.distance_to(balls[i].position)
		h.visible = on and d < sequence.cfg.mooring_halo_m
		if h.visible:
			h.set_alpha(clampf((sequence.cfg.mooring_halo_m - d) / 30.0, 0.0, 1.0))
			h.rebuild()
