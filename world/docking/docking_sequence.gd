class_name DockingSequence
extends Node
## Automatic docking in Cruise (#55): the approach glide onto a berth, the docked state,
## cast off back to open water, cancel, and mooring ball pickups. Owns the docked state (Tow and
## HullState read it) and the dock zones, marina gates and the mooring pickup, which it ticks
## after the boat step. While it drives the boat the physics sleeps and the boat follows a
## DockPath curve kinematically (pre_physics); while docked it is held at the berth and only bobs
## (post_physics). Child of World; PlayerBoat.docking calls the physics hooks.

signal state_changed(state: State)

enum State { NONE, APPROACHING, DOCKED, CASTING_OFF, MOORING, MOORED }

const KN: float = 0.514444
const ACCEL_MPS2: float = 0.5  # glide speed changes at most this fast (except the final ease)
const LOOKAHEAD_M: float = 3.0  # bends this far ahead already slow the glide
const BEND_WINDOW: int = 2  # samples either side whose bend limits a sample's speed
const MIN_BEND_MPS: float = 0.08
const YAW_HARD_DEG_S: float = 19.5  # the glide's heading never turns faster than this
const MIN_FREE: int = 2  # every harbour keeps this many berths free (spec I18)
const LINE_REACH_M: float = 7.0  # dock lines reach for dock points this far from the cleat

## Issue #57: never restored from a save: they mirror InputRouter contexts and the arrival.
const SAVE_SKIP: Array[String] = ["_automated", "_prompt_ctx", "_marina_ctx", "prompt_kind"]

var cfg: DockingConfig = DockPath.cfg()
var boat: PlayerBoat
var hull_contact: HullContact
var trade_screen: TradeScreen
var state: State = State.NONE
var dock_id: StringName = &""  # current dock (or mooring id)
var berth_index: int = -1  # index into DockData.berths
var dock: DockData  # null while mooring
var mooring: MarkData  # the ball while MOORING / MOORED
var docks: Array[DockData] = []
var zones: Array[Node] = []  # DockZone and MarinaGate nodes
var pickup: MooringPickup
## Berths taken by others (AI boats, #66): dock id -> Array of berth indices.
var occupied: Dictionary = {}
## The prompt that shows (one at a time): its owner (a zone or the pickup) and kind.
var prompt_owner: Node = null
var prompt_kind: StringName = &""
var picker_gate: MarinaGate = null  # the marina whose berth picker shows in the banner
var path_points: PackedVector2Array = PackedVector2Array()  # the glide's samples (path drawing)
var path_s: float = 0.0  # arc length done along path_points

var _cum: PackedFloat32Array = PackedFloat32Array()
var _vmax: PackedFloat32Array = PackedFloat32Array()
var _segments: Array[Dictionary] = []  # queued glides: {curve, reverse, mps, end_mps}
var _gliding: bool = false
var _reverse: bool = false
var _glide_mps: float = 0.0
var _end_mps: float = 0.0
var _v: float = 0.0
var _v_start: float = 0.0
var _t: float = 0.0
var _final: bool = false
var _final_s0: float = 0.0
var _final_r0: float = 0.0
var _final_time: float = 1.0
var _final_t: float = 0.0
var _blend: bool = false
var _pred_pos: Vector2 = Vector2.ZERO
var _pred_vel: Vector2 = Vector2.ZERO
var _pred_psi: float = 0.0
var _cancel_t: float = -1.0
var _cancel_v0: float = 0.0
var _berth_pos: Vector2 = Vector2.ZERO
var _berth_psi: float = 0.0
var _engine_goal: int = -1  # motor lever index to set once running; -2 = stop it
var _astern_t: float = 0.0  # mooring cast off: seconds of slow astern left
var _mooring_fn: Callable = Callable()
var _ball: Vector2 = Vector2.ZERO
var _automated: bool = false
var _prompt_ctx: bool = false
var _marina_ctx: bool = false


func _ready() -> void:
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)


func _exit_tree() -> void:
	if InputRouter.command.is_connected(_on_command):
		InputRouter.command.disconnect(_on_command)
	_set_ctx(InputRouter.Context.AUTOMATED, false)
	_set_ctx(InputRouter.Context.DOCK_PROMPT, false)
	_set_ctx(InputRouter.Context.MARINA_APPROACH, false)
	if boat != null and is_instance_valid(boat):
		boat.docking = null
		if boat.physics != null:
			boat.physics.sleeping = false
			boat.physics.external_forces.erase(_mooring_fn)


## Wires the boat and builds a zone per single dock, a gate per marina and the mooring pickup
## (Cruise only; Learn docking is manual, #83).
func setup(b: PlayerBoat, dock_list: Array[DockData], marks: Array[MarkData]) -> void:
	boat = b
	boat.docking = self
	docks = dock_list
	if not boat.autopilot.request_docking.is_connected(_on_auto_request):
		boat.autopilot.request_docking.connect(_on_auto_request)
	if Game.mode == &"learn":
		return
	var marinas: Dictionary = {}  # island id -> Array[DockData]
	for d: DockData in docks:
		if DockPath.marina_of(d) != null:
			if not marinas.has(d.island_id):
				marinas[d.island_id] = [] as Array[DockData]
			(marinas[d.island_id] as Array[DockData]).append(d)
		elif not d.berths.is_empty():
			var z := DockZone.new()
			z.name = "DockZone_%s" % d.id
			z.dock = d
			z.sequence = self
			add_child(z)
			zones.append(z)
	for id: StringName in marinas.keys():
		var g := MarinaGate.new()
		g.name = "MarinaGate_%s" % id
		g.sequence = self
		g.marina_docks.assign(marinas[id])
		add_child(g)
		zones.append(g)
	pickup = MooringPickup.new()
	pickup.name = "MooringPickup"
	pickup.sequence = self
	for m: MarkData in marks:
		if m.kind == MarkData.Kind.MOORING:
			pickup.balls.append(m)
	add_child(pickup)


## Issue #57: SaveRules refuses a save while busy, so a save holds NONE, DOCKED or MOORED.
func to_dict() -> Dictionary:
	var occ: Dictionary = {}
	for k: Variant in occupied:
		occ[String(k)] = (occupied[k] as Array).duplicate()
	var zs: Dictionary = {}
	for z: Node in zones:
		zs[String(z.name)] = SaveVars.capture(z)
	return {
		"state": State.keys()[state] if not is_busy() else "NONE",
		"dock_id": String(dock_id),
		"berth_index": berth_index,
		"occupied": occ,
		"vars": SaveVars.capture(self, SAVE_SKIP) if not is_busy() else {},
		"zones": zs,
		"pickup": SaveVars.capture(pickup) if pickup != null else {},
	}


## Puts the boat back at the saved berth (asleep) or on the saved mooring, without the arrival's
## trade screen and messages.
func from_dict(d: Dictionary) -> void:
	occupied.clear()
	var occ: Dictionary = d.get("occupied", {})
	for k: Variant in occ:
		occupied[StringName(str(k))] = (occ[k] as Array).map(func(i: Variant) -> int: return int(i))
	var id := StringName(str(d.get("dock_id", "")))
	match SaveVars.enum_index(State.keys(), d.get("state", "NONE")):
		State.DOCKED:
			_restore_docked(dock_by_id(id), int(d.get("berth_index", -1)))
		State.MOORED:
			_restore_moored(id)
	# The timers, the engine goal after a cast off, the zones' suppression after one.
	var v: Dictionary = (d.get("vars", {}) as Dictionary).duplicate()
	for k: String in SAVE_SKIP:
		v.erase(k)
	SaveVars.apply(self, v)
	var zs: Dictionary = d.get("zones", {})
	for z: Node in zones:
		SaveVars.apply(z, zs.get(String(z.name), {}))
	if pickup != null:
		SaveVars.apply(pickup, d.get("pickup", {}))


func _restore_docked(d: DockData, i: int) -> void:
	if d == null or i < 0 or i >= d.berths.size():
		return
	dock = d
	dock_id = d.id
	berth_index = i
	mooring = null
	var p: BoatPhysics = boat.physics
	var b: Transform3D = d.berths[i]
	_berth_pos = Vector2(b.origin.x, b.origin.z)
	_berth_psi = DockPath.berth_heading(b)
	p.sleeping = true
	p.pos = _berth_pos
	p.heading = _berth_psi
	boat.autopilot.paused_by_sequence = true
	boat.controls.input_enabled = false
	boat.motor.input_enabled = false
	boat.snap_visual()
	_show_props()
	_set_state(State.DOCKED)
	Events.docked.emit(dock_id)


func _restore_moored(id: StringName) -> void:
	if pickup == null:
		return
	for m: MarkData in pickup.balls:
		if m.id != id:
			continue
		mooring = m
		dock = null
		dock_id = id
		berth_index = -1
		_ball = m.position
		_mooring_fn = _pendant_force
		if not boat.physics.external_forces.has(_mooring_fn):
			boat.physics.external_forces.append(_mooring_fn)
		boat.props.show_pendant(Vector3(_ball.x, 0.0, _ball.y))
		boat.nav_lights.moored = true
		_set_state(State.MOORED)
		return


func is_busy() -> bool:
	return state in [State.APPROACHING, State.CASTING_OFF, State.MOORING]


func is_docked() -> bool:
	return state == State.DOCKED or state == State.MOORED


func dock_by_id(id: StringName) -> DockData:
	for d: DockData in docks:
		if d.id == id:
			return d
	return null


## Berths nobody else lies at (the player's own berth counts as free).
func free_berths(d: DockData) -> Array[int]:
	var out: Array[int] = []
	var taken: Array = occupied.get(d.id, [])
	for i: int in d.berths.size():
		if not taken.has(i):
			out.append(i)
	return out


## Issue #8: berth i of dock d takes the player's boat (its type's length, beam and draft).
func fits(d: DockData, i: int) -> bool:
	var t: BoatType = BoatTypes.of_physics(boat.physics) if boat != null else null
	if t == null:
		return true
	return d.berth_fits(i, t.berth_length_m(), t.berth_beam_m(), t.berth_draft_m())


## The free berths of d that the player's boat fits; berths too small for it are not offered.
func fitting_berths(d: DockData) -> Array[int]:
	var out: Array[int] = []
	for i: int in free_berths(d):
		if fits(d, i):
			out.append(i)
	return out


## Issue #8: where to put the boat near `from` (a new game, a relocated save): `prefer` when it
## has a free berth that fits, else the nearest dock that has one, else `prefer` (nothing fits).
func dock_with_room(prefer: DockData, from: Vector2) -> DockData:
	if prefer != null and not fitting_berths(prefer).is_empty():
		return prefer
	var best: DockData = prefer
	var best_d: float = INF
	for d: DockData in docks:
		if fitting_berths(d).is_empty():
			continue
		var dist: float = d.position.distance_to(from)
		if dist < best_d:
			best_d = dist
			best = d
	return best


## The free berth of d to use: one that fits, else the first free one (-1 with none free).
func room_berth(d: DockData) -> int:
	var fit: Array[int] = fitting_berths(d)
	if not fit.is_empty():
		return fit[0]
	var free: Array[int] = free_berths(d)
	return free[0] if not free.is_empty() else -1


## Issue #66: an AI boat takes a berth; refused when the harbour would keep fewer than 2 free.
func reserve_berth(d: DockData, i: int) -> bool:
	var free: Array[int] = free_berths(d)
	if not free.has(i) or _harbour_free(d.island_id) - 1 < MIN_FREE:
		return false
	if not occupied.has(d.id):
		occupied[d.id] = []
	(occupied[d.id] as Array).append(i)
	return true


func release_berth(d: DockData, i: int) -> void:
	if occupied.has(d.id):
		(occupied[d.id] as Array).erase(i)


## The free berth with the shortest clear approach from where the boat is (−1 with none).
func best_berth(d: DockData) -> int:
	var best: int = -1
	var best_cost: float = INF
	var p: BoatPhysics = boat.physics
	for i: int in fitting_berths(d):
		var c: Curve2D = DockPath.approach(p.pos, p.heading, d, d.berths[i])
		var pts: PackedVector2Array = DockPath.sample(c)
		var cost: float = c.get_baked_length()
		if DockPath.clearance(pts) < cfg.clearance_m:
			cost += 1000.0
		if cost < best_cost:
			best_cost = cost
			best = i
	return best


## Starts automatic docking at a dock (its best free berth). False when it cannot.
func dock_at_best(d: DockData) -> bool:
	if d == null or is_busy() or is_docked():
		return false
	var i: int = best_berth(d)
	if i < 0:
		var too_small: bool = not free_berths(d).is_empty()  # #8: free, but none fits this boat
		Events.message.emit(tr("MSG_DOCK_TOO_SMALL" if too_small else "MSG_DOCK_FULL"), &"warning")
		return false
	start_docking(d, i)
	return true


# --- the public sequence API ---


func start_docking(d: DockData, i: int) -> void:
	if d == null or i < 0 or i >= d.berths.size() or is_busy() or is_docked() or not fits(d, i):
		return
	_withdraw_all_prompts()
	dock = d
	dock_id = d.id
	berth_index = i
	mooring = null
	_take_boat()
	var p: BoatPhysics = boat.physics
	var mps: float = (
		cfg.marina_glide_kn * KN if DockPath.marina_of(d) != null else cfg.glide_kn * KN
	)
	_segments.clear()
	_queue(DockPath.approach(p.pos, p.heading, d, d.berths[i]), false, mps, 0.0)
	_begin_segment(true)
	_set_state(State.APPROACHING)


## B during APPROACHING, CASTING_OFF or MOORING: the glide eases to a stop over cancel_blend_s,
## then the player has the boat (stopped or nearly), the engine running in neutral.
func cancel() -> void:
	if not is_busy() or _cancel_t >= 0.0:
		return
	if state == State.CASTING_OFF and _astern_t > 0.0:
		_astern_t = 0.0  # mooring cast off: just stop backing
		_finish_mooring_cast_off()
		return
	_cancel_t = 0.0
	_cancel_v0 = _v


## From DOCKED (hold A, trade screen B) or MOORED (hold A or B).
func cast_off() -> void:
	if state == State.MOORED:
		_cast_off_mooring()
		return
	if state != State.DOCKED or dock == null:
		return
	if trade_screen != null and trade_screen.is_open():
		trade_screen.close()
	boat.props.hide_props()
	_take_boat()
	var b: Transform3D = dock.berths[berth_index]
	_segments.clear()
	var astern: Curve2D = DockPath.exit_astern(dock, b)
	if astern.point_count >= 2:
		_queue(astern, true, cfg.astern_kn * KN, cfg.astern_kn * KN * 0.5)
	var mps: float = (
		cfg.marina_glide_kn * KN if DockPath.marina_of(dock) != null else cfg.glide_kn * KN
	)
	_queue(DockPath.exit(dock, b), false, mps, cfg.slow_kn * KN)
	_v = 0.0
	_begin_segment(false)
	_set_state(State.CASTING_OFF)


## The boat's bow, metres ahead of the CoG (#110: its boat type's bow_x).
func _bow_x() -> float:
	return BoatTypes.of_physics(boat.physics if boat != null else null).bow_x


## Mooring pickup (Cruise): glide to the bow mooring_bow_off_m downwind of the ball, into the wind.
func start_mooring(ball: MarkData) -> void:
	if ball == null or is_busy() or is_docked():
		return
	_withdraw_all_prompts()
	mooring = ball
	dock = null
	dock_id = ball.id
	berth_index = -1
	_ball = ball.position
	_take_boat()
	var p: BoatPhysics = boat.physics
	var into: float = _wind_from()
	var end: Vector2 = _ball - DockPath.heading_vec(into) * (cfg.mooring_bow_off_m + _bow_x())
	_segments.clear()
	_queue(DockPath.to_pose(p.pos, p.heading, end, into), false, cfg.mooring_glide_kn * KN, 0.0)
	_begin_segment(true)
	_set_state(State.MOORING)


## Issue #81: a tow placed the boat at a dock: it lies docked there (same as arriving). Ticket
## #76's new game starts docked without the trade screen (open_trade false).
func dock_now(d: DockData, i: int, open_trade: bool = true) -> void:
	if d == null or i < 0 or i >= d.berths.size():
		return
	_gliding = false
	_segments.clear()
	_cancel_t = -1.0
	dock = d
	dock_id = d.id
	berth_index = i
	mooring = null
	_take_boat()
	_arrive(open_trade)


## Marinas: D-pad left / right while docking re-routes to the newly picked dock's best berth.
func reroute(d: DockData) -> void:
	if state != State.APPROACHING or d == null or _cancel_t >= 0.0:
		return
	var i: int = best_berth(d)
	if i < 0:
		return
	dock = d
	dock_id = d.id
	berth_index = i
	var p: BoatPhysics = boat.physics
	var keep_v: float = _v
	_segments.clear()
	_queue(DockPath.approach(p.pos, p.heading, d, d.berths[i]), false, _glide_mps, 0.0)
	_begin_segment(false)
	_v = keep_v
	_t = cfg.ease_s


# --- prompts (zones and the mooring pickup) ---


## A zone asks to show its prompt; true when it is the one showing.
func offer_prompt(owner: Node, kind: StringName) -> bool:
	if prompt_owner != null and prompt_owner != owner and is_instance_valid(prompt_owner):
		return false
	prompt_owner = owner
	prompt_kind = kind
	return true


func withdraw_prompt(owner: Node) -> void:
	if prompt_owner == owner:
		prompt_owner = null
		prompt_kind = &""


func _withdraw_all_prompts() -> void:
	prompt_owner = null
	prompt_kind = &""


## What the HUD banner shows now: &"" (nothing), &"prompt_dock", &"prompt_mooring", &"docking",
## &"casting_off", &"mooring", &"docked", &"moored", &"picker".
func banner_kind() -> StringName:
	var trading: bool = trade_screen != null and trade_screen.is_open()
	var by_state: Dictionary = {
		State.APPROACHING: &"docking",
		State.CASTING_OFF: &"casting_off",
		State.MOORING: &"mooring",
		State.DOCKED: &"" if trading else &"docked",
		State.MOORED: &"moored",
	}
	if by_state.has(state):
		return by_state[state]
	if prompt_owner != null and is_instance_valid(prompt_owner):
		return &"prompt_mooring" if prompt_kind == &"mooring" else &"prompt_dock"
	return &"picker" if picker_gate != null else &""


## The marina picker shows while docking at a marina too (D-pad changes the berth).
func picker() -> MarinaGate:
	if picker_gate != null:
		return picker_gate
	if state == State.APPROACHING and dock != null:
		for z: Node in zones:
			var g := z as MarinaGate
			if g != null and g.marina_docks.has(dock):
				return g
	return null


# --- per tick ---


## World.sim_step, after the boat step: zones, prompts, contexts, the engine, the basin rules.
func tick(dt: float) -> void:
	if boat == null:
		return
	picker_gate = null
	for z: Node in zones:
		z.call(&"tick", dt)
	if pickup != null:
		pickup.tick(dt)
	_tick_engine()
	if state == State.CASTING_OFF and _astern_t > 0.0:
		_astern_t -= dt
		if _astern_t <= 0.0:
			_finish_mooring_cast_off()
	var prompt_on: bool = (
		(prompt_owner != null and is_instance_valid(prompt_owner))
		or state == State.MOORED
		or (state == State.DOCKED and not (trade_screen != null and trade_screen.is_open()))
	)
	_set_ctx(InputRouter.Context.DOCK_PROMPT, prompt_on)
	_set_ctx(InputRouter.Context.MARINA_APPROACH, picker_gate != null)


## PlayerBoat.sim_step, before physics.step: the glide, the docked hold.
func pre_physics(dt: float) -> void:
	var p: BoatPhysics = boat.physics
	if state == State.DOCKED:
		p.pos = _berth_pos
		p.heading = _berth_psi
		p.u = 0.0
		p.v = 0.0
		p.yaw_rate = 0.0
		p.heel = 0.0
		p.heel_rate = 0.0
		p.sog = 0.0
		p.stw = 0.0
		return
	if _gliding:
		_glide(dt)


## PlayerBoat.sim_step, after physics.step: docked, the boat bobs gently, vertical only.
func post_physics(dt: float) -> void:
	if state != State.DOCKED:
		return
	var p: BoatPhysics = boat.physics
	var k: float = exp(-dt / maxf(cfg.settle_tau_s, 1e-3))
	p.vis_height = Waves.tide_m + clampf(p.vis_height - Waves.tide_m, -cfg.bob_max_m, cfg.bob_max_m)
	p.vis_pitch *= k
	p.vis_wave_roll *= k
	p.vis_pitch_rate = 0.0
	p.vis_wave_roll_rate = 0.0


# --- the glide ---


func _queue(c: Curve2D, reverse: bool, mps: float, end_mps: float) -> void:
	_segments.append({"curve": c, "reverse": reverse, "mps": mps, "end_mps": end_mps})


## Takes the next queued curve; blend: start from the physics prediction (the boat was free).
func _begin_segment(blend: bool) -> void:
	var p: BoatPhysics = boat.physics
	if _segments.is_empty():
		_gliding = false
		return
	var seg: Dictionary = _segments.pop_front()
	path_points = DockPath.sample(seg["curve"] as Curve2D)
	_reverse = bool(seg["reverse"])
	_glide_mps = float(seg["mps"])
	_end_mps = float(seg["end_mps"])
	_build_profile()
	path_s = 0.0
	_t = 0.0
	_final = false
	_cancel_t = -1.0
	_blend = blend
	_pred_pos = p.pos
	_pred_vel = p.world_velocity()
	_pred_psi = p.heading
	if blend:
		_v = minf(p.sog, cfg.start_max_kn * KN)
	_v_start = _v
	_gliding = path_points.size() >= 2
	p.sleeping = true


## Arc lengths and the bend speed limit at every sample.
func _build_profile() -> void:
	var n: int = path_points.size()
	_cum = PackedFloat32Array()
	_cum.resize(n)
	_vmax = PackedFloat32Array()
	_vmax.resize(n)
	var acc: float = 0.0
	for i: int in n:
		if i > 0:
			acc += path_points[i].distance_to(path_points[i - 1])
		_cum[i] = acc
	var yaw_max: float = deg_to_rad(cfg.yaw_max_deg_s)
	var kap := PackedFloat32Array()
	kap.resize(n)
	for i: int in n:
		var a: int = maxi(i - 1, 0)
		var b: int = mini(i + 1, n - 1)
		if b - a < 2 or n < 3:
			continue
		var h0: float = DockPath.bearing(path_points[a], path_points[i])
		var h1: float = DockPath.bearing(path_points[i], path_points[b])
		var ds: float = maxf(_cum[b] - _cum[a], 1e-3) * 0.5
		kap[i] = absf(angle_difference(h0, h1)) / ds
	for i: int in n:  # the sharpest bend within BEND_WINDOW samples either side
		var k: float = 0.0
		for j: int in range(maxi(i - BEND_WINDOW, 0), mini(i + BEND_WINDOW + 1, n)):
			k = maxf(k, kap[j])
		_vmax[i] = yaw_max / k if k > 1e-6 else INF


func _length() -> float:
	return _cum[_cum.size() - 1] if not _cum.is_empty() else 0.0


## Point and tangent heading at arc length s.
func _at(s: float) -> Array:
	var n: int = path_points.size()
	var i: int = _cum.bsearch(s)
	i = clampi(i, 1, n - 1)
	var s0: float = _cum[i - 1]
	var s1: float = _cum[i]
	var f: float = clampf((s - s0) / maxf(s1 - s0, 1e-6), 0.0, 1.0)
	var pos: Vector2 = path_points[i - 1].lerp(path_points[i], f)
	var psi: float = DockPath.bearing(path_points[i - 1], path_points[i])
	if f < 0.5 and i >= 2:
		psi = lerp_angle(DockPath.bearing(path_points[i - 2], path_points[i - 1]), psi, f + 0.5)
	elif f >= 0.5 and i < n - 1:
		psi = lerp_angle(psi, DockPath.bearing(path_points[i], path_points[i + 1]), f - 0.5)
	return [pos, psi]


func _bend_limit(s: float) -> float:
	var lim: float = INF
	var i: int = clampi(_cum.bsearch(s), 0, _cum.size() - 1)
	while i < _cum.size() and _cum[i] <= s + LOOKAHEAD_M + _v * _v / (2.0 * ACCEL_MPS2):
		lim = minf(lim, _vmax[i])
		i += 1
	return maxf(lim, MIN_BEND_MPS)


func _target_speed() -> float:
	var length: float = _length()
	var rem: float = length - path_s
	var v_t: float = _glide_mps
	if _t < cfg.ease_s:
		v_t = lerpf(_v_start, _glide_mps, smoothstep(0.0, cfg.ease_s, _t))
	var slow: float = cfg.slow_kn * KN if _end_mps <= 0.0 else _end_mps
	if rem < cfg.slow_m and _glide_mps > slow:
		var f: float = clampf(rem / cfg.slow_m, 0.0, 1.0)
		v_t = minf(v_t, sqrt(slow * slow + (_glide_mps * _glide_mps - slow * slow) * f))
	return minf(v_t, _bend_limit(path_s))


func _glide(dt: float) -> void:
	var p: BoatPhysics = boat.physics
	var length: float = _length()
	_t += dt
	if _cancel_t >= 0.0:
		_cancel_t += dt
		var f: float = smoothstep(0.0, cfg.cancel_blend_s, _cancel_t)
		_v = _cancel_v0 * (1.0 - f)
		path_s = minf(path_s + _v * dt, length)
	elif _final:
		_final_t += dt
		var x: float = clampf(_final_t / _final_time, 0.0, 1.0)
		path_s = _final_s0 + _final_r0 * (1.0 - (1.0 - x) * (1.0 - x))
		_v = 2.0 * _final_r0 / _final_time * (1.0 - x)
	else:
		_v = move_toward(_v, _target_speed(), ACCEL_MPS2 * dt)
		var rem: float = length - path_s
		if _end_mps <= 0.0 and rem <= 0.5 * maxf(_v, 0.05) * cfg.final_s:
			_final = true
			_final_s0 = path_s
			_final_r0 = rem
			_final_time = 2.0 * rem / maxf(_v, 0.05)
			_final_t = 0.0
		path_s = minf(path_s + _v * dt, length)
	var at: Array = _at(path_s)
	var pos: Vector2 = at[0]
	var psi: float = float(at[1])
	if _reverse:
		psi = wrapf(psi + PI, 0.0, TAU)
	if _blend and _t < cfg.blend_s:
		var w: float = smoothstep(0.0, cfg.blend_s, _t)
		pos = (_pred_pos + _pred_vel * _t).lerp(pos, w)
		psi = lerp_angle(_pred_psi, psi, w)
	var lim: float = deg_to_rad(YAW_HARD_DEG_S) * dt  # never a spin, whatever the curve does
	psi = p.heading + clampf(angle_difference(p.heading, psi), -lim, lim)
	var moved: Vector2 = pos - p.pos
	p.yaw_rate = angle_difference(p.heading, psi) / dt
	p.heading = wrapf(psi, 0.0, TAU)
	p.pos = pos
	p.u = moved.dot(p.forward()) / dt
	p.v = 0.0
	p.sog = moved.length() / dt
	p.stw = p.u
	if p.sog > 1e-6:
		p.cog = wrapf(atan2(moved.x, -moved.y), 0.0, TAU)
	var k: float = exp(-dt / maxf(cfg.heel_tau_s, 1e-3))
	p.heel *= k
	p.heel_rate = 0.0
	if _cancel_t >= cfg.cancel_blend_s:
		_finish_cancel()
	elif _cancel_t < 0.0 and path_s >= length - 1e-4:
		_segment_done()


func _segment_done() -> void:
	if not _segments.is_empty():
		_begin_segment(false)
		return
	_gliding = false
	match state:
		State.APPROACHING:
			_arrive()
		State.CASTING_OFF:
			_finish_cast_off()
		State.MOORING:
			_moored()


# --- arriving, casting off, cancel ---


func _arrive(open_trade: bool = true) -> void:
	var p: BoatPhysics = boat.physics
	var b: Transform3D = dock.berths[berth_index]
	_berth_pos = Vector2(b.origin.x, b.origin.z)
	_berth_psi = DockPath.berth_heading(b)
	p.sleeping = true
	p.pos = _berth_pos
	p.heading = _berth_psi
	p.u = 0.0
	p.v = 0.0
	p.yaw_rate = 0.0
	p.heel = 0.0
	p.heel_rate = 0.0
	p.sog = 0.0
	_engine_goal = -2
	boat.snap_visual()
	_show_props()
	_set_ctx(InputRouter.Context.AUTOMATED, false)
	_set_state(State.DOCKED)
	Events.docked.emit(dock_id)
	if trade_screen != null and open_trade:
		trade_screen.open(dock)


func _finish_cast_off() -> void:
	var p: BoatPhysics = boat.physics
	var id: StringName = dock_id
	p.sleeping = false
	p.u = _v
	p.v = 0.0
	p.yaw_rate = 0.0
	_engine_goal = _neutral_step()
	var ap: Autopilot = boat.autopilot
	ap.clear_destination()
	_give_back()
	_set_state(State.NONE)
	_notify_zones(id, &"cast_off")
	dock = null
	berth_index = -1
	Events.cast_off.emit()
	if not ap.enabled:
		Events.message.emit(tr("MSG_CLEAR_OF_DOCK"), &"info")


func _finish_cancel() -> void:
	var p: BoatPhysics = boat.physics
	var id: StringName = dock_id
	var was: State = state
	_gliding = false
	_segments.clear()
	_cancel_t = -1.0
	p.sleeping = false
	p.u = _v
	p.v = 0.0
	p.yaw_rate = 0.0
	_engine_goal = _neutral_step()
	var ap: Autopilot = boat.autopilot
	if ap.destination_kind == &"dock" and ap.destination_id == id:
		ap.clear_destination()  # else auto-sail would ask to dock again at once
	_give_back()
	_set_state(State.NONE)
	_notify_zones(id, &"cancel")
	dock = null
	mooring = null
	berth_index = -1
	if was == State.CASTING_OFF:
		Events.cast_off.emit()
	Events.message.emit(tr("MSG_DOCKING_CANCELLED"), &"info")


# --- moorings ---


func _moored() -> void:
	var p: BoatPhysics = boat.physics
	p.sleeping = false
	p.u = 0.0
	p.v = 0.0
	p.yaw_rate = 0.0
	_engine_goal = -2
	_mooring_fn = _pendant_force
	if not p.external_forces.has(_mooring_fn):
		p.external_forces.append(_mooring_fn)
	boat.props.show_pendant(Vector3(_ball.x, 0.0, _ball.y))
	boat.nav_lights.moored = true
	_set_ctx(InputRouter.Context.AUTOMATED, false)
	_set_state(State.MOORED)
	Events.message.emit(tr("MSG_MOORED"), &"info")


## The pendant: a spring and damper at the bow, beyond mooring_slack_m from the ball.
func _pendant_force(bp: BoatPhysics, _water_boat: Vector2) -> Vector4:
	var f: Vector2 = bp.forward()
	var s: Vector2 = bp.starboard()
	var bow: Vector2 = bp.pos + f * _bow_x()
	var d: Vector2 = _ball - bow
	var dist: float = d.length()
	if dist <= cfg.mooring_slack_m:
		return Vector4.ZERO
	var nrm: Vector2 = d / dist
	var vel: Vector2 = bp.world_velocity() + bp.yaw_rate * _bow_x() * s
	var opening: float = -vel.dot(nrm)
	var mag: float = maxf(
		cfg.mooring_spring_n_m * (dist - cfg.mooring_slack_m) + cfg.mooring_damper_ns_m * opening,
		0.0
	)
	var fw: Vector2 = nrm * mag
	var fu: float = fw.dot(f)
	var fs: float = fw.dot(s)
	return Vector4(fu, fs, _bow_x() * fs, 0.0)


## Drop the pendant and back off on the engine for mooring_astern_s, then control returns.
func _cast_off_mooring() -> void:
	var p: BoatPhysics = boat.physics
	p.external_forces.erase(_mooring_fn)
	boat.props.hide_props()
	boat.nav_lights.moored = false
	_set_ctx(InputRouter.Context.AUTOMATED, true)
	_engine_goal = _step_for(cfg.mooring_astern_throttle)
	_astern_t = cfg.mooring_astern_s
	_set_state(State.CASTING_OFF)


func _finish_mooring_cast_off() -> void:
	var id: StringName = dock_id
	_engine_goal = _neutral_step()
	_give_back()
	_set_state(State.NONE)
	_notify_zones(id, &"cast_off")
	mooring = null
	Events.cast_off.emit()


# --- helpers ---


## The sequence takes the boat: physics asleep, auto-sail paused, the crew stows the sails and
## starts the engine at slow ahead (cosmetic: the boat follows the curve).
func _take_boat() -> void:
	var p: BoatPhysics = boat.physics
	p.sleeping = true
	boat.autopilot.paused_by_sequence = true
	boat.controls.input_enabled = false
	boat.motor.input_enabled = false
	boat.controls.cmd_furl_all()
	boat.controls.cmd_lower_main(1.0)
	_engine_goal = _step_for(0.33)
	if hull_contact != null:
		hull_contact.reset()
	_set_ctx(InputRouter.Context.AUTOMATED, true)


func _give_back() -> void:
	boat.physics.sleeping = false
	boat.autopilot.paused_by_sequence = false
	boat.controls.input_enabled = true
	boat.motor.input_enabled = true
	_set_ctx(InputRouter.Context.AUTOMATED, false)
	path_points = PackedVector2Array()


func _show_props() -> void:
	var p: BoatPhysics = boat.physics
	var s: Vector2 = p.starboard()
	var f: Vector2 = p.forward()
	var side: float = 1.0
	var best: float = INF
	var r: float = 6.0
	var shapes: Array[ContactShape] = ContactWorld.query(
		Rect2(p.pos - Vector2(r, r), Vector2(r, r) * 2.0)
	)
	for sh: ContactShape in shapes:
		var q: Vector2 = DockPath.shape_closest(sh, p.pos)
		var dd: float = q.distance_to(p.pos)
		if dd < best and absf((q - p.pos).dot(s)) > 0.5:
			best = dd
			side = signf((q - p.pos).dot(s))
	var bow_end: Vector3 = _line_end(shapes, p.pos + f * (_bow_x() + 1.5) + s * side * 2.2)
	var stern_end: Vector3 = _line_end(shapes, p.pos - f * (_bow_x() + 1.0) + s * side * 2.2)
	boat.props.show_docked(side, bow_end, stern_end)


func _line_end(shapes: Array[ContactShape], q: Vector2) -> Vector3:
	var best: float = LINE_REACH_M
	var out := Vector3.INF
	for sh: ContactShape in shapes:
		var c: Vector2 = DockPath.shape_closest(sh, q)
		var d: float = c.distance_to(q)
		if d < best:
			best = d
			var top: float = sh.top_height_m + (Waves.tide_m if sh.floats else sh.base_y)
			out = Vector3(c.x, top, c.y)
	return out


func _tick_engine() -> void:
	var m: Motor = boat.motor
	if _engine_goal == -2:
		if m.state == Motor.State.RUNNING:
			m.cmd_set_step(_neutral_step())
			m.cmd_toggle()
		if m.state != Motor.State.STARTING:
			_engine_goal = -1
		return
	if _engine_goal < 0:
		return
	match m.state:
		Motor.State.OFF:
			if m.fuel_l <= 0.0:
				_engine_goal = -1
				return
			m.cmd_set_step(_neutral_step())
			m.cmd_toggle()
		Motor.State.RUNNING:
			m.cmd_set_step(_engine_goal)
			_engine_goal = -1


func _step_for(throttle: float) -> int:
	var steps: PackedFloat32Array = boat.motor.cfg.steps
	var best: int = 0
	for i: int in steps.size():
		if absf(steps[i] - throttle) < absf(steps[best] - throttle):
			best = i
	return best


func _neutral_step() -> int:
	return _step_for(0.0)


func _wind_from() -> float:
	if Wind.main == null:
		return boat.physics.heading
	var sf: Vector2 = Wind.main.speed_from_at(boat.physics.pos)
	return sf.y


func _harbour_free(island_id: StringName) -> int:
	var n: int = 0
	for d: DockData in docks:
		if d.island_id == island_id:
			n += free_berths(d).size()
	return n


func _notify_zones(id: StringName, reason: StringName) -> void:
	for z: Node in zones:
		z.call(&"on_ended", id, reason)
	if pickup != null:
		pickup.on_ended(id, reason)


func _set_state(s: State) -> void:
	if s == state:
		return
	state = s
	state_changed.emit(s)


func _set_ctx(ctx: InputRouter.Context, on: bool) -> void:
	var cur: bool = false
	match ctx:
		InputRouter.Context.AUTOMATED:
			cur = _automated
			_automated = on
		InputRouter.Context.DOCK_PROMPT:
			cur = _prompt_ctx
			_prompt_ctx = on
		InputRouter.Context.MARINA_APPROACH:
			cur = _marina_ctx
			_marina_ctx = on
	if cur != on:
		InputRouter.request_context(ctx, on)


func _on_auto_request(id: StringName) -> void:
	if Game.mode != &"cruise" or is_busy() or is_docked():
		return
	for z: Node in zones:
		if bool(z.call(&"auto_request", id)):
			return


func _on_command(cmd: StringName) -> void:
	match cmd:
		&"dock":
			if prompt_owner != null and is_instance_valid(prompt_owner) and state == State.NONE:
				prompt_owner.call(&"accept")
			elif state == State.DOCKED and trade_screen != null and not trade_screen.is_open():
				trade_screen.open(dock)
		&"dock_hold":
			if state == State.DOCKED or state == State.MOORED:
				cast_off()
		&"cancel_sequence":
			cancel()
		&"reef_out":
			if state == State.MOORED:
				cast_off()
		&"prev_berth", &"next_berth":
			var g: MarinaGate = picker()
			if g != null:
				g.cycle(1 if cmd == &"next_berth" else -1)
