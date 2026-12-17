class_name IceField
extends Node3D
## The floating ice of a calving glacier (#18): sources, calving, drift, grounding, melt and the
## harbour pockets. Everything runs in sim seconds (the boat's), so a piece beside the boat
## drifts with the current the boat feels; the only game-time input is the tide phase, which
## arrives through Waves.current. Pieces are IcePieces: bergy bits and growlers (`pieces`, the
## contact set) and brash (`brash`, visual only).
##
## No region or island is named here: a source is any FJORD island with calving above 0 (#73).

## A calving starts. The counts are the ones DRAWN for it (bergy bits and growlers, 0 with contact
## off), not the number made: the pieces are born over the following steps, and one that finds no
## water is not made (IceBirths).
signal calved(source_id: StringName, bergy: int, growlers: int)
## A live calving (not a warm start or a time jump) within CALVING_FX_M of the player, at the face
## `at`: the audio director listens (the rumble); the splash is made here.
signal calving_seen(at: Vector2, dist_m: float)

const CONFIG_PATH: String = "res://data/ice_config.tres"
const SPAWN_WIDTH: float = 0.85  # of the inlet's width at the face
const SPAWN_TRIES: int = 12
const MELT_STEP: float = 0.002  # derived size, mass and outline are rebuilt past this change
const CALVE_LOG: int = 256
const WHEEL_SLOTS: int = 60  # schedule buckets per coarse_dt_s
const POCKET_MARGIN_M: float = 50.0  # beyond a pocket's edge the pocket rules are skipped
const CALVING_FX_M: float = 3000.0  # a live calving this near the player splashes and rumbles

## The World's own field (null when the region has no source): the forecast board and the debug
## panels read it; World sets it and it clears itself when it leaves the tree. Tests' fields
## never set it.
static var main: IceField

var config: IceConfig
## Bergy bits, growlers and the zone, stops and contact: false = brash only (spec: Two modes).
var contact_on: bool = false
var pieces: Array[IcePiece] = []  # bergy bits and growlers
var brash: Array[IcePiece] = []
## The charted zone (never null; empty with contact_on false or no contact piece). Rebuilt every
## zone_every_s of sim time in small chunks; the finished grid is swapped in at once.
var zone := IceZone.new()
var boat: BoatPhysics
var autopilot: Autopilot
## The splash of a live calving at the face (World hands over its MarineFx; null = none).
var splash_fx: MarineFx
## True while advance() runs (the warm start and time jumps), so a `calved` listener can tell
## those calvings from live ones: splash and thunder are for live ones only.
var advancing: bool = false
## Wall-clock microseconds of the last step() (the quality scenario ice_autosail averages them).
var step_usec: int = 0

var _room := IceRoom.new()  # room for a calving's pieces, made over steps
var _sources: Array[IslandData] = []
var _shapes: Array[IslandShapes.FjordShape] = []
var _axes: Array[Vector2] = []  # world unit vector from each inlet's mouth toward its head
var _docks := PackedVector2Array()
var _inv: Array[Transform3D] = []  # local-from-world of each inlet
var _has_focus: bool = false
var _focus := Vector2.ZERO  # the player's position when there is no boat (tests)
# Objects, not plain variables, so SaveGame's exact mode (SaveVars saves plain variables as
# JSON numbers, which can lose the last bit of a double) never touches them: `_st` is the state
# to_dict saves exactly, `_c` and `_hash` are caches rebuilt on load.
var _st := State.new()
var _c := Cache.new()
var _hash := IceHash.new()
var _zb := IceZoneBuilder.new()  # the zone rebuild in progress


## The state to_dict saves bit for bit.
class State:
	extends RefCounted
	var sim_s: float = 0.0  # sim seconds this field has run
	var clock_s: float = 0.0  # Clock.game_time at the last step (time-jump detection)
	var clock_known: bool = false
	var next_s := PackedFloat64Array()  # sim seconds until each source calves
	var calve_times := PackedFloat64Array()  # exact sim times of the last calvings
	var pend := PackedFloat64Array()  # births still to make per source (IceBirths)
	var rngs: Array[RandomNumberGenerator] = []
	var auto := AutoIce.new()  # auto-sail's ice warning and handover (ticked from step)


## Caches and the step schedule, rebuilt from the pieces on load.
class Cache:
	extends RefCounted
	var tide_m: float = 0.0  # Seabed.tide_m() at the last step
	var tau := PackedFloat64Array()  # drag_tau_s by kind
	var windage := PackedFloat64Array()  # by kind
	var ww: float = 1.0  # the wheel's bucket width (_wheel_w), read once per _wheel_reset
	var kk_dt: float = -1.0  # the step length the relaxation factors below are for ...
	var kk := PackedFloat64Array([0.0, 0.0, 0.0])  # ... 1 - exp(-dt / tau), by kind
	var datum: float = 0.0  # Seabed.datum_m() and whether a test overrides the depth, per step
	var depth_override: bool = false
	var wheel: Array = []  # a ring of buckets (Array[IcePiece]): far pieces by the step they are due
	var wheel_pos: int = 0  # the last bucket stepped
	var near: Array[IcePiece] = []
	var n_pieces: int = -1  # list sizes the schedule was built for; a different size = rebuild
	var n_brash: int = -1
	var advance_left: float = 0.0  # advance only: sim seconds still to run after this tick
	var brash_ticks: int = 0
	var ghost_pieces: int = 0  # advance only: newborns not kept because they melt before it ends
	var ghost_brash: int = 0
	var last_player := Vector2.ZERO  # the player's position at the last step
	var far_on: bool = false  # the wheel's step: is there a player, where, and near_m squared
	var far_at := Vector2.ZERO
	var far_r2: float = 0.0
	var steps: int = 0  # piece steps taken so far (tests and the F3 line)
	var shoves: int = 0  # AI shoves that queried the pieces (tests: none outside the zone)
	var started: bool = false  # a warm start has run or a save has been loaded
	var held: Array[IcePiece] = []  # the ice in ContactWorld.moving now, in contact order
	var cand: Array[IcePiece] = []  # scratch for the next contact set


## The FJORD islands of region r with calving above 0. A calving on any other island type is
## ignored with a warning.
static func sources(region: RegionData) -> Array[IslandData]:
	var out: Array[IslandData] = []
	if region == null:
		return out
	for d: IslandData in region.islands:
		if d.calving <= 0.0:
			continue
		if d.type != IslandData.Type.FJORD:
			push_warning("IceField: island %s has calving but is not a FJORD; ignored" % d.id)
			continue
		out.append(d)
	return out


## Takes the region's sources and docks; cfg null loads data/ice_config.tres. Each source
## draws its first calving gap from Game.rng_seed(RNG_ICE) + its index.
func setup(region: RegionData, cfg: IceConfig = null) -> void:
	config = cfg if cfg != null else (load(CONFIG_PATH) as IceConfig)
	_sources = IceField.sources(region)
	_shapes.clear()
	_axes.clear()
	_inv.clear()
	for d: IslandData in _sources:
		var shape := IslandShapes.shape(d) as IslandShapes.FjordShape
		_shapes.append(shape)
		_inv.append(shape.world.affine_inverse())
		var rot: float = deg_to_rad(d.rotation_deg)
		_axes.append(Vector2(sin(rot), -cos(rot)))
	_docks = PackedVector2Array()
	if region != null:
		for dock: DockData in region.docks:
			_docks.append(dock.position)
	IceContact.release(self)
	_c = Cache.new()
	_wheel_reset()
	_seed_sources()
	zone = IceZone.new()
	zone.grid_m = config.grid_m
	zone.along_fn = _along_nearest
	_zb.setup(config)


## Fresh generators and first calving gaps: each source uses Game.rng_seed(RNG_ICE) + its index.
func _seed_sources() -> void:
	_st.rngs.clear()
	_st.next_s.resize(_sources.size())
	IceBirths.reset(self)
	for i: int in _sources.size():
		var rng := RandomNumberGenerator.new()
		rng.seed = Game.rng_seed(Game.RNG_ICE) + i
		_st.rngs.append(rng)
		_st.next_s[i] = _draw_gap(i)


func source_count() -> int:
	return _sources.size()


## Sim seconds this field has run (step and advance).
func sim_time() -> float:
	return _st.sim_s


## Exact sim times of the last calvings (tests).
func calve_log() -> PackedFloat64Array:
	return _st.calve_times


## AI boats (IceAi): the speed cap in and just ahead of the zone, and pushing pieces aside.
func ai_cap_mps(p: Vector2, heading: float) -> float:
	return IceAi.cap_mps(self, p, heading)


func shove_aside(at: Vector2, vel: Vector2, hull_r_m: float) -> int:
	return IceAi.shove(self, at, vel, hull_r_m)


## How many AI shoves queried the pieces (tests).
func shove_queries() -> int:
	return _c.shoves


## How many piece steps the field has taken (tests: the coarse work is spread, not bunched).
func piece_steps() -> int:
	return _c.steps


## The state of source i's generator (tests).
func rng_state(i: int) -> int:
	return _st.rngs[i].state


## The player's position, for the near set when no boat is set (tests, the menu background).
func set_focus(p: Vector2) -> void:
	_has_focus = true
	_focus = p


## Once per World._inner_step, after Clock.advance(dt).
## - A piece within near_m of the player steps every inner step; its surroundings (current,
##   wind, depth, pockets, melt scale) are re-read every env_dt_s.
## - Any other piece steps when its own coarse_dt_s is up, with the phases spread over the
##   interval, so each inner step moves about 1/60 of them and none moves all at once.
## - Every piece is stepped by exactly the sim time since its own stamp, so a change of class,
##   a birth or a load never skips or doubles time.
## - It counts sim seconds summed from the inner steps' dt, never frames, warp or passage
##   factors, so any grouping of the same inner steps gives the same field.
## A game-time jump bigger than jump_min_s is advanced first.
func step(dt: float) -> void:
	var t0: int = Time.get_ticks_usec()  # timing for the quality targets only, never game logic
	_check_jump(dt)
	_read_seabed()
	_st.sim_s += dt
	if pieces.size() != _c.n_pieces or brash.size() != _c.n_brash:
		_rebuild_schedule(false, _st.sim_s - dt)
	var now: float = _st.sim_s
	_promote_after_jump()
	_step_near(now)
	_step_wheel(now)
	_calve_due(dt)
	IceBirths.step(self)
	_zone_step(dt)
	_c.n_pieces = pieces.size()
	_c.n_brash = brash.size()
	IceContact.step(self)
	if contact_on and boat != null and autopilot != null:
		_st.auto.step(dt, autopilot, boat, self)  # auto-sail's warning and handover (#18)
	step_usec = Time.get_ticks_usec() - t0


## Runs sim_seconds at config.warm_dt_s (the warm start and time jumps), every piece each
## tick. The tide phase is that of the matching earlier game time: Clock.game_time is moved
## back by what is left to run, times the day rate, for each tick, and put back after. Nothing
## here touches the boat or makes a sound; `advancing` is true throughout. At the end the
## area within contact_m of the player is cleared (_clear_boat_area).
func advance(sim_seconds: float) -> void:
	var now_game: float = Clock.game_time
	var rate: float = Clock.day_rate
	var left: float = sim_seconds
	IceBirths.flush(self)
	advancing = true
	_c.brash_ticks = 0
	_c.ghost_pieces = 0
	_c.ghost_brash = 0
	while left > 1e-9:
		var dt: float = minf(config.warm_dt_s, left)
		left -= dt
		_c.advance_left = left
		Clock.game_time = now_game - left * rate
		_tick(dt, left <= 1e-9)
	Clock.game_time = now_game
	advancing = false
	_c.advance_left = 0.0
	_rebuild_schedule(true, _st.sim_s)
	rebuild_zone()
	IceContact.release(self)  # the next step picks the set again from the new near list
	_clear_boat_area()


## A new field with no save to load runs its warm start (once; behind the loading screen). A
## field that was loaded, or has started, is left alone.
func start() -> void:
	if not _c.started:
		_warm_start()


## The F2 items (calve now, dense field, clear, tide to peak ebb); gone when the field goes.
func register_debug() -> void:
	IceDebug.register(self)


## The display name of the inlet the forecast speaks of: the first source's.
func source_name() -> String:
	return _sources[0].display_name if not _sources.is_empty() else ""


## How many pieces are in ContactWorld.moving now (the F3 line).
func contact_count() -> int:
	return _c.held.size()


## Clears the ice, then runs the warm start (a steady stream from the face to the mouth) and
## turns contact ice on in this field.
func spawn_field() -> void:
	_c.started = true
	clear()
	contact_on = true
	advance(config.warm_start_s)


func clear() -> void:
	IceBirths.cancel(self)
	IceContact.release(self)
	pieces.clear()
	brash.clear()
	_wheel_reset()
	_c.near.clear()
	_hash.clear()
	_c.n_pieces = -1
	_zb.reset()
	_zone_empty()


## The contact pieces within radius_m of c (positions now), from the 32 m hash.
func pieces_within(c: Vector2, radius_m: float) -> Array[IcePiece]:
	return _hash.within(c, radius_m)


## Where p is now (its position carried on from its stamp by its velocity), for drawing.
func piece_pos(p: IcePiece) -> Vector2:
	return p.pos_at(_st.sim_s)


## One calving at source index `source`, now (debug and tests). The timer is not touched.
func calve_now(source: int = 0) -> void:
	if source >= 0 and source < _sources.size():
		IceBirths.flush(self)
		IceBirths.begin(self, source, _st.sim_s, false)
		IceBirths.flush(self)


## Makes source `source` calve in the next step, by its own timer (its pieces born over the steps
## after, as in play). For the perf test.
func calve_next_step(source: int = 0) -> void:
	if source >= 0 and source < _sources.size():
		_st.next_s[source] = minf(_st.next_s[source], 0.0)


## Sim seconds until the next calving of any source (INF with no source).
func next_calving_s() -> float:
	var best: float = INF
	for t: float in _st.next_s:
		best = minf(best, t)
	return best


func count(kind: IcePiece.Kind) -> int:
	if kind == IcePiece.Kind.BRASH:
		return brash.size()
	var n: int = 0
	for p: IcePiece in pieces:
		if p.kind == kind:
			n += 1
	return n


## The seaward direction and size of the drift the piece at p feels: current + outflow + windage
## (the piece's kind), m/s.
func drift_at(p: Vector2, ice_kind: StringName) -> Vector2:
	return _drift(p, float(config.windage.get(ice_kind, 0.0)))


func _drift(p: Vector2, windage: float) -> Vector2:
	var v: Vector2 = Waves.current(p) + _outflow_at(p)
	if Wind.main != null:
		# The 10 m wind at p, the direction the air goes (speed_from_at turned back into a vector).
		v += windage * Wind.main.velocity_at(p)
	return v


## True when p lies seaward of the mouth of the source nearest to it.
func outside_inlet(p: Vector2) -> bool:
	var i: int = _nearest_source(p)
	return i >= 0 and _along(i, p) < 0.0


## Metres up the inlet of source i from its mouth, at world p.
func _along(i: int, p: Vector2) -> float:
	var l: Vector3 = _inv[i] * Vector3(p.x, 0.0, p.y)
	return _shapes[i].along(Vector2(l.x, l.z))


func _nearest_source(p: Vector2) -> int:
	if _sources.size() < 2:
		return _sources.size() - 1
	var best: int = -1
	var best_d: float = INF
	for i: int in _sources.size():
		var d: float = p.distance_squared_to(_sources[i].position)
		if d < best_d:
			best_d = d
			best = i
	return best


## Meltwater outflow: outflow_mps seaward along the inlet axis from the face to the mouth,
## fading to 0 over outflow_fade_m past the mouth.
func _outflow_at(p: Vector2) -> Vector2:
	var i: int = _nearest_source(p)
	if i < 0:
		return Vector2.ZERO
	var t: float = _along(i, p)
	var fade: float = 1.0
	if t < 0.0:
		fade = clampf(1.0 + t / maxf(config.outflow_fade_m, 1e-6), 0.0, 1.0)
	return -_axes[i] * config.outflow_mps * fade


func _draw_gap(i: int) -> float:
	var g: Vector2 = config.calving_gap_s
	return _st.rngs[i].randf_range(g.x, g.y) / maxf(_sources[i].calving, 1e-6)


# --- the zone ---


## Rebuilds the zone now, in one go, from the pieces as they are (debug and tests; also after a
## warm start, a time jump, a load without a zone). The next timed rebuild is zone_every_s on.
func rebuild_zone() -> void:
	_zb.reset()
	_zb.next_s = _st.sim_s + config.zone_every_s
	if not contact_on or pieces.is_empty():
		_zone_empty()
		return
	_zb.build_now(pieces, _st.sim_s, zone)


## Chunks of zone work run so far (tests: the rebuild is spread, not bunched).
func zone_chunks() -> int:
	return _zb.chunks_run


## True while a timed rebuild of the zone is under way.
func zone_building() -> bool:
	return _zb.active


func _zone_empty() -> void:
	zone.set_grid(0, 0, 0, 0, PackedInt64Array(), PackedInt64Array())


## Every zone_every_s of sim time a rebuild starts and runs CHUNKS_PER_S chunks a second (the
## step budget); the time is the summed dt, so any grouping of the same inner steps gives the
## same zone. With contact off, or no contact piece, the zone is empty.
func _zone_step(dt: float) -> void:
	if not contact_on or pieces.is_empty():
		if _zb.active:
			_zb.reset()
		if not zone.is_empty():
			_zone_empty()
		return
	if not _zb.active:
		if _st.sim_s < _zb.next_s:
			return
		_zb.begin(pieces)
		_zb.next_s = _st.sim_s + config.zone_every_s
	_zb.credit += dt * IceZoneBuilder.CHUNKS_PER_S
	while _zb.active and _zb.credit >= 1.0:
		_zb.credit -= 1.0
		_zb.chunk(_st.sim_s, zone)


func _along_nearest(p: Vector2) -> float:
	var i: int = _nearest_source(p)
	return _along(i, p) if i >= 0 else INF


# --- contact ---


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE or what == NOTIFICATION_EXIT_TREE:
		IceContact.release(self)
		if main == self:
			main = null
		IceDebug.unregister(self)


## Where source i's glacier face is, in world x, z (its middle).
func face_point(i: int) -> Vector2:
	var shape: IslandShapes.FjordShape = _shapes[i]
	var t: float = shape.face_t()
	var w: Vector3 = shape.world * Vector3(shape.centre_x(t), 0.0, shape.half_len - t)
	return Vector2(w.x, w.z)


## The splash and the rumble of a live calving within CALVING_FX_M of the player. Nothing during
## advance (the warm start and time jumps), and nothing without a player.
func _calving_fx(i: int) -> void:
	if advancing or not _has_player():
		return
	var at: Vector2 = face_point(i)
	var dist: float = at.distance_to(_player_pos())
	if dist > CALVING_FX_M:
		return
	if splash_fx != null:
		splash_fx.splash(Vector3(at.x, Waves.height(at), at.y), MarineFx.SPLASH_MAX)
	calving_seen.emit(at, dist)


# --- advance ---


## One tick of advance: every contact piece to now, then the calvings. The brash (visual only,
## and half the pieces) steps every warm_brash_stride ticks and on the last tick, which keeps
## the warm start fast.
func _tick(dt: float, last: bool) -> void:
	_read_seabed()
	_st.sim_s += dt
	var now: float = _st.sim_s
	_step_list(pieces, now, dt)
	_c.brash_ticks += 1
	if last or _c.brash_ticks >= config.warm_brash_stride:
		_step_list(brash, now, dt)
		_c.brash_ticks = 0
	_calve_due(dt)


func _step_list(list: Array[IcePiece], now: float, dt: float) -> void:
	var kept: int = 0
	for k: int in list.size():
		var p: IcePiece = list[k]
		if p.stamp < 0.0:
			p.stamp = now - dt
		if _advance_piece(p, now, true):
			list[kept] = p
			kept += 1
	list.resize(kept)


## Compares the clock with what the last step left: a bigger game-time jump than jump_min_s
## (skip time, a tow, a script setting game_time_h) is advanced by jump / day_rate sim
## seconds, at most warm_start_s.
func _check_jump(dt: float) -> void:
	var rate: float = Clock.day_rate
	if _st.clock_known and rate > 0.0:
		var gap: float = Clock.game_time - _st.clock_s - dt * rate
		if gap > config.jump_min_s:
			advance(minf(gap / rate, config.warm_start_s))
	_st.clock_known = true
	_st.clock_s = Clock.game_time


# --- the step schedule ---


func _has_player() -> bool:
	return boat != null or _has_focus


func _player_pos() -> Vector2:
	return boat.pos if boat != null else _focus


func _interval(is_brash: bool) -> float:
	return config.brash_dt_s if is_brash else config.coarse_dt_s


func _wheel_w() -> float:
	return maxf(config.coarse_dt_s, 1e-6) / float(WHEEL_SLOTS)


func _wheel_add(p: IcePiece) -> void:
	var ring: Array = _c.wheel
	var id: int = maxi(floori(p.due / _c.ww), _c.wheel_pos + 1)
	(ring[id % ring.size()] as Array[IcePiece]).append(p)


## The ring is as long as the longest interval in buckets, plus a margin.
func _wheel_reset() -> void:
	var longest: float = maxf(config.coarse_dt_s, config.brash_dt_s)
	_c.ww = _wheel_w()
	var n: int = ceili(longest / _c.ww) + 4
	_c.wheel = []
	for i: int in n:
		var bucket: Array[IcePiece] = []
		_c.wheel.append(bucket)


## Builds the near list, the wheel and the hash from the pieces. respread: after advance, every
## piece has just been stepped, so near is decided anew and the far pieces' due times are spread
## evenly over their interval. Otherwise (a load, or a list edited from outside) the saved
## near flags and due times stand, and only untracked pieces get new ones.
func _rebuild_schedule(respread: bool, fresh_stamp: float) -> void:
	_wheel_reset()
	_c.near.clear()
	_hash.rebuild(pieces)
	_c.wheel_pos = floori(fresh_stamp / _wheel_w())
	_schedule_list(pieces, respread, false, fresh_stamp)
	_schedule_list(brash, respread, true, fresh_stamp)
	_c.n_pieces = pieces.size()
	_c.n_brash = brash.size()


func _schedule_list(
	list: Array[IcePiece], respread: bool, is_brash: bool, fresh_stamp: float
) -> void:
	var now: float = _st.sim_s
	var has_player: bool = _has_player()
	var at: Vector2 = _player_pos()
	var r2: float = config.near_m * config.near_m
	var n: int = list.size()
	for k: int in n:
		var p: IcePiece = list[k]
		p.dead = false
		var fresh: bool = p.stamp < 0.0
		if fresh:
			p.stamp = fresh_stamp
		if respread or fresh:
			p.near = not is_brash and has_player and p.pos.distance_squared_to(at) <= r2
			# Half of the pieces start half an env period in, so the dearer full steps are spread over
			# the time instead of all coming in the same half of every period.
			var late: bool = respread and not fresh and k % 2 == 1  # (its readings are fresh)
			p.env_last = now - config.env_dt_s + (config.env_dt_s * 0.5 if late else 0.0)
			p.due = fresh_stamp + _interval(is_brash) * float(k + 1) / float(n)
		if p.near:
			_c.near.append(p)
		else:
			_wheel_add(p)


## A piece born at sim time t (a live calving): stamped with its birth, near or on the wheel.
func _schedule_new(p: IcePiece, t: float, is_brash: bool) -> void:
	p.stamp = t
	p.dead = false
	p.near = (
		not is_brash
		and _has_player()
		and p.pos.distance_squared_to(_player_pos()) <= config.near_m * config.near_m
	)
	# The phase comes from the piece's own drawn life, so a calving's pieces do not all fall due
	# together and a loaded field derives nothing new.
	var phase: float = maxf(fposmod(p.life_s * 7.13, 1.0), 1.0 / float(WHEEL_SLOTS))
	p.due = t + _interval(is_brash) * phase
	p.env_last = t - config.env_dt_s + (config.env_dt_s * 0.5 if phase >= 0.5 else 0.0)
	if p.near:
		_c.near.append(p)
	else:
		_wheel_add(p)
	if not is_brash:
		_hash.insert(p)


## The player is where it was last step, plus at most what a boat can sail in a step. If it
## moved more than that (a teleport, a load), far pieces now within near_m are made near at once
## instead of when they next step.
func _promote_after_jump() -> void:
	if not _has_player():
		return
	var at: Vector2 = _player_pos()
	var moved: float = at.distance_to(_c.last_player)
	_c.last_player = at
	if moved <= config.near_m - config.contact_m:
		return
	var r2: float = config.near_m * config.near_m
	for p: IcePiece in pieces:
		if not p.near and not p.dead and p.pos.distance_squared_to(at) <= r2:
			p.near = true
			_c.near.append(p)


func _step_near(now: float) -> void:
	var near: Array[IcePiece] = _c.near
	var k: int = near.size() - 1
	var env_dt: float = config.env_dt_s
	var docks: PackedVector2Array = _docks
	var pocket_r: float = config.harbour_clear_m + POCKET_MARGIN_M
	var pocket_r2: float = pocket_r * pocket_r
	while k >= 0:
		var p: IcePiece = near[k]
		if p.dead:
			near.remove_at(k)
		elif now >= p.env_last + env_dt - 1e-9:
			_step_near_full(p, now, k)
		else:
			# The light step (no new reading of the surroundings), inlined: this runs for every
			# near piece in every inner step.
			var dt: float = now - p.stamp
			if dt > 1e-12:
				p.stamp = now
				_c.steps += 1
				if dt != _c.kk_dt:  # the near pieces all step the same dt: worked out once
					_c.kk_dt = dt
					for kind: int in 3:
						_c.kk[kind] = 1.0 - exp(-dt / _c.tau[kind])
				var kk: float = _c.kk[p.kind]
				# Asked once (a step moves far less than the margin); _near_a_pocket written out.
				var pocket: bool = false
				for dock: Vector2 in docks:
					if p.pos.distance_squared_to(dock) < pocket_r2:
						pocket = true
						break
				if p.grounded:
					# Lifts off when the water allows (only grounded pieces pay for the depth).
					if _water_ok(p, p.pos):
						p.grounded = false
					else:
						p.vel = Vector2.ZERO
				if not p.grounded:
					var v0: Vector2 = p.vel
					p.vel += (p.tgt - p.vel) * kk
					var np: Vector2 = p.pos + (v0 + p.vel) * 0.5 * dt
					if pocket:
						np = _hold_out_of_pockets(p.pos, np)
					# Never onto land; the draft is checked on the full step.
					if Seabed.is_land(np):
						p.vel = Vector2.ZERO
					else:
						p.pos = np
				if pocket:
					_push_out_of_pockets(p, dt)
				p.yaw_rate += (p.yaw_own - p.yaw_rate) * kk
				p.heading = fposmod(p.heading + p.yaw_rate * dt, TAU)
				p.age_s += dt * p.melt_rate
				if p.age_s >= p.life_s:
					near.remove_at(k)
					_remove(p)
		k -= 1


## A near piece whose surroundings are due: the full step, then the ring and the hash.
func _step_near_full(p: IcePiece, now: float, k: int) -> void:
	var near: Array[IcePiece] = _c.near
	if not _advance_piece(p, now, true):
		near.remove_at(k)
		_remove(p)
		return
	_hash.moved(p)
	if _has_player() and p.pos.distance_squared_to(_player_pos()) > (config.near_m * config.near_m):
		p.near = false
		p.due = now + config.coarse_dt_s
		near.remove_at(k)
		_wheel_add(p)


## Steps the far pieces whose buckets have come due.
func _step_wheel(now: float) -> void:
	var ww: float = _c.ww
	var target: int = floori(now / ww)
	var ring: Array = _c.wheel
	if target <= _c.wheel_pos or ring.is_empty():
		return
	# More buckets than the ring holds: all of them have come due once.
	var first: int = maxi(_c.wheel_pos + 1, target - ring.size() + 1)
	_c.wheel_pos = target
	_c.far_on = _has_player()
	_c.far_at = _player_pos()
	_c.far_r2 = config.near_m * config.near_m
	for id: int in range(first, target + 1):
		var slot: int = id % ring.size()
		var bucket: Array[IcePiece] = ring[slot]
		if bucket.is_empty():
			continue
		# Swapped for a fresh one first: a piece re-added while this one is walked (a big step
		# can land its next due time in this very slot) must not be appended to it.
		var fresh: Array[IcePiece] = []
		ring[slot] = fresh
		for p: IcePiece in bucket:
			# A stale entry (the piece went near, or was stepped since) is skipped.
			if not p.dead and not p.near and floori(p.due / ww) <= id:
				_step_far(p, now)


func _step_far(p: IcePiece, now: float) -> void:
	# (_advance_piece, the player and the interval written out: this runs for every far piece)
	var dt: float = now - p.stamp
	if dt > 1e-12:
		p.stamp = now
		if not _step_piece(p, dt, now >= p.env_last + config.env_dt_s - 1e-9):
			_remove(p)
			return
	if p.kind == IcePiece.Kind.BRASH:
		p.due = now + config.brash_dt_s
	else:
		_hash.moved(p)
		if _c.far_on and p.pos.distance_squared_to(_c.far_at) <= _c.far_r2:
			p.near = true
			_c.near.append(p)
			return
		p.due = now + config.coarse_dt_s
	var ring: Array = _c.wheel  # (_wheel_add written out)
	var id: int = maxi(floori(p.due / _c.ww), _c.wheel_pos + 1)
	(ring[id % ring.size()] as Array[IcePiece]).append(p)


## A piece that melted away or was cut by a cap: out of its list and the hash, and marked so
## any schedule entry for it is skipped.
func _remove(p: IcePiece) -> void:
	p.dead = true
	if p.kind == IcePiece.Kind.BRASH:
		brash.erase(p)
	else:
		pieces.erase(p)
		_hash.remove(p)
		IceContact.drop(self, p)


# --- one piece ---


## Steps p to sim time `now`: by exactly the time since its stamp. false = it melted away.
func _advance_piece(p: IcePiece, now: float, full: bool) -> bool:
	var dt: float = now - p.stamp
	if dt <= 1e-12:
		return true
	p.stamp = now
	return _step_piece(p, dt, full)


## One piece, dt seconds: relax toward the drift, move, ground, keep out of the pockets, turn,
## melt. `full` re-reads the surroundings (the drift target, depth, pockets, the melt scale);
## otherwise the last reading stands. false = it melted away.
func _step_piece(p: IcePiece, dt: float, full: bool = true) -> bool:
	_c.steps += 1
	var k: float = 1.0 - exp(-dt / _c.tau[p.kind])
	if p.grounded and _water_ok(p, p.pos):
		p.grounded = false
	if full:
		p.tgt = _drift(p.pos, _c.windage[p.kind])
	var pocket: bool = false  # asked once (a step moves far less than the margin): _near_a_pocket
	var pr: float = config.harbour_clear_m + POCKET_MARGIN_M
	for dock: Vector2 in _docks:
		if p.pos.distance_squared_to(dock) < pr * pr:
			pocket = true
			break
	if p.grounded:
		p.vel = Vector2.ZERO
	else:
		var v0: Vector2 = p.vel
		p.vel += (p.tgt - p.vel) * k
		# The exact distance of the relaxation (the drawn line, IceVisuals, follows the same curve):
		# the trapezoid of the two velocities is off by (tgt - v0) x dt / 4 at a long step.
		var tau: float = _c.tau[p.kind]
		var np: Vector2 = p.pos + p.tgt * dt + (v0 - p.tgt) * (tau * k)
		if pocket:
			np = _hold_out_of_pockets(p.pos, np)
		# (_water_ok written out)
		var deep: float = (
			Seabed.depth(np)
			if _c.depth_override
			else Seabed.depth_below_lat(np) + _c.datum + _c.tide_m
		)
		if not Seabed.is_land(np) and deep >= p.draft_m:
			p.pos = np
		else:
			p.grounded = true
			p.vel = Vector2.ZERO
	if pocket:
		_push_out_of_pockets(p, dt)
	if full:
		p.env_last = p.stamp
	p.yaw_rate += (p.yaw_own - p.yaw_rate) * k
	p.heading = fposmod(p.heading + p.yaw_rate * dt, TAU)
	if full:
		return _melt(p, dt, full)
	p.age_s += dt * p.melt_rate  # (the light half of _melt)
	return p.age_s < p.life_s


## Enough water under the piece and not land at q.
func _water_ok(p: IcePiece, q: Vector2) -> bool:
	return not Seabed.is_land(q) and _depth(q) >= p.draft_m


## The tide, the datum and whether a test overrides the depth: read once per step.
func _read_seabed() -> void:
	if _c.tau.is_empty():
		for kn: StringName in IcePiece.ICE_KINDS:
			_c.tau.append(maxf(float(config.drag_tau_s[kn]), 1e-6))
			_c.windage.append(float(config.windage.get(kn, 0.0)))
	_c.tide_m = Seabed.tide_m()
	_c.datum = Seabed.datum_m()
	_c.depth_override = Seabed.depth_override.is_valid()


## Seabed.depth(q) with the tide read once per step instead of once per call (the same number:
## chart depth + datum + the tide now).
func _depth(q: Vector2) -> float:
	if _c.depth_override:
		return Seabed.depth(q)
	return Seabed.depth_below_lat(q) + _c.datum + _c.tide_m


## Within a pocket's radius plus a margin (a step moves much less): the only place the pocket
## rules need a closer look.
func _near_a_pocket(p: Vector2) -> bool:
	var r: float = config.harbour_clear_m + POCKET_MARGIN_M
	var r2: float = r * r
	for dock: Vector2 in _docks:
		if p.distance_squared_to(dock) < r2:
			return true
	return false


## A move that would enter a harbour pocket stops at its edge.
func _hold_out_of_pockets(from: Vector2, to: Vector2) -> Vector2:
	var clear: float = config.harbour_clear_m
	var c2: float = clear * clear
	if not _near_a_pocket(from):
		return to
	for dock: Vector2 in _docks:
		if to.distance_squared_to(dock) < c2 and from.distance_squared_to(dock) >= c2:
			to = dock + (to - dock).normalized() * clear
	return to


## A piece inside a pocket is pushed radially outward at clear_push_mps (never onto land).
func _push_out_of_pockets(p: IcePiece, dt: float) -> void:
	var clear: float = config.harbour_clear_m
	var c2: float = clear * clear
	if not _near_a_pocket(p.pos):
		return
	for dock: Vector2 in _docks:
		var d: Vector2 = p.pos - dock
		if d.length_squared() >= c2:
			continue
		var l: float = d.length()
		var dir: Vector2 = d / l if l > 1e-3 else Vector2.RIGHT
		var q: Vector2 = dock + dir * minf(l + config.clear_push_mps * dt, clear)
		if not Seabed.is_land(q):
			p.pos = q


## Ages the piece (faster outside the inlet), shrinks it, turns a small bergy bit into a growler.
## The outside test and the size are re-read on a full step. false = the end of its life.
func _melt(p: IcePiece, dt: float, full: bool) -> bool:
	if full:
		p.melt_rate = config.melt_outside_factor if outside_inlet(p.pos) else 1.0
	p.age_s += dt * p.melt_rate
	if p.age_s >= p.life_s:
		return false
	if not full:
		return true
	var s: float = pow(1.0 - p.age_s / p.life_s, 1.0 / 3.0)
	if absf(s - p.scale_now()) > MELT_STEP:
		p.set_scale(s)
	if (
		p.kind == IcePiece.Kind.BERGY
		and p.diam_m < config.growler_diam_m.y
		and p.freeboard_m < config.growler_freeboard_m.y
	):
		p.kind = IcePiece.Kind.GROWLER
		p.ice_kind = &"growler"
		p.set_kind_numbers(config)
	return true


# --- calving ---


## Counts each source's timer down by dt and calves what falls due, at its exact time.
func _calve_due(dt: float) -> void:
	for i: int in _sources.size():
		_st.next_s[i] -= dt
		if IceBirths.active(self, i):
			continue  # the births of the last calving first; its gap is drawn when they end
		while _st.next_s[i] <= 0.0:
			var t: float = _st.sim_s + _st.next_s[i]
			_log_calving(t)
			IceBirths.begin(self, i, t, true)
			if IceBirths.active(self, i):
				break


func _log_calving(t: float) -> void:
	_st.calve_times.append(t)
	if _st.calve_times.size() > CALVE_LOG:
		_st.calve_times = _st.calve_times.slice(_st.calve_times.size() - CALVE_LOG)


## Adds a newborn to its list and, in live stepping, to the schedule. While advance runs, a
## piece that would be gone before it ends is not worth stepping: its age grows at least by
## what is left (melt_outside_factor is at least 1), and it is removed at life_s. The draws
## that made it have been taken, so the generator state is the same. It is only skipped while
## the caps cannot yet bind (what is kept plus what was skipped is under the cap), so the caps
## cut the same pieces as in a run that stepped everything.
func _keep(p: IcePiece, t: float) -> void:
	var is_brash: bool = p.kind == IcePiece.Kind.BRASH
	if advancing and p.life_s <= _c.advance_left * minf(1.0, config.melt_outside_factor):
		if is_brash:
			if brash.size() + _c.ghost_brash < config.max_brash:
				_c.ghost_brash += 1
				return
		elif pieces.size() + _c.ghost_pieces < config.max_pieces:
			_c.ghost_pieces += 1
			return
	p.stamp = t
	p.tgt = drift_at(p.pos, p.ice_kind)  # born moving with the water, not standing still
	p.vel = p.tgt
	if is_brash:
		brash.append(p)
	else:
		pieces.append(p)
	if not advancing:
		_schedule_new(p, t, is_brash)


## A piece of kind k at a random point off the face, in water deeper than its draft; null when
## none is found.
func _new_piece(
	k: IcePiece.Kind, shape: IslandShapes.FjordShape, rng: RandomNumberGenerator
) -> IcePiece:
	var p: IcePiece = IcePiece.make(k, config, rng, Vector2.ZERO, rng.randf_range(0.0, TAU))
	for n: int in SPAWN_TRIES:
		var t: float = (
			shape.face_t() - rng.randf_range(config.face_spawn_m.x, config.face_spawn_m.y)
		)
		var x: float = (
			shape.centre_x(t) + rng.randf_range(-SPAWN_WIDTH, SPAWN_WIDTH) * shape.half_width(t)
		)
		var w: Vector3 = shape.world * Vector3(x, 0.0, shape.half_len - t)
		var q := Vector2(w.x, w.z)
		if _water_ok(p, q):
			p.pos = q
			return p
	return null


## Over max_pieces the smallest growler goes first (else the smallest bergy bit); over max_brash
## the oldest brash.
func _trim() -> void:
	_trim_to(config.max_pieces, config.max_brash)


## Cuts the lists to `max_p` pieces and `max_b` brash, found in one pass in the order that picking
## the worst one at a time gives: growlers before bergy bits, the smaller first, the earlier in the
## list first among equals.
func _trim_to(max_p: int, max_b: int) -> void:
	var over: int = pieces.size() - maxi(max_p, 0)
	if over > 0:
		var worst := PackedInt32Array()  # indices into pieces, worst first
		var cut_kind: int = -1  # once `over` are found: the least bad of them, to refuse most at once
		var cut_diam: float = 0.0
		for i: int in pieces.size():
			var p: IcePiece = pieces[i]
			if p.kind < cut_kind or (p.kind == cut_kind and p.diam_m >= cut_diam):
				continue
			var at: int = worst.size()
			while at > 0:
				var w: IcePiece = pieces[worst[at - 1]]
				if p.kind > w.kind or (p.kind == w.kind and p.diam_m < w.diam_m):
					at -= 1
				else:
					break
			if at < over:
				worst.insert(at, i)
				if worst.size() > over:
					worst.resize(over)
				if worst.size() == over:
					var last: IcePiece = pieces[worst[over - 1]]
					cut_kind = last.kind
					cut_diam = last.diam_m
		for i: int in worst:
			var gone: IcePiece = pieces[i]
			gone.dead = true
			_hash.remove(gone)
			IceContact.drop(self, gone)
		worst.sort()  # now by position, to cut them out in one walk
		var kept: Array[IcePiece] = []
		var next: int = 0
		for i: int in pieces.size():
			if next < worst.size() and worst[next] == i:
				next += 1
			else:
				kept.append(pieces[i])
		pieces = kept
	if brash.size() > max_b:
		var cut: int = brash.size() - maxi(max_b, 0)
		for i: int in cut:
			brash[i].dead = true
		brash = brash.slice(cut)


# --- save ---


## The field's state for SaveGame.register(&"ice", field, true). Every number is kept bit for
## bit: the pieces and the scalars are doubles as raw bytes in base64 (JSON text can lose the
## last bit of a double), the generators are text (their state is a 64-bit integer).
func to_dict() -> Dictionary:
	var rngs: Array = []
	for r: RandomNumberGenerator in _st.rngs:
		rngs.append({"seed": str(r.seed), "state": str(r.state)})
	var t := PackedFloat64Array([_st.sim_s, _st.clock_s, 1.0 if _st.clock_known else 0.0])
	t.append(float(_st.next_s.size()))
	t.append_array(_st.next_s)
	t.append_array(_st.calve_times)
	return {
		"has_state": true,
		"contact_on": contact_on,
		"t": Marshalls.raw_to_base64(t.to_byte_array()),
		"rngs": rngs,
		"pieces": IcePiece.pack_list(pieces),
		"brash": IcePiece.pack_list(brash),
		"zone": zone.to_dict(),
		"zb": _zb.to_dict(pieces),
		"auto": Marshalls.raw_to_base64(_st.auto.to_array().to_byte_array()),
		"births": IceBirths.to_text(self),
		"room": _room.to_text(pieces),
	}


## Restores a to_dict(). A dict with no state (a save from before ice existed, or from another
## region's sources) warm-starts a new field instead.
func from_dict(d: Dictionary) -> void:
	if not _state_fits(d):
		_warm_start()
		return
	_c.started = true
	clear()
	contact_on = bool(d.get("contact_on", contact_on))
	var t: PackedFloat64Array = Marshalls.base64_to_raw(str(d["t"])).to_float64_array()
	_st.sim_s = t[0]
	_st.clock_s = t[1]
	_st.clock_known = t[2] > 0.5
	var n: int = int(t[3])
	_st.next_s = t.slice(4, 4 + n)
	_st.calve_times = t.slice(4 + n)
	var rs: Array = d["rngs"]
	for i: int in _sources.size():
		var e: Dictionary = rs[i]
		_st.rngs[i].seed = str(e["seed"]).to_int()
		_st.rngs[i].state = str(e["state"]).to_int()
	IcePiece.unpack_list(d["pieces"], pieces)
	IcePiece.unpack_list(d["brash"], brash)
	if d.get("auto") is String:  # a save from before auto-sail knew about ice has none
		_st.auto.from_array(Marshalls.base64_to_raw(str(d["auto"])).to_float64_array())
	else:
		_st.auto.from_array(PackedFloat64Array())
	# (a save from before births were spread, or with no source, has none)
	if d.get("births") is String and not str(d["births"]).is_empty():
		IceBirths.from_array(self, Marshalls.base64_to_raw(str(d["births"])).to_float64_array())
	else:
		IceBirths.reset(self)
	_room.from_text(str(d.get("room", "")), pieces)
	_rebuild_schedule(false, _st.sim_s)
	if d.get("zone") is Dictionary and d.get("zb") is Dictionary:
		zone.from_dict(d["zone"])
		_zb.from_dict(d["zb"], pieces)
	else:
		rebuild_zone()


func _state_fits(d: Dictionary) -> bool:
	if not (
		d.get("has_state", false)
		and d.get("pieces") is Dictionary
		and d.get("brash") is Dictionary
		and d.get("t") is String
		and d.get("rngs") is Array
		and (d["rngs"] as Array).size() == _sources.size()
	):
		return false
	var t: PackedFloat64Array = Marshalls.base64_to_raw(str(d["t"])).to_float64_array()
	return t.size() >= 4 and int(t[3]) == _sources.size() and t.size() >= 4 + int(t[3])


## A new field: fresh generators, then the warm start. Contact stays as it is.
func _warm_start() -> void:
	_c.started = true
	clear()
	_st.sim_s = 0.0
	_st.calve_times = PackedFloat64Array()
	_seed_sources()
	advance(config.warm_start_s)


## No contact piece lies within contact_m of the player's boat after a warm start or a time jump
## (a boat at anchor in the inlet, a skip or a tow): the ice is simply not there, so a piece never
## arrives on the hull and HullContact's spring never throws the boat.
func _clear_boat_area() -> void:
	if not contact_on or not _has_player():
		return
	var near: Array[IcePiece] = _hash.within(_player_pos(), config.contact_m)
	for p: IcePiece in near:
		_remove(p)
	if not near.is_empty():
		_rebuild_schedule(true, _st.sim_s)
		rebuild_zone()
