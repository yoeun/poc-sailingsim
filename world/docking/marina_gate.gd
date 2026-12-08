class_name MarinaGate
extends Node3D
## The entrance gate of a marina (ticket 23; Port Calder, Port Harlow): a dashed gold line with
## 4 floats across the gap between the breakwater heads, no ring. Within 300 m the banner shows
## the berth picker (Cargo quay · Fuel dock · Visitor slip; D-pad left / right) and the input
## context is MARINA_APPROACH. Crossing the line inward below 3 kn starts docking at the picked
## dock: the gate turns green, a dashed green path runs on the water from the boat through the
## fairway to the berth, and the berth glows green. Inside the breakwater: a 3 kn limit
## ("Slow: 3 kn limit", at most every 10 s) and contact causes no damage in Cruise. With
## auto-sail bound for one of its docks, docking starts within the zone radius of the entrance
## point (auto-sail's destination for a marina dock). DockingSequence ticks it.

const KN: float = 0.514444
const GOLD := Color("#e2b33c")
const GREEN := Color("#4ec96b")
const LINE_INSET_M: float = 2.0  # the line ends this far inside the dry rubble at each head
const BERTH_GLOW := Vector2(3.8, 10.6)  # outline width and length around a berth
const PATH_STEP_M: float = 1.0
const GATE_WIDTH_SCALE: float = 1.8  # the gate line is seen end-on: drawn wider than the ring
const GATE_FLOAT_SCALE: float = 1.8
const ORDER: Array[String] = ["_cargo", "_fuel", "_visitor"]

var sequence: DockingSequence
var marina_docks: Array[DockData] = []  # cargo, fuel, visitor (sorted at _ready)
var choice: int = 0
var marina: IslandShapes.MarinaShape
var gate_c: Vector2 = Vector2.ZERO
var gate_a: Vector2 = Vector2.ZERO
var gate_b: Vector2 = Vector2.ZERO
var out_dir: Vector2 = Vector2.RIGHT  # out to sea through the gap
var entrance: Vector2 = Vector2.ZERO
var in_basin: bool = false

var _prev_side: float = NAN
var _warn_t: float = 0.0
var _suppressed: bool = false
var _line: WaterRibbon
var _path: WaterRibbon
var _glow: WaterRibbon
var _floats: Array[MeshInstance3D] = []


func _ready() -> void:
	marina_docks.sort_custom(func(a: DockData, b: DockData) -> bool: return _rank(a) < _rank(b))
	marina = DockPath.marina_of(marina_docks[0])
	var heads: Array[Vector2] = marina.heads()
	var inset: float = marina.mound_half_m() + LINE_INSET_M
	gate_a = marina.world_ab(heads[0].x, heads[0].y + inset)
	gate_b = marina.world_ab(heads[1].x, heads[1].y - inset)
	gate_c = DockPath.gate_center(marina)
	entrance = marina_docks[0].entrance_point
	out_dir = (entrance - gate_c).normalized()
	choice = default_choice()
	var c: DockingConfig = sequence.cfg
	_line = _ribbon("GateLine", c.ring_width_m * GATE_WIDTH_SCALE)
	var pts := PackedVector2Array()
	for i: int in 21:
		pts.append(gate_a.lerp(gate_b, float(i) / 20.0))
	_line.points = pts
	_line.dashes = 8
	_path = _ribbon("Path", c.path_width_m)
	_path.dash_per_m = 1.0 / c.path_dash_m
	_path.set_color(GREEN)
	_glow = _ribbon("BerthGlow", 0.35)
	_glow.closed = true
	_glow.set_duty(1.0)
	_glow.set_color(GREEN)
	for i: int in c.gate_floats:
		var f: MeshInstance3D = WaterRibbon.make_float()
		add_child(f)
		_floats.append(f)
	visible = false


## Cargo quay when a contract ends here (ticket 24: Economy.has_delivery_at; until then always),
## else the visitor slips.
func default_choice() -> int:
	var econ: Node = get_node_or_null(^"/root/Economy")
	for i: int in marina_docks.size():
		if String(marina_docks[i].id).ends_with("_cargo"):
			if econ == null or bool(econ.call(&"has_delivery_at", marina_docks[i].id)):
				return i
	return marina_docks.size() - 1


func chosen() -> DockData:
	return marina_docks[clampi(choice, 0, marina_docks.size() - 1)]


## D-pad right (+1) / left (−1); while docking here the path is rebuilt to the new pick.
func cycle(step: int) -> void:
	choice = posmod(choice + step, marina_docks.size())
	if sequence.state == DockingSequence.State.APPROACHING and marina_docks.has(sequence.dock):
		sequence.reroute(chosen())


## Banner names of the choices, in order.
func choice_names() -> Array[String]:
	var out: Array[String] = []
	for d: DockData in marina_docks:
		var s: String = String(d.id)
		if s.ends_with("_cargo"):
			out.append(tr("BERTH_CARGO"))
		elif s.ends_with("_fuel"):
			out.append(tr("BERTH_FUEL"))
		else:
			out.append(tr("BERTH_VISITOR"))
	return out


func tick(dt: float) -> void:
	var p: BoatPhysics = sequence.boat.physics
	var c: DockingConfig = sequence.cfg
	var cruise: bool = Game.mode == &"cruise"
	var idle: bool = sequence.state == DockingSequence.State.NONE
	if cruise and idle and p.pos.distance_to(gate_c) < c.gate_range_m:
		sequence.picker_gate = self
	var rel: Vector2 = p.pos - gate_c
	var side: float = rel.dot(out_dir)
	var half: float = gate_a.distance_to(gate_b) * 0.5
	var crossed: bool = not is_nan(_prev_side) and _prev_side > 0.0 and side <= 0.0
	_prev_side = side
	if crossed and absf(rel.dot(out_dir.orthogonal())) < half and cruise and idle:
		if p.sog < c.trigger_kn * KN:
			sequence.dock_at_best(chosen())
	if p.pos.distance_to(entrance) > c.zone_radius_m:
		_suppressed = false
	elif cruise and idle and not _suppressed:
		var ap: Autopilot = sequence.boat.autopilot
		if ap.enabled and ap.destination_kind == &"dock":
			auto_request(ap.destination_id)
	_tick_basin(dt, p)


## Autopilot.request_docking (or arriving at the entrance): docks at the named marina dock.
func auto_request(id: StringName) -> bool:
	if _suppressed:
		return false
	for i: int in marina_docks.size():
		if marina_docks[i].id == id:
			choice = i
			return sequence.dock_at_best(marina_docks[i])
	return false


func on_ended(id: StringName, _reason: StringName) -> void:
	for d: DockData in marina_docks:
		if d.id == id:
			_suppressed = true


func _tick_basin(dt: float, p: BoatPhysics) -> void:
	var was: bool = in_basin
	in_basin = DockPath.in_basin(marina, p.pos)
	if sequence.hull_contact != null and (in_basin or was):
		sequence.hull_contact.damage_enabled = not (in_basin and Game.mode == &"cruise")
	_warn_t = maxf(_warn_t - dt, 0.0)
	var c: DockingConfig = sequence.cfg
	if in_basin and not sequence.is_busy() and not sequence.is_docked():
		if p.sog > c.basin_limit_kn * KN and _warn_t <= 0.0:
			_warn_t = c.basin_warn_s
			Events.message.emit(tr("MSG_BASIN_LIMIT"), &"warning")


func _rank(d: DockData) -> int:
	for i: int in ORDER.size():
		if String(d.id).ends_with(ORDER[i]):
			return i
	return ORDER.size()


func _ribbon(n: String, w: float) -> WaterRibbon:
	var r := WaterRibbon.new()
	r.name = n
	r.width = w
	add_child(r)
	return r


func _process(_delta: float) -> void:
	if sequence == null or sequence.boat == null or marina == null:
		return
	var c: DockingConfig = sequence.cfg
	var bp: BoatPhysics = sequence.boat.physics
	var d: float = bp.pos.distance_to(gate_c)
	var a: float = clampf((c.ring_far_m - d) / maxf(c.ring_far_m - c.ring_near_m, 1.0), 0.0, 1.0)
	visible = a > 0.001 and Game.mode == &"cruise"
	if not visible:
		return
	var here: bool = (
		sequence.state == DockingSequence.State.APPROACHING and marina_docks.has(sequence.dock)
	)
	_line.set_color(GREEN if here else GOLD)
	_line.set_alpha(a)
	_line.rebuild()
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	for i: int in _floats.size():
		var q: Vector2 = gate_a.lerp(gate_b, (float(i) + 0.5) / float(_floats.size()))
		_floats[i].position = Vector3(q.x, Waves.height(q) + 0.05, q.y)
		_floats[i].scale = (
			Vector3.ONE * GATE_FLOAT_SCALE * WaterRibbon.far_scale(cam, _floats[i].position, c)
		)
	_path.visible = here
	_glow.visible = here
	if not here:
		return
	_path.points = _remaining_path()
	_path.rebuild()
	var b: Transform3D = sequence.dock.berths[sequence.berth_index]
	var o := Vector2(b.origin.x, b.origin.z)
	var f: Vector2 = DockPath.heading_vec(DockPath.berth_heading(b))
	var s := Vector2(-f.y, f.x)
	var hw: float = BERTH_GLOW.x * 0.5
	var hl: float = BERTH_GLOW.y * 0.5
	_glow.points = PackedVector2Array(
		[o + f * hl + s * hw, o - f * hl + s * hw, o - f * hl - s * hw, o + f * hl - s * hw]
	)
	_glow.rebuild()


## The glide's samples from where the boat is to the berth, every PATH_STEP_M.
func _remaining_path() -> PackedVector2Array:
	var pts: PackedVector2Array = sequence.path_points
	var out := PackedVector2Array()
	var acc: float = 0.0
	var last := Vector2.INF
	for i: int in pts.size():
		if i > 0:
			acc += pts[i].distance_to(pts[i - 1])
		if acc < sequence.path_s:
			continue
		if last == Vector2.INF or pts[i].distance_to(last) >= PATH_STEP_M or i == pts.size() - 1:
			out.append(pts[i])
			last = pts[i]
	return out
