class_name IcePiece
extends RefCounted
## One piece of floating ice (#18): a bergy bit, a growler or a brash chunk. Contact pieces (the
## bergy bits and growlers) are the objects ContactWorld.moving takes (#90): pos, heading, vel,
## outline, mass, yaw_rate and add_contact_force. IceField steps them; this class only holds
## the state, its derived numbers (draft, mass, outline) and the response to a contact force.

enum Kind { BERGY, GROWLER, BRASH }

const BRASH_FREEBOARD_M: float = 0.3  # a brash chunk stands the lesser of this and a quarter of its diameter
const ICE_KINDS: Array[StringName] = [&"bergy", &"growler", &"brash"]
const VARIANTS: Array[int] = [6, 4, 4]  # mesh variants per kind
const DENSITY: float = 900.0  # kg/m³
const OUTLINE_POINTS: int = 8
const ARRAY_SIZE: int = 27
## Seconds one add_contact_force call stands for (HullContact's sub-step; the boat's rate is 240 Hz).
const SUBSTEP_H: float = 1.0 / 240.0

var kind: Kind = Kind.BERGY
var ice_kind: StringName = &"bergy"  # HullContact checks for this property
var pos: Vector2 = Vector2.ZERO
var vel: Vector2 = Vector2.ZERO
var heading: float = 0.0  # compass radians
var yaw_rate: float = 0.0  # rad/s
var yaw_own: float = 0.0  # the rate it was drawn with; yaw_rate relaxes back to it
## IceField's stepping state (all saved but the last three): the sim time it has been stepped
## to, when a far piece steps next, whether it is near the player (stepped every inner step),
## when it last re-read its surroundings, its drift target and its melt rate.
var stamp: float = -1.0  # -1 = not yet tracked by a field
var due: float = 0.0
var near: bool = false
var env_last: float = 0.0  # sim time of its last full step (the surroundings re-read)
var tgt: Vector2 = Vector2.ZERO
var melt_rate: float = 1.0
## Not saved: removed from the field (stale entries in its schedule are skipped), and the hash.
var dead: bool = false
## Not saved: in ContactWorld.moving now (IceField's contact set).
var contact: bool = false
var hashed: bool = false
var cell: Vector2i = Vector2i.ZERO
## Not saved: what IceVisuals keeps per piece (its drawn record, the line it last carried the
## piece on, and the offset that smooths a step away).
## The record as four rows of the instance buffer (transform rows, then the custom data).
var vis0: Vector4 = Vector4.ZERO
var vis1: Vector4 = Vector4.ZERO
var vis2: Vector4 = Vector4.ZERO
var vis3: Vector4 = Vector4.ZERO
var vis_ok: bool = false
var vis_kind: int = -1
var vis_t: float = 0.0
var vis_f: int = -1000  # IceVisuals' frame of the record
var vis_stamp: float = 0.0
var vis_px: float = 0.0
var vis_pz: float = 0.0
var vis_vx: float = 0.0
var vis_vz: float = 0.0
var vis_hold: float = -1.0  # a line carried on is held (met land) after this many seconds ...
var vis_hold_stamp: float = -1.0  # ... for the step with this stamp
var vis_tx: float = 0.0  # the drift target the line was drawn with
var vis_tz: float = 0.0
var vis_ox: float = 0.0
var vis_oz: float = 0.0
## The shelter and depth last read at (vis_sx, vis_sz) at visual time vis_st, and the heave response
## last worked out for the draft vis_draft under the wave set vis_gen (IceVisuals re-reads them
## when the piece has moved some metres or a second has passed, and when the draft or the waves change).
var vis_sok: bool = false
var vis_sx: float = 0.0
var vis_sz: float = 0.0
var vis_st: float = 0.0
var vis_shelter: float = 1.0
var vis_depth: float = 0.0
var vis_gen: int = -1
var vis_draft: float = -1.0
var vis_resp := PackedFloat64Array()
var diam_m: float = 1.0  # waterline diameter, shrinks as it melts
var freeboard_m: float = 0.5
var draft_m: float = 2.0
var mass: float = 1000.0
## 8 points, x forward, y starboard. Built when first read after a size change, because a melting
## piece changes size every few steps and only the pieces near the boat are ever read.
var outline: PackedVector2Array:
	get:
		if _outline_dirty:
			_outline = make_outline(diam_m, variant)
			_outline_dirty = false
		return _outline
var age_s: float = 0.0
var life_s: float = 1.0
var variant: int = 0
var grounded: bool = false
var damage_from_mps: float = 0.3
var damage_pct_per_mps: float = 25.0
## Size when new; the melt scales these by (1 − age / life)^(1/3).
var diam0_m: float = 1.0
var freeboard0_m: float = 0.5
## Seconds one add_contact_force call stands for; the field sets it from the boat's sub-step rate.
var substep_h: float = SUBSTEP_H

var _added_mass: float = 0.5
var _draft_ratio: float = 4.0
var _outline := PackedVector2Array()
var _outline_dirty: bool = true
var _melt_scale: float = 1.0  # the size scale outline and mass were last derived for


## A new piece of this kind at p, its sizes, mesh variant, yaw rate and life drawn from rng.
static func make(
	k: Kind, cfg: IceConfig, rng: RandomNumberGenerator, p: Vector2, heading_rad: float = 0.0
) -> IcePiece:
	var piece := IcePiece.new()
	piece.kind = k
	piece.ice_kind = ICE_KINDS[k]
	piece.pos = p
	piece.heading = heading_rad
	var diam: Vector2 = cfg.brash_diam_m
	var free: Vector2 = Vector2(0.1, 0.3)
	match k:
		Kind.BERGY:
			diam = cfg.bergy_diam_m
			free = cfg.bergy_freeboard_m
		Kind.GROWLER:
			diam = cfg.growler_diam_m
			free = cfg.growler_freeboard_m
	piece.diam0_m = rng.randf_range(diam.x, diam.y)
	piece.freeboard0_m = (
		rng.randf_range(free.x, free.y)
		if k != Kind.BRASH
		else minf(piece.diam0_m * 0.25, BRASH_FREEBOARD_M)
	)
	piece.variant = rng.randi_range(0, VARIANTS[k] - 1)
	piece.yaw_own = deg_to_rad(rng.randf_range(cfg.yaw_rate_deg_s.x, cfg.yaw_rate_deg_s.y))
	piece.yaw_rate = piece.yaw_own
	var life: Vector2 = cfg.life_s[piece.ice_kind]
	piece.life_s = rng.randf_range(life.x, life.y)
	piece._added_mass = cfg.added_mass
	piece._draft_ratio = cfg.draft_ratio
	piece.set_kind_numbers(cfg)
	piece.set_scale(1.0)
	return piece


## The damage numbers of the current kind (also after a bergy bit melts into a growler).
func set_kind_numbers(cfg: IceConfig) -> void:
	damage_from_mps = float(cfg.damage_from_mps.get(ice_kind, 0.0))
	damage_pct_per_mps = float(cfg.damage_pct_per_mps.get(ice_kind, 0.0))


## Sizes, draft, mass and outline for the melt scale s (1 = new).
func set_scale(s: float) -> void:
	_melt_scale = s
	diam_m = diam0_m * s
	freeboard_m = freeboard0_m * s
	draft_m = freeboard_m * _draft_ratio
	# An ellipsoid: the waterline radius, and half of freeboard + draft.
	var a: float = diam_m * 0.5
	var c: float = (freeboard_m + draft_m) * 0.5
	mass = DENSITY * 4.0 / 3.0 * PI * a * a * c
	_outline_dirty = true


## The melt scale the derived numbers were last computed for.
func scale_now() -> float:
	return _melt_scale


## Where the piece is at sim time t: its position at its stamp carried on by its velocity (a far
## piece is only stepped every coarse_dt_s). For drawing; nothing is saved or changed.
func pos_at(t: float) -> Vector2:
	return pos + vel * maxf(t - stamp, 0.0)


## In its last fade_s sim seconds of life (the melt runs melt_rate times as fast outside the
## inlet): the piece sinks and fades, and is no longer solid for the boat (#18 ruling).
func fading(fade_s: float) -> bool:
	return life_s - age_s <= fade_s * melt_rate


## Effective mass (added mass of the water it drags along).
func effective_mass() -> float:
	return mass * (1.0 + _added_mass)


## The convex 8-point outline for a waterline diameter and variant (x forward, y starboard).
static func make_outline(diam: float, var_id: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var r: float = diam * 0.5
	for i: int in OUTLINE_POINTS:
		var wobble: float = float((var_id * 7 + i * 13) % 5) / 4.0  # 0..1, fixed by the variant
		var rr: float = r * (0.9 + 0.1 * wobble)
		var a: float = TAU * float(i) / float(OUTLINE_POINTS)
		out.append(Vector2(cos(a), sin(a)) * rr)
	return out


## #90's moving-object hook: a world force (N) on the piece for one sub-step, at world point
## `at`. It changes the velocity with the effective mass and, off the centre, the yaw rate with
## I = m d² / 8.
func add_contact_force(force: Vector2, at: Vector2) -> void:
	var m: float = effective_mass()
	if m <= 0.0:
		return
	if grounded:
		return  # held fast by the bottom
	vel += force * substep_h / m
	var inertia: float = m * diam_m * diam_m / 8.0
	if inertia > 0.0:
		var r: Vector2 = at - pos
		var torque: float = r.x * force.y - r.y * force.x
		yaw_rate += torque * substep_h / inertia


## The piece as doubles (for IceField.to_dict): a saved piece comes back exactly.
func to_array() -> PackedFloat64Array:
	var a := PackedFloat64Array()
	a.resize(ARRAY_SIZE)
	a[0] = float(kind)
	a[1] = pos.x
	a[2] = pos.y
	a[3] = vel.x
	a[4] = vel.y
	a[5] = heading
	a[6] = yaw_rate
	a[7] = yaw_own
	a[8] = diam0_m
	a[9] = freeboard0_m
	a[10] = _melt_scale
	a[11] = age_s
	a[12] = life_s
	a[13] = float(variant)
	a[14] = 1.0 if grounded else 0.0
	a[15] = damage_from_mps
	a[16] = damage_pct_per_mps
	a[17] = _added_mass
	a[18] = _draft_ratio
	a[19] = substep_h
	a[20] = stamp
	a[21] = due
	a[22] = 1.0 if near else 0.0
	a[23] = env_last
	a[24] = tgt.x
	a[25] = tgt.y
	a[26] = melt_rate
	return a


static func from_array(a: PackedFloat64Array) -> IcePiece:
	var piece := IcePiece.new()
	if a.size() < ARRAY_SIZE:
		return piece
	piece.kind = int(a[0]) as Kind
	piece.ice_kind = ICE_KINDS[int(a[0])]
	piece.pos = Vector2(a[1], a[2])
	piece.vel = Vector2(a[3], a[4])
	piece.heading = a[5]
	piece.yaw_rate = a[6]
	piece.yaw_own = a[7]
	piece.diam0_m = a[8]
	piece.freeboard0_m = a[9]
	piece.age_s = a[11]
	piece.life_s = a[12]
	piece.variant = int(a[13])
	piece.grounded = a[14] > 0.5
	piece.damage_from_mps = a[15]
	piece.damage_pct_per_mps = a[16]
	piece._added_mass = a[17]
	piece._draft_ratio = a[18]
	piece.substep_h = a[19]
	piece.stamp = a[20]
	piece.due = a[21]
	piece.near = a[22] > 0.5
	piece.env_last = a[23]
	piece.tgt = Vector2(a[24], a[25])
	piece.melt_rate = a[26]
	piece.set_scale(a[10])
	return piece


## A list of pieces as one text: their float arrays (doubles, ARRAY_SIZE each) as raw bytes,
## compressed, in base64. One line instead of one line per number in the pretty-printed save.
static func pack_list(list: Array[IcePiece]) -> Dictionary:
	if list.is_empty():
		return {"n": 0}
	var flat := PackedFloat64Array()
	for p: IcePiece in list:
		flat.append_array(p.to_array())
	var raw: PackedByteArray = flat.to_byte_array()
	return {
		"n": list.size(),
		"bytes": raw.size(),
		"z": Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_ZSTD)),
	}


static func unpack_list(src: Dictionary, into: Array[IcePiece]) -> void:
	var n: int = int(src.get("n", 0))
	if n <= 0:
		return
	var packed: PackedByteArray = Marshalls.base64_to_raw(str(src["z"]))
	var raw: PackedByteArray = packed.decompress(int(src["bytes"]), FileAccess.COMPRESSION_ZSTD)
	var flat: PackedFloat64Array = raw.to_float64_array()
	var size: int = IcePiece.ARRAY_SIZE
	for k: int in n:
		into.append(IcePiece.from_array(flat.slice(k * size, (k + 1) * size)))
