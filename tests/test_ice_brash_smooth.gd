extends GutTest
## Issue #18: how smoothly the ice is drawn (IceVisuals) while the field steps it seldom (brash every
## brash_dt_s, bergy bits and growlers every coarse_dt_s). 600 s at 60 frames a second, in the real
## Northern Sound, with the drawn record of every piece taken each frame:
##   - Inlet Narrows near peak ebb (planted brash in the jet, and the field's own bergy bits),
##   - a natural field at the glacier face,
##   - just after a live calving (the newborns and the births spread over steps).
## A record is the drawn position; it is refreshed every bob_far_every-th frame for a far piece, so the
## measure is taken when the record changes, over the time since the last change:
##   excess = |drawn displacement - local drift velocity x that time|, in metres, must stay under
##   JUMP_M; the drawn speed (the displacement over that time) must stay within SPEED_MPS of the local
##   drift velocity. Both are against the drift field itself (IceField.drift_at at the piece), so a
##   piece that simply lags the current (the field's own relaxation, tau 4 to 25 s) is counted too:
##   the allowance for it is the slack of SPEED_MPS. Ground and land: a piece may be drawn on land at
##   a shoreline for at most LAND_S in one stay (a step carries it a few metres past the water's edge
##   before the next step puts it back), never for longer.

const NORTH_ID: StringName = &"northwest"
const DT: float = 1.0 / 60.0
const RUN_S: float = 600.0
const NARROWS := Vector2(1133.0, 1157.0)
const WATCH_M: float = 350.0
const JUMP_M: float = 0.1
const SPEED_MPS: float = 0.5
const LAND_S: float = 1.0
const HOLD_LOOK_S: float = 2.0
## At a shore that a steady wind drives chunks into: a step grounds the chunk where the line met the
## water's edge, and the correction (the smoothing offset is dropped there) may be this big, for this long.
const SHORE_JUMP_M: float = 2.0
const SHORE_LAND_S: float = 2.5

var _cfg: IceConfig
var _real: RegionData
var _clock: Dictionary = {}
var _rate: float = 12.0
var _paused: bool = false


func before_all() -> void:
	_cfg = (load("res://data/ice_config.tres") as IceConfig).duplicate() as IceConfig
	_cfg.cull_m = {"bergy": 3000.0, "growler": 3000.0, "brash": 3000.0}
	_real = load(RegionIndex.path_for(NORTH_ID)) as RegionData
	RegionLoader.load_region(RegionIndex.path_for(NORTH_ID))
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	_paused = Clock.paused
	Clock.paused = false
	Wind.main = Wind.new(3, 0.0, 0.0, 0.0)


func after_all() -> void:
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Clock.paused = _paused
	Wind.main = null
	RegionLoader.clear()


func _field(rate: float) -> IceField:
	var r := RegionData.new()
	var g: IslandData = _real.island(&"glacier").duplicate() as IslandData
	g.calving = g.calving * rate
	r.islands = [g] as Array[IslandData]
	r.docks = _real.docks
	var f := IceField.new()
	f.setup(r, _cfg)
	f.contact_on = true
	return f


## Sets the clock to the time (within a day) when the current at `at` is strongest.
func _set_peak_time(at: Vector2) -> void:
	var best: float = 0.0
	var best_t: float = 0.0
	var t: float = 0.0
	while t < 86400.0:
		Clock.game_time = t
		var c: float = Waves.current(at).length()
		if c > best:
			best = c
			best_t = t
		t += 300.0
	Clock.game_time = best_t
	gut.p("peak current %.2f m/s at game time %.0f s" % [best, best_t])


## Runs RUN_S of frames and returns the worst numbers over the pieces of `kinds` within WATCH_M of `at`.
func _watch(f: IceField, at: Vector2, kinds: Array[int]) -> Dictionary:
	var v := IceVisuals.new()
	add_child_autofree(v)
	v.set_process(false)
	v.setup(f)
	var cam := Vector3(at.x, 6.0, at.y)
	v.set_camera_position(cam)
	f.set_focus(at + Vector2(5000.0, 5000.0))  # nobody near: every piece is far
	var last: Dictionary = {}  # piece -> [x, z, t_changed, on_land_since]
	var worst_excess: float = 0.0
	var worst_speed: float = 0.0
	var worst_land: float = 0.0
	var samples: int = 0
	var frames: int = int(RUN_S / DT)
	for i: int in frames:
		Clock.advance(DT)
		f.step(DT)
		v.update(cam, DT)
		var t: float = float(i) * DT
		var all: Array[IcePiece] = []
		all.append_array(f.pieces)
		all.append_array(f.brash)
		for p: IcePiece in all:
			if not kinds.has(p.kind) or p.dead or not p.vis_ok:
				continue
			var x: float = p.vis0.w
			var z: float = p.vis2.w
			if Vector2(x, z).distance_to(at) > WATCH_M:
				last.erase(p)
				continue
			var land: bool = Seabed.is_land(Vector2(x, z))
			if not last.has(p):
				last[p] = [x, z, t, t if land else -1.0]
				continue
			var e: Array = last[p]
			if land:
				if e[3] < 0.0:
					e[3] = t
				worst_land = maxf(worst_land, t - float(e[3]))
			else:
				e[3] = -1.0
			if x == e[0] and z == e[1]:
				continue
			var span: float = t - float(e[2])
			var drift: Vector2 = f.drift_at(Vector2(e[0], e[1]), p.ice_kind)
			if p.grounded:
				e[0] = x
				e[1] = z
				e[2] = t
				continue
			var d := Vector2(x - float(e[0]), z - float(e[1]))
			worst_excess = maxf(worst_excess, (d - drift * span).length())
			# (a chunk held at the water's edge is slower than the drift by design)
			if not Seabed.is_land(Vector2(x, z) + drift * HOLD_LOOK_S):
				worst_speed = maxf(worst_speed, (d / span - drift).length())
			samples += 1
			e[0] = x
			e[1] = z
			e[2] = t
	return {"excess": worst_excess, "speed": worst_speed, "land_s": worst_land, "n": samples}


func _report(label: String, r: Dictionary) -> void:
	(
		gut
		. p(
			(
				"%s: worst jump excess %.3f m, worst speed difference %.3f m/s, longest stay on land %.2f s (%d records)"
				% [label, r["excess"], r["speed"], r["land_s"], r["n"]]
			)
		)
	)


func _check(r: Dictionary, label: String, shore: bool = false) -> void:
	_report(label, r)
	assert_gt(r["n"], 200, label + ": enough records")
	assert_lte(r["excess"], SHORE_JUMP_M if shore else JUMP_M, label + ": no jump beyond drift")
	assert_lte(r["speed"], 2.0 if shore else SPEED_MPS, label + ": drawn speed follows the drift")
	assert_lte(
		r["land_s"], SHORE_LAND_S if shore else LAND_S, label + ": never drawn on land for long"
	)


func test_brash_at_the_narrows_near_peak_ebb() -> void:
	Clock.day_rate = 1.0
	_set_peak_time(NARROWS)
	var f: IceField = _field(1.0)
	f.spawn_field()
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for i: int in 60:
		var p: IcePiece = IcePiece.make(
			IcePiece.Kind.BRASH,
			_cfg,
			rng,
			NARROWS + Vector2(rng.randf_range(-150.0, 150.0), rng.randf_range(-150.0, 150.0))
		)
		f._keep(p, f.sim_time())
	_check(_watch(f, NARROWS, [IcePiece.Kind.BRASH]), "brash at the narrows")
	f.free()


func test_brash_in_a_natural_field_at_the_face() -> void:
	Clock.day_rate = 12.0
	var f: IceField = _field(1.0)
	f.spawn_field()
	_check(_watch(f, f.face_point(0), [IcePiece.Kind.BRASH]), "brash at the face")
	f.free()


func test_brash_just_after_a_live_calving() -> void:
	Clock.day_rate = 12.0
	var f: IceField = _field(1.0)
	f.spawn_field()
	f.calve_next_step()
	_check(_watch(f, f.face_point(0), [IcePiece.Kind.BRASH]), "brash after a calving")
	f.free()


## A water point near the face with land within 40 m in some direction, and that direction (toward it).
func _shore_spot(f: IceField) -> Array:
	var c: Vector2 = f.face_point(0)
	for r: float in [150.0, 250.0, 350.0, 450.0]:
		for k: int in 72:
			var a: float = TAU * float(k) / 72.0
			var q: Vector2 = c + Vector2(cos(a), sin(a)) * r
			if Seabed.is_land(q) or Seabed.depth(q) < 8.0:
				continue
			for j: int in 72:
				var b: float = TAU * float(j) / 72.0
				var u := Vector2(cos(b), sin(b))
				if Seabed.is_land(q + u * 40.0) and not Seabed.is_land(q + u * 10.0):
					return [q, u]
	return []


func test_brash_blown_onto_a_shore() -> void:
	Clock.day_rate = 12.0
	var f: IceField = _field(1.0)
	f.spawn_field()
	var spot: Array = _shore_spot(f)
	assert_false(spot.is_empty(), "a shore near the face")
	var q: Vector2 = spot[0]
	var u: Vector2 = spot[1]
	# 20 m/s of wind toward the shore: the brash's 1.5 % windage carries it 0.3 m/s onto it.
	Wind.main.set_now(atan2(-u.x, u.y) + PI, 20.0, 0.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i: int in 40:
		var p: IcePiece = IcePiece.make(
			IcePiece.Kind.BRASH,
			_cfg,
			rng,
			q + Vector2(rng.randf_range(-20.0, 20.0), rng.randf_range(-20.0, 20.0))
		)
		if not Seabed.is_land(p.pos):
			f._keep(p, f.sim_time())
	_check(_watch(f, q, [IcePiece.Kind.BRASH]), "brash blown onto a shore", true)
	Wind.main = Wind.new(3, 0.0, 0.0, 0.0)
	f.free()


func test_bergy_bits_and_growlers_in_a_natural_field() -> void:
	Clock.day_rate = 12.0
	var f: IceField = _field(1.0)
	f.spawn_field()
	var mid: Vector2 = f.pieces[f.pieces.size() / 2].pos
	var kinds: Array[int] = [IcePiece.Kind.BERGY, IcePiece.Kind.GROWLER]
	_check(_watch(f, mid, kinds), "bergy bits and growlers")
	f.free()
