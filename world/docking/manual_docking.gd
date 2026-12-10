class_name ManualDocking
extends Node
## Manual docking in Learn (ticket 58): the player brings the boat alongside a dock edge (a
## ContactShape box with secure_edge) under power and holds A to secure it: the boat eases to
## the fender gap, parallel to the face, and lies there asleep with fenders and lines out. Hold
## A again casts off. Near a mooring ball (its MooringPennant) hold A picks up the pennant: a
## line constraint at the bow, the boat swings to it like at anchor. Lesson starts put the boat
## at a berth or on a ball (place_at_berth). Child of World in Learn mode only; World ticks it
## after the boat step. Cruise keeps its automatic docking (DockingSequence, ticket 23).

signal state_changed(state: State)

enum State { FREE, SECURED, MOORED }

const SECURE_DIST_M := 1.0
const SECURE_ANGLE_DEG := 10.0
const SECURE_SPEED_MPS := 0.2
const CONTEXT_DIST_M := 1.5
const CONTEXT_SPEED_KN := 0.3
const MOOR_BOW_DIST_M := 2.0
const MOOR_SPEED_MPS := 0.3
const PENNANT_M := 8.0
const KN: float = 0.514444
## The hull outline's side points between x = −3 and +3 m (starboard; port mirrors them).
const FENDER_GAP_M: float = 0.4  # hull side to the face once secured (the fenders)
const EASE_S: float = 2.0
const BERTH_NEAR_M: float = 3.0  # secured_berth: a berth marker this close to the CoG
const EDGE_QUERY_M: float = 8.0  # edges are looked for within this of the CoG
const BALL_QUERY_M: float = 30.0
const LINE_REACH_M: float = 7.0
const NEAR_PENNANT_M: float = 250.0  # pennants nearer the boat than this update every tick
const FAR_PENNANT_S: float = 0.5  # the others every half second

var state: State = State.FREE
var secured_to: StringName  # dock id or mooring mark id
var secured_berth: int = -1  # index into DockData.berths of the nearest berth marker within 3 m, else -1
var boat: PlayerBoat
var docks: Array[DockData] = []
var balls: Array[MarkData] = []
var pennants: Dictionary = {}  # mark id -> MooringPennant
var cfg: DockingConfig = DockPath.cfg()

var _edge: ContactShape = null  # the edge the boat is secured to
var _ball: MarkData = null  # the ball the boat is moored to
var _line_fn: Callable = Callable()
var _ease_t: float = -1.0  # seconds into the ease to the berth; < 0 = not easing
var _from_pos: Vector2 = Vector2.ZERO
var _from_psi: float = 0.0
var _from_heel: float = 0.0
var _to_pos: Vector2 = Vector2.ZERO
var _to_psi: float = 0.0
var _side: float = 1.0
var _far_dt: float = 0.0


## The boat type of the boat (ticket 86: bow point, propeller, hull side and outline).
func _type() -> BoatType:
	return BoatTypes.of_physics(boat.physics if boat != null else null)


func _ready() -> void:
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)


func _exit_tree() -> void:
	if InputRouter.command.is_connected(_on_command):
		InputRouter.command.disconnect(_on_command)
	_set_ctx(false)
	if boat != null and is_instance_valid(boat) and boat.physics != null:
		boat.physics.external_forces.erase(_line_fn)


## Wires the boat, the region's docks and a MooringPennant for every MOORING mark.
func setup(b: PlayerBoat, dock_list: Array[DockData], marks: Array[MarkData]) -> void:
	boat = b
	docks = dock_list
	for m: MarkData in marks:
		if m.kind != MarkData.Kind.MOORING:
			continue
		balls.append(m)
		var pn := MooringPennant.new()
		pn.name = "Pennant_%s" % m.id
		pn.mark = m
		add_child(pn)
		pennants[m.id] = pn


# --- queries ---


## The nearest secure edge: { "shape": ContactShape, "dist": float (hull to face, m),
## "angle_deg": float (heading vs edge, 0–90), "side": int (+1 starboard) } or {}.
func nearest_edge() -> Dictionary:
	var p: BoatPhysics = boat.physics
	var r := Vector2(EDGE_QUERY_M, EDGE_QUERY_M)
	var best: Dictionary = {}
	var best_d: float = INF
	for sh: ContactShape in ContactWorld.query(Rect2(p.pos - r, r * 2.0)):
		if not sh.secure_edge or sh.kind != ContactShape.Kind.BOX:
			continue
		if not sh.reaches_water(Waves.tide_m):
			continue
		var face: Array = face_of(sh, p.pos)
		var d: float = _side_dist(face[0], face[1], face[2])
		if d < best_d:
			best_d = d
			var t: Vector2 = (face[1] - face[0]).normalized()
			var c: float = clampf(absf(p.forward().dot(t)), 0.0, 1.0)
			var mid: Vector2 = (face[0] + face[1]) * 0.5
			var side: int = 1 if (mid - p.pos).dot(p.starboard()) >= 0.0 else -1
			best = {"shape": sh, "dist": d, "angle_deg": rad_to_deg(acos(c)), "side": side}
	return best


## The box face of sh nearest q: [a, b, outward normal] (world x, z).
static func face_of(sh: ContactShape, q: Vector2) -> Array:
	var d: Vector2 = q - sh.center
	var lx: float = d.dot(sh.axis_x)
	var lz: float = d.dot(sh.axis_z)
	var hx: float = sh.half_extents.x
	var hz: float = sh.half_extents.y
	if absf(lx) - hx >= absf(lz) - hz:
		var n: Vector2 = sh.axis_x * (1.0 if lx >= 0.0 else -1.0)
		var c: Vector2 = sh.center + n * hx
		return [c - sh.axis_z * hz, c + sh.axis_z * hz, n]
	var nz: Vector2 = sh.axis_z * (1.0 if lz >= 0.0 else -1.0)
	var cz: Vector2 = sh.center + nz * hz
	return [cz - sh.axis_x * hx, cz + sh.axis_x * hx, nz]


## The nearest ball: { "mark": MarkData, "bow_dist": float (bow to the ball or its pick-up
## float, whichever is nearer) } or {}.
func nearest_ball() -> Dictionary:
	var bow: Vector2 = _bow()
	var best: Dictionary = {}
	var best_d: float = BALL_QUERY_M
	for m: MarkData in balls:
		var d: float = bow.distance_to(m.position)
		var pn: MooringPennant = pennants.get(m.id)
		if pn != null and not pn.attached:
			d = minf(d, bow.distance_to(pn.float_pos))
		if d < best_d:
			best_d = d
			best = {"mark": m, "bow_dist": d}
	return best


## "" when Secure would work now, else the reason's tr key (MSG_SECURE_*).
func can_secure() -> String:
	var e: Dictionary = nearest_edge()
	if e.is_empty() or float(e["dist"]) > SECURE_DIST_M:
		return "MSG_SECURE_TOO_FAR"
	if float(e["angle_deg"]) > SECURE_ANGLE_DEG:
		return "MSG_SECURE_NOT_LINED_UP"
	if boat.physics.sog >= SECURE_SPEED_MPS:
		return "MSG_SECURE_MOVING"
	return ""


func can_moor() -> String:
	var b: Dictionary = nearest_ball()
	if b.is_empty() or float(b["bow_dist"]) > MOOR_BOW_DIST_M:
		return "MSG_MOOR_TOO_FAR"
	if boat.physics.sog >= MOOR_SPEED_MPS:
		return "MSG_SECURE_MOVING"
	return ""


## The ball's centre is inside the hull outline (world).
func ball_under_hull(mark: MarkData) -> bool:
	return Geometry2D.is_point_in_polygon(mark.position, _world_outline())


## The prop point (x −3.4 m) within dist_m of the pennant line (ball to float, or ball to bow
## while moored to it).
func prop_near_pennant(mark: MarkData, dist_m: float) -> bool:
	var p: BoatPhysics = boat.physics
	var prop: Vector2 = p.pos + p.forward() * _type().motor.prop_x_m
	var end: Vector2 = mark.position
	var pn: MooringPennant = pennants.get(mark.id)
	if state == State.MOORED and _ball == mark:
		end = _bow()
	elif pn != null:
		end = pn.float_pos
	var c: Vector2 = Geometry2D.get_closest_point_to_segment(prop, mark.position, end)
	return c.distance_to(prop) <= dist_m


## What the alongside prompt shows: &"secure", &"mooring", &"cast_off" or &"".
func prompt_kind() -> StringName:
	if state != State.FREE:
		return &"cast_off"
	if _ball_near():
		return &"mooring"
	if _edge_near():
		return &"secure"
	return &""


# --- actions ---


## Hold A: secure, pick up, or cast off, with the reason as a warning when it cannot.
func on_secure() -> void:
	if state != State.FREE:
		cast_off()
		return
	var b: Dictionary = nearest_ball()
	var e: Dictionary = nearest_edge()
	if not b.is_empty() and (e.is_empty() or float(b["bow_dist"]) < float(e["dist"])):
		var why: String = can_moor()
		if why != "":
			Events.message.emit(tr(why), &"warning")
			return
		moor()
		return
	var reason: String = can_secure()
	if reason == "MSG_SECURE_NOT_LINED_UP":
		Events.message.emit(tr(reason) % roundi(float(e["angle_deg"])), &"warning")
	elif reason != "":
		Events.message.emit(tr(reason), &"warning")
	else:
		secure()


## Secures to the nearest edge: eases to the fender gap, parallel, over EASE_S, then the props.
func secure() -> void:
	var e: Dictionary = nearest_edge()
	if e.is_empty() or state != State.FREE:
		return
	var sh: ContactShape = e["shape"]
	var p: BoatPhysics = boat.physics
	var face: Array = face_of(sh, p.pos)
	var a: Vector2 = face[0]
	var t: Vector2 = (face[1] - a).normalized()
	var n: Vector2 = face[2]
	var psi: float = DockPath.bearing(Vector2.ZERO, t)
	if absf(angle_difference(p.heading, psi)) > PI * 0.5:
		psi = wrapf(psi + PI, 0.0, TAU)
	var half_beam: float = 0.0
	for sp: Vector2 in _type().dock_side_points:
		half_beam = maxf(half_beam, sp.y)
	_from_pos = p.pos
	_from_psi = p.heading
	_from_heel = p.heel
	_to_pos = a + t * (p.pos - a).dot(t) + n * (half_beam + FENDER_GAP_M)
	_to_psi = psi
	_ease_t = 0.0
	_secure_to(sh, sh.dock_id, _berth_near(sh.dock_id, p.pos), int(e["side"]))
	Events.message.emit(tr("MSG_SECURED"), &"info")


## Lines off (SECURED) or the mooring dropped (MOORED): the boat is free where it lies.
func cast_off() -> void:
	var p: BoatPhysics = boat.physics
	var id: StringName = secured_to
	match state:
		State.SECURED:
			boat.props.hide_props()
			p.sleeping = false
			_stop(p)
			_ease_t = -1.0
			_edge = null
			_free(id, "MSG_LINES_OFF")
		State.MOORED:
			p.external_forces.erase(_line_fn)
			var pn: MooringPennant = pennants.get(id)
			if pn != null:
				pn.drop()
			boat.nav_lights.moored = false
			_ball = null
			_free(id, "MSG_MOORING_DROPPED")


## Picks up the nearest ball's pennant: the 8 m line constraint at the bow.
func moor() -> void:
	var b: Dictionary = nearest_ball()
	if b.is_empty() or state != State.FREE:
		return
	_moor_to(b["mark"] as MarkData)
	Events.message.emit(tr("MSG_MOORING_PICKED_UP"), &"info")


## Lesson start: "<dock_id>#<n>" puts the boat on DockData.berths[n] and secures it there (no
## ease, no message); a mooring mark id puts the bow 8 m downwind of the ball, into the wind,
## and moors it.
func place_at_berth(id: StringName) -> void:
	var p: BoatPhysics = boat.physics
	var s: String = String(id)
	if s.contains("#"):
		var dock_id := StringName(s.get_slice("#", 0))
		var i: int = s.get_slice("#", 1).to_int()
		var d: DockData = _dock(dock_id)
		if d == null or i < 0 or i >= d.berths.size():
			push_warning("ManualDocking: no berth %s" % s)
			return
		var b: Transform3D = d.berths[i]
		p.pos = Vector2(b.origin.x, b.origin.z)
		p.heading = DockPath.berth_heading(b)
		p.heel = 0.0
		_stop(p)
		var e: Dictionary = nearest_edge()
		var sh: ContactShape = e.get("shape") as ContactShape
		_ease_t = -1.0
		_secure_to(sh, dock_id, i, int(e.get("side", 1)))
		return
	for m: MarkData in balls:
		if m.id != id:
			continue
		var from: float = _wind_from(m.position)
		var bow: Vector2 = m.position - DockPath.heading_vec(from) * PENNANT_M
		p.pos = bow - DockPath.heading_vec(from) * _type().bow_point_x
		p.heading = from
		p.heel = 0.0
		_stop(p)
		boat.snap_visual()
		_moor_to(m)
		return
	push_warning("ManualDocking: no berth or mooring %s" % s)


# --- per tick ---


## World.sim_step, after the boat step: the ease and hold at a berth, the pennants, the context.
func tick(dt: float) -> void:
	if boat == null:
		return
	var p: BoatPhysics = boat.physics
	if state == State.SECURED:
		_hold(p, dt)
	_far_dt += dt
	var far_due: bool = _far_dt >= FAR_PENNANT_S
	for pn: MooringPennant in pennants.values():
		if pn.attached or p.pos.distance_to(pn.mark.position) < NEAR_PENNANT_M:
			pn.tick(dt, boat)
		elif far_due:  # far from the boat: a slow update is enough (and saves sim time)
			pn.tick(_far_dt, boat)
	if far_due:
		_far_dt = 0.0
	_set_ctx(state != State.FREE or _edge_near() or _ball_near())


func _hold(p: BoatPhysics, dt: float) -> void:
	if _ease_t >= 0.0:
		_ease_t += dt
		var w: float = smoothstep(0.0, EASE_S, _ease_t)
		p.pos = _from_pos.lerp(_to_pos, w)
		p.heading = wrapf(lerp_angle(_from_psi, _to_psi, w), 0.0, TAU)
		p.heel = _from_heel * (1.0 - w)
		if _ease_t >= EASE_S:
			_ease_t = -1.0
			p.pos = _to_pos
			p.heading = _to_psi
			p.heel = 0.0
			_show_props()
	_stop(p)


func _edge_near() -> bool:
	if boat.physics.sog >= CONTEXT_SPEED_KN * KN:
		return false
	var e: Dictionary = nearest_edge()
	return not e.is_empty() and float(e["dist"]) <= CONTEXT_DIST_M


func _ball_near() -> bool:
	if boat.physics.sog >= MOOR_SPEED_MPS:
		return false
	var b: Dictionary = nearest_ball()
	return not b.is_empty() and float(b["bow_dist"]) <= MOOR_BOW_DIST_M


# --- helpers ---


func _secure_to(sh: ContactShape, dock_id: StringName, berth: int, side: int) -> void:
	var p: BoatPhysics = boat.physics
	_edge = sh
	_side = float(side)
	p.sleeping = true
	_stop(p)
	secured_to = dock_id
	secured_berth = berth
	_set_state(State.SECURED)
	if _ease_t < 0.0:
		_show_props()
	Events.boat_secured.emit(secured_to, secured_berth)


func _moor_to(m: MarkData) -> void:
	var p: BoatPhysics = boat.physics
	_ball = m
	secured_to = m.id
	secured_berth = -1
	_line_fn = _line_force
	if not p.external_forces.has(_line_fn):
		p.external_forces.append(_line_fn)
	var pn: MooringPennant = pennants.get(m.id)
	if pn != null:
		pn.attach()
	boat.nav_lights.moored = true
	_set_state(State.MOORED)
	Events.boat_secured.emit(m.id, -1)


func _free(id: StringName, msg: String) -> void:
	secured_to = &""
	secured_berth = -1
	_set_state(State.FREE)
	Events.boat_released.emit(id)
	Events.message.emit(tr(msg), &"info")


## The pennant: beyond PENNANT_M from the ball a spring on the excess and a damper on the
## separating speed, at the bow along the line (DockingConfig's mooring numbers).
func _line_force(bp: BoatPhysics, _water_boat: Vector2) -> Vector4:
	if _ball == null:
		return Vector4.ZERO
	var f: Vector2 = bp.forward()
	var s: Vector2 = bp.starboard()
	var d: Vector2 = _ball.position - (bp.pos + f * _type().bow_point_x)
	var dist: float = d.length()
	if dist <= PENNANT_M:
		return Vector4.ZERO
	var nrm: Vector2 = d / dist
	var vel: Vector2 = bp.world_velocity() + bp.yaw_rate * _type().bow_point_x * s
	var opening: float = -vel.dot(nrm)
	var mag: float = maxf(
		cfg.mooring_spring_n_m * (dist - PENNANT_M) + cfg.mooring_damper_ns_m * maxf(opening, 0.0),
		0.0
	)
	var fw: Vector2 = nrm * mag
	var fs: float = fw.dot(s)
	return Vector4(fw.dot(f), fs, _type().bow_point_x * fs, 0.0)


## Fenders on the edge's side, bow and stern lines to the nearest points of the edge.
func _show_props() -> void:
	boat.snap_visual()
	if _edge == null:
		boat.props.show_docked(_side, Vector3.INF, Vector3.INF)
		return
	var p: BoatPhysics = boat.physics
	var f: Vector2 = p.forward()
	var s: Vector2 = p.starboard() * _side
	var bow: Vector3 = _line_end(p.pos + f * (_type().bow_x + 1.5) + s * 2.2)
	var stern: Vector3 = _line_end(p.pos - f * (_type().bow_x + 1.0) + s * 2.2)
	boat.props.show_docked(_side, bow, stern)


func _line_end(q: Vector2) -> Vector3:
	var c: Vector2 = DockPath.shape_closest(_edge, q)
	if c.distance_to(q) > LINE_REACH_M:
		return Vector3.INF
	var top: float = _edge.top_height_m + (Waves.tide_m if _edge.floats else _edge.base_y)
	return Vector3(c.x, top, c.y)


## Shortest distance from the side points (the side facing the face) to the face segment a-b
## with outward normal n; 0 for a point behind the face.
func _side_dist(a: Vector2, b: Vector2, n: Vector2) -> float:
	var p: BoatPhysics = boat.physics
	var f: Vector2 = p.forward()
	var s: Vector2 = p.starboard()
	var best: float = INF
	for sp: Vector2 in _type().dock_side_points:
		for sgn: float in [1.0, -1.0]:
			var q: Vector2 = p.pos + f * sp.x + s * sp.y * sgn
			if (q - a).dot(n) <= 0.0:
				var along: float = (q - a).dot((b - a).normalized())
				if along >= 0.0 and along <= a.distance_to(b):
					return 0.0
			var c: Vector2 = Geometry2D.get_closest_point_to_segment(q, a, b)
			best = minf(best, c.distance_to(q))
	return best


func _berth_near(dock_id: StringName, pos: Vector2) -> int:
	var d: DockData = _dock(dock_id)
	if d == null:
		return -1
	var best: int = -1
	var best_d: float = BERTH_NEAR_M
	for i: int in d.berths.size():
		var o: Vector3 = d.berths[i].origin
		var dd: float = pos.distance_to(Vector2(o.x, o.z))
		if dd <= best_d:
			best_d = dd
			best = i
	return best


func _dock(id: StringName) -> DockData:
	for d: DockData in docks:
		if d.id == id:
			return d
	return null


func _world_outline() -> PackedVector2Array:
	var p: BoatPhysics = boat.physics
	var out := PackedVector2Array()
	for q: Vector2 in _type().outline:
		out.append(p.pos + p.forward() * q.x + p.starboard() * q.y)
	return out


func _bow() -> Vector2:
	var p: BoatPhysics = boat.physics
	return p.pos + p.forward() * _type().bow_point_x


func _wind_from(pos: Vector2) -> float:
	return Wind.main.speed_from_at(pos).y if Wind.main != null else boat.physics.heading


static func _stop(p: BoatPhysics) -> void:
	p.u = 0.0
	p.v = 0.0
	p.yaw_rate = 0.0
	p.heel_rate = 0.0
	p.sog = 0.0
	p.stw = 0.0


func _set_state(s: State) -> void:
	if s == state:
		return
	state = s
	boat.controls.lying_to = s != State.FREE
	state_changed.emit(s)


## Requests or releases LEARN_ALONGSIDE (only this node asks for it; InputRouter.reset clears it).
func _set_ctx(on: bool) -> void:
	var ctx: InputRouter.Context = InputRouter.Context.LEARN_ALONGSIDE
	if on != InputRouter.is_context_active(ctx):
		InputRouter.request_context(ctx, on)


func _on_command(cmd: StringName) -> void:
	if cmd == &"secure":
		on_secure()
