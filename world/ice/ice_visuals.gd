class_name IceVisuals
extends Node3D
## Draws an IceField's pieces (#18): at most five MultiMeshInstance3Ds (bergy bits near and far,
## growlers near and far, brash), visual only: it never changes the field and is not saved.
##
## Every frame the visible list is rebuilt by hand from the camera's distance (Godot's
## visibility_range works per node, not per instance): near meshes within lod_near_m, far meshes
## beyond it, and each kind culled past its cull_m. Pieces well behind the camera are left out
## too (the near bergy bits stay: they cast shadows into the view). Each MultiMesh is written with
## one bulk `buffer` assignment and `visible_instance_count`, and has a custom AABB over what it
## draws. Only the near bergy bits cast shadows. Bergy bits and growlers need contact_on; brash
## does not.
##
## A drawn piece is a record of four Vector4 rows (a 3x4 transform and the custom data the shader
## reads: variant, freeboard and draft over the waterline radius, opacity). Pieces within
## lod_near_m are recomputed every frame, the others round-robin every bob_far_every frames (brash
## always round-robin: it is small and numerous); the record in between is the last one.
##
## A piece is drawn where IceField.piece_pos puts it, heading carried on by its yaw rate. When
## a far piece steps (every coarse_dt_s, brash every brash_dt_s) its position can jump a little:
## the jump goes into an offset that decays over SNAP_TAU_S, so nothing visibly snaps.
##
## Pieces bob: the waterline sits at the water's height and the piece leans with its normal
## scaled by 1 / (1 + diam / 5) (a big bergy bit leans less than a growler). The surface comes
## from Waves.surface_at (a cheap batch query: the waves summed at the piece's own point with
## shelter and shallow-water factors, the horizontal orbit left out: Waves.height and
## Waves.normal cost 12.7 and 49 us a piece). A piece does not follow every wave: its heave is a
## damped oscillator (natural frequency sqrt(g / ((1 + added_mass) x draft)), damping ratio
## heave_damping), so waves shorter than its own period move it less than the water and lag it, and a low
## growler is washed over by crests (never by more than WASH_M, and its bottom never leaves the
## water). In the last fade_s of its life a piece sinks 0.5 m and fades (dithered). No lights: at night
## the ice shows only what the moon and the boat's lights give it.

enum Slot { BERGY_NEAR, BERGY_FAR, GROWLER_NEAR, GROWLER_FAR, BRASH }

const SLOT_COUNT: int = 5
const FLOATS_PER_INSTANCE: int = 16
const SINK_M: float = 0.5  # a piece sinks this far over its last fade_s
const SNAP_TAU_S: float = 1.0
const CARRY_CHECK_S: float = 0.5  # a line carried on for less than this is not looked at for land
## A brash chunk steps seldom, so what a step adds (a push out of a harbour pocket, a change of the
## current) is smoothed over this fraction of brash_dt_s (a quarter: 4 s at 16 s), not over 1 s.
const BRASH_SNAP_FRAC: float = 0.25
const FIRST_CAPACITY: int = 32
const AABB_PAD_M: float = 24.0  # the biggest piece's radius, and its lean
const AABB_PAD_Y_M: float = 12.0
const WASH_M: float = 0.3  # a crest may wash this far over a piece's top
const LEAN_REF_M: float = 5.0  # lean scale 1 / (1 + diam / this)
const BEHIND_M: float = 12.0  # a piece this far behind the camera's plane is not drawn
const SEA_MOVE_M2: float = 25.0  # a piece's shelter and depth are read again after it moves 5 m ...
const SEA_EVERY_S: float = 1.0  # ... or this many seconds of the visual clock
## The slot of a kind (BERGY, GROWLER, BRASH) near (0) or far (1).
const SLOT_OF: PackedInt32Array = [0, 1, 2, 3, 4, 4]

var field: IceField

var _mmi: Array[MultiMeshInstance3D] = []
var _rows: Array[PackedVector4Array] = []  # per slot: four rows per instance
var _floats: Array[PackedFloat32Array] = []  # per slot: the buffer last sent
var _cap := PackedInt32Array()
var _n := PackedInt32Array()
var _lo := PackedFloat32Array()  # per slot: the lowest x and z drawn from the camera ...
var _hi := PackedFloat32Array()  # ... and the highest (two floats a slot)
var _t: float = 0.0  # visual clock: the sum of the frames' deltas
var _frame: int = 0  # visual frame counter (the round-robin bob)
var _camera_override: Variant = null
var _cx: float = 0.0
var _cy: float = 0.0
var _cz: float = 0.0
var _fx: float = 0.0
var _fz: float = 0.0
var _fy: float = 0.0
var _cull_behind: bool = false
var _now: float = 0.0
var _near2: float = 0.0
var _cull2 := PackedFloat32Array([0.0, 0.0, 0.0])
var _every: int = 8
var _fade_s: float = 30.0
var _drawn_total: int = 0
var _omega := PackedFloat64Array()  # each wave's angular frequency, read once a frame
var _tau := PackedFloat64Array([1.0, 1.0, 1.0])  # drag_tau_s by kind
var _snap_tau := PackedFloat64Array([SNAP_TAU_S, SNAP_TAU_S, SNAP_TAU_S])  # smoothing time by kind
var _omega_gen: int = 0  # counts the changes of _omega (and of the heave settings): a response's age
var _heave_zeta: float = 1.0
var _added_mass: float = 0.5
var _tide: float = 0.0


func _init() -> void:
	name = "IceVisuals"
	var meshes: Array[Mesh] = [
		IceMeshes.bergy(false),
		IceMeshes.bergy(true),
		IceMeshes.growler(false),
		IceMeshes.growler(true),
		IceMeshes.brash(),
	]
	var kinds: Array[IcePiece.Kind] = [
		IcePiece.Kind.BERGY,
		IcePiece.Kind.BERGY,
		IcePiece.Kind.GROWLER,
		IcePiece.Kind.GROWLER,
		IcePiece.Kind.BRASH,
	]
	var names: Array[String] = ["BergyNear", "BergyFar", "GrowlerNear", "GrowlerFar", "Brash"]
	for s: int in SLOT_COUNT:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = meshes[s]
		var mi := MultiMeshInstance3D.new()
		mi.name = names[s]
		mi.multimesh = mm
		mi.material_override = IceMeshes.material(kinds[s])
		mi.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if s == Slot.BERGY_NEAR
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		mi.visible = false
		add_child(mi)
		_mmi.append(mi)
		_rows.append(PackedVector4Array())
		_floats.append(PackedFloat32Array())
		_cap.append(0)
		_n.append(0)
	_lo.resize(SLOT_COUNT * 2)
	_hi.resize(SLOT_COUNT * 2)


func _process(delta: float) -> void:
	if Clock.paused:
		return
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if _camera_override != null or cam == null:
		update(_camera_pos(), delta)
	else:
		update(cam.global_position, delta, -cam.global_transform.basis.z)


## Draws `f`'s pieces (null = nothing). The config's rendering numbers are read here.
func setup(f: IceField) -> void:
	field = f
	if f == null or f.config == null:
		return
	var cfg: IceConfig = f.config
	_near2 = cfg.lod_near_m * cfg.lod_near_m
	for k: int in 3:
		var c: float = float(cfg.cull_m.get(IcePiece.ICE_KINDS[k], 0.0))
		_cull2[k] = c * c
	for k: int in 3:
		_tau[k] = maxf(float(cfg.drag_tau_s.get(IcePiece.ICE_KINDS[k], 1.0)), 1e-6)
	_snap_tau[IcePiece.Kind.BRASH] = maxf(SNAP_TAU_S, cfg.brash_dt_s * BRASH_SNAP_FRAC)
	_every = maxi(cfg.bob_far_every, 1)
	_fade_s = maxf(cfg.fade_s, 1e-3)
	_heave_zeta = cfg.heave_damping
	_added_mass = cfg.added_mass
	_omega_gen += 1  # the heave settings may differ: every cached response is stale


## Tests: draw for this camera position instead of the viewport's camera.
func set_camera_position(p: Variant) -> void:
	_camera_override = p


## The MultiMeshInstance3D of a slot (tests).
func mmi(slot: int) -> MultiMeshInstance3D:
	return _mmi[slot]


## Instances drawn in a slot this frame.
func drawn(slot: int) -> int:
	return _n[slot]


func drawn_total() -> int:
	return _drawn_total


## The instance buffer of a slot as last sent to its MultiMesh (tests).
func instance_buffer(slot: int) -> PackedFloat32Array:
	return _floats[slot]


## One frame: rebuilds the visible lists for a camera at `cam` and writes the MultiMeshes. `dt`
## is the frame's time (the visual clock for the step smoothing); a non-zero `fwd` (the camera's
## forward axis) also leaves out pieces behind it.
func update(cam: Vector3, dt: float, fwd: Vector3 = Vector3.ZERO) -> void:
	_t += dt
	_frame += 1
	_cx = cam.x
	_cy = cam.y
	_cz = cam.z
	_fx = fwd.x
	_fy = fwd.y
	_fz = fwd.z
	_cull_behind = fwd != Vector3.ZERO
	for s: int in SLOT_COUNT:
		_n[s] = 0
		_lo[s * 2] = INF
		_lo[s * 2 + 1] = INF
		_hi[s * 2] = -INF
		_hi[s * 2 + 1] = -INF
	if field != null and field.config != null:
		_now = field.sim_time()
		_read_sea()
		if field.contact_on:
			_pass(field.pieces, false)
		_pass(field.brash, true)
	_drawn_total = 0
	for s: int in SLOT_COUNT:
		var n: int = _n[s]
		_drawn_total += n
		var mm: MultiMesh = _mmi[s].multimesh
		if n > 0:
			var fl: PackedFloat32Array = _rows[s].to_byte_array().to_float32_array()
			_floats[s] = fl
			mm.buffer = fl
			var lo := Vector3(
				_cx + _lo[s * 2] - AABB_PAD_M,
				_tide - AABB_PAD_Y_M,
				_cz + _lo[s * 2 + 1] - AABB_PAD_M
			)
			var hi := Vector3(
				_cx + _hi[s * 2] + AABB_PAD_M,
				_tide + AABB_PAD_Y_M,
				_cz + _hi[s * 2 + 1] + AABB_PAD_M
			)
			mm.custom_aabb = AABB(lo, hi - lo)
		mm.visible_instance_count = n
		_mmi[s].visible = n > 0


## One list of pieces: each piece's slot by kind and camera distance, its record (refreshed now or
## kept), copied into the slot's rows. Written out in one loop: this is the per-frame hot path.
func _pass(list: Array[IcePiece], is_brash: bool) -> void:
	var count: int = list.size()
	var now: float = _now
	var cx: float = _cx
	var cz: float = _cz
	var cy2: float = _cy * _cy
	var near2: float = _near2
	var every: int = _every
	var frame: int = _frame
	var behind: bool = _cull_behind
	var fx: float = _fx
	var fy: float = _fy
	var fz: float = _fz
	var cy: float = _cy
	var cull2: PackedFloat32Array = _cull2
	var counts: PackedInt32Array = _n
	var caps: PackedInt32Array = _cap
	var lo: PackedFloat32Array = _lo
	var hi: PackedFloat32Array = _hi
	var slots: PackedInt32Array = SLOT_OF
	var near_only_refresh: bool = not is_brash
	for idx: int in count:
		var p: IcePiece = list[idx]
		var pos: Vector2 = p.pos
		var vel: Vector2 = p.vel
		var tt: float = maxf(now - p.stamp, 0.0)
		var dx: float = pos.x + vel.x * tt - cx
		var dz: float = pos.y + vel.y * tt - cz
		var d2: float = dx * dx + dz * dz + cy2
		var kind: int = p.kind
		if d2 > cull2[kind]:
			continue
		var near: int = 0 if d2 < near2 else 1
		var slot: int = slots[kind * 2 + near]
		if behind and slot != Slot.BERGY_NEAR and dx * fx + dz * fz - cy * fy < -BEHIND_M:
			continue  # behind the camera: not seen, and no shadow of its own
		if (
			p.vis_kind != kind
			or (near == 0 and near_only_refresh)
			or frame - p.vis_f >= every
			or (idx + frame) % every == 0
		):
			_refresh(p, tt, kind)
		var n: int = counts[slot]
		if n >= caps[slot]:
			_grow(slot)
		var rows: PackedVector4Array = _rows[slot]
		var o: int = n * 4
		rows[o] = p.vis0
		rows[o + 1] = p.vis1
		rows[o + 2] = p.vis2
		rows[o + 3] = p.vis3
		counts[slot] = n + 1
		var b: int = slot * 2
		if dx < lo[b]:
			lo[b] = dx
		if dx > hi[b]:
			hi[b] = dx
		if dz < lo[b + 1]:
			lo[b + 1] = dz
		if dz > hi[b + 1]:
			hi[b + 1] = dz


## Where a piece is `t` seconds after its step: it started at `pos` with `vel` and its velocity
## relaxes toward `tgt` with time constant `tau`.
func _carry(pos: Vector2, vel: Vector2, tgt: Vector2, tau: float, t: float) -> Vector2:
	return pos + tgt * t + (vel - tgt) * (tau * (1.0 - exp(-t / tau)))


## Prepares the sea once a frame.
func _read_sea() -> void:
	_tide = Waves.tide_m
	Waves.surface_prepare()
	var om: PackedFloat64Array = Waves.surface_omegas()
	if om != _omega:  # a new sea: every piece's response is worked out again when it is next used
		_omega = om.duplicate()
		_omega_gen += 1


## Fills `out` (n real parts, then n imaginary parts): how a piece with this draft answers each
## wave. Its heave is a damped oscillator, natural frequency w0 = sqrt(g / ((1 + added_mass) x
## draft)), so the answer is H = 1 / (1 - u^2 + 2 i zeta u), u = wave / w0: shorter than its own
## period it moves less than the water and lags it, and the water stands over a low piece.
func _respond(draft_m: float, out: PackedFloat64Array) -> void:
	var w0: float = sqrt(Waves.G / maxf((1.0 + _added_mass) * draft_m, 0.05))
	var n: int = _omega.size()
	out.resize(n * 2)
	for i: int in n:
		if _heave_zeta <= 0.0:
			out[i] = 1.0
			out[n + i] = 0.0
			continue
		var u: float = _omega[i] / w0
		var re: float = 1.0 - u * u
		var im: float = 2.0 * _heave_zeta * u
		var d: float = re * re + im * im
		out[i] = re / d
		out[n + i] = -im / d


## Recomputes p's record: position (carried on from its stamp, a step smoothed away), heading,
## the water's height and lean, sizes, fade.
func _refresh(p: IcePiece, tt: float, kind: int) -> void:
	var tau: float = _tau[kind]
	var gt: float = 0.0 if p.grounded else 1.0
	var hold: float = p.vis_hold if p.vis_hold_stamp == p.stamp else -1.0
	var te: float = tt if hold < 0.0 else minf(tt, hold)
	var at: Vector2 = _carry(p.pos, p.vel, p.tgt * gt, tau, te)
	if hold < 0.0 and tt > CARRY_CHECK_S and Seabed.is_land(at):
		# The line meets land before the next step: held where it first does (found by halving
		# the time; once found it stays), so a chunk is never drawn across land. The next step
		# grounds it there.
		var lo: float = 0.0
		var hi: float = tt
		for i: int in 5:
			var mid: float = (lo + hi) * 0.5
			if Seabed.is_land(_carry(p.pos, p.vel, p.tgt * gt, tau, mid)):
				hi = mid
			else:
				lo = mid
		hold = lo
		te = lo
		at = _carry(p.pos, p.vel, p.tgt * gt, tau, te)
		p.vis_hold_stamp = p.stamp
		p.vis_hold = hold
	var x: float = at.x
	var z: float = at.y
	var ox: float = 0.0
	var oz: float = 0.0
	var stale: bool = _frame - p.vis_f > _every * 3  # culled for a while: no slide from the old line
	if p.vis_ok and not stale:
		var k: float = exp(-(_t - p.vis_t) / _snap_tau[kind])
		ox = p.vis_ox * k
		oz = p.vis_oz * k
		if p.vis_stamp != p.stamp and not p.near:
			# It stepped since the last record: where the old line would put it now, less where it
			# really is. The difference decays instead of showing as a jump.
			var tto: float = maxf(_now - p.vis_stamp, 0.0)
			if p.vis_hold_stamp == p.vis_stamp and p.vis_hold >= 0.0:
				tto = minf(tto, p.vis_hold)
			var old: Vector2 = _carry(
				Vector2(p.vis_px, p.vis_pz),
				Vector2(p.vis_vx, p.vis_vz),
				Vector2(p.vis_tx, p.vis_tz),
				tau,
				tto
			)
			ox += old.x - x
			oz += old.y - z
	p.vis_ox = ox
	p.vis_oz = oz
	p.vis_px = p.pos.x
	p.vis_pz = p.pos.y
	p.vis_vx = p.vel.x
	p.vis_vz = p.vel.y
	p.vis_tx = p.tgt.x * gt
	p.vis_tz = p.tgt.y * gt
	p.vis_stamp = p.stamp
	p.vis_t = _t
	p.vis_f = _frame
	p.vis_ok = true
	p.vis_kind = kind
	if hold >= 0.0 and Seabed.is_land(Vector2(x + ox, z + oz)):
		ox = 0.0  # a chunk held at the shore: the smoothing must not carry it onto land
		oz = 0.0
		p.vis_ox = 0.0
		p.vis_oz = 0.0
	x += ox
	z += oz
	var hd: float = p.heading + p.yaw_rate * tt
	var left: float = (p.life_s - p.age_s) / p.melt_rate - tt
	var gone: float = clampf(1.0 - left / _fade_s, 0.0, 1.0)
	var rr: float = p.diam_m * 0.5
	var lean: float = 1.0 / (1.0 + p.diam_m / LEAN_REF_M)
	var here := Vector2(x, z)
	var ddx: float = x - p.vis_sx
	var ddz: float = z - p.vis_sz
	if not p.vis_sok or ddx * ddx + ddz * ddz > SEA_MOVE_M2 or _t - p.vis_st >= SEA_EVERY_S:
		p.vis_shelter = Waves.shelter_at(here)  # these two cost more than the waves they scale
		p.vis_depth = Seabed.depth(here)
		p.vis_sx = x
		p.vis_sz = z
		p.vis_st = _t
		p.vis_sok = true
	var sf: Vector4
	var bob_y: float
	if Waves.is_far(here):  # #118: past the near grid the drawn sea is the long waves alone
		var far: float = Waves.swell_height(here)
		sf = Vector4(far, 0.0, 0.0, far)
		bob_y = far
	elif kind == IcePiece.Kind.BRASH:  # small and light: it follows the water
		sf = Waves.surface_at_in(here, p.vis_shelter, p.vis_depth)
		bob_y = sf.x
	else:
		if p.vis_gen != _omega_gen or p.vis_draft != p.draft_m:
			_respond(p.draft_m, p.vis_resp)
			p.vis_gen = _omega_gen
			p.vis_draft = p.draft_m
		sf = Waves.surface_at_in(here, p.vis_shelter, p.vis_depth, p.vis_resp)
		bob_y = clampf(sf.x, sf.w - p.freeboard_m - WASH_M, sf.w + 0.5 * p.draft_m)
	# The normal of the surface y(x, z) is (-gx, 1, -gz); the piece leans by `lean` of that.
	var up := Vector3(-sf.y * lean, 1.0, -sf.z * lean).normalized()
	var fwd := Vector3(sin(hd), 0.0, -cos(hd))
	var ax: Vector3 = up.cross(fwd).normalized()
	var az: Vector3 = ax.cross(up)
	p.vis0 = Vector4(ax.x * rr, up.x * rr, az.x * rr, x)
	p.vis1 = Vector4(ax.y * rr, up.y * rr, az.y * rr, bob_y - SINK_M * gone)
	p.vis2 = Vector4(ax.z * rr, up.z * rr, az.z * rr, z)
	p.vis3 = Vector4(
		float(p.variant % IcePiece.VARIANTS[kind]),
		p.freeboard_m / rr if rr > 0.0 else 0.0,
		p.draft_m / rr if rr > 0.0 else 0.0,
		1.0 - gone
	)


## Doubles a slot's capacity (instance count and rows together).
func _grow(slot: int) -> void:
	var cap: int = maxi(FIRST_CAPACITY, _cap[slot] * 2)
	_cap[slot] = cap
	_mmi[slot].multimesh.instance_count = cap
	_rows[slot].resize(cap * 4)


func _camera_pos() -> Vector3:
	if _camera_override != null:
		return _camera_override
	if is_inside_tree():
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam != null:
			return cam.global_position
	return Vector3.ZERO
