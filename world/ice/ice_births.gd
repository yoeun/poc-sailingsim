class_name IceBirths
extends RefCounted
## A calving's pieces are born over several inner steps (#18): a calving at the cap makes 60 or more
## pieces, which cost about 1 ms in one step. The draws are exactly those of a calving made at once
## (the counts, then every bergy bit, growler and brash chunk in turn, then the next gap), so the
## same seed gives the same pieces; only when each is made differs. A piece carries the calving's
## own time as its stamp, so its first step covers the time since. The `calved` signal, the splash
## and the sound come once, when the calving starts. The state per source is five doubles in
## IceField's state (and its save): the calving time, the bergy bits, growlers and brash still to
## make, whether the calving owes its next gap (a timed calving does; calve_now does not) and the
## births credit. advance() and calve_now() make all of them at once.
##
## The caps: a live calving makes room for what it will make (IceRoom): it walks the pieces a few
## a step to find the smallest growlers, else the smallest bergy bits, that _trim would drop, then
## removes one every other step. The births wait for the walk and for a free place. advance() makes
## everything and trims after, as it always did.

const PER_STEP: float = 0.125  # births an inner step (a window of 16 steps holds 2: about 0.04 ms)
const STRIDE: int = 6
const T: int = 0
const BERGY: int = 1
const GROWLER: int = 2
const BRASH: int = 3
const OWES: int = 4
const CREDIT: int = 5
const ALL: int = 1000000


static func reset(f: IceField) -> void:
	f._st.pend = PackedFloat64Array()
	f._st.pend.resize(STRIDE * f.source_count())


static func active(f: IceField, i: int) -> bool:
	var pend: PackedFloat64Array = f._st.pend
	var o: int = i * STRIDE
	return o + STRIDE <= pend.size() and pend[o + BERGY] + pend[o + GROWLER] + pend[o + BRASH] > 0.0


## A calving of source i at sim time t starts: the counts are drawn, the signal and the splash
## come now, the pieces follow (all at once while advancing).
static func begin(f: IceField, i: int, t: float, owes_gap: bool) -> void:
	var rng: RandomNumberGenerator = f._st.rngs[i]
	var cfg: IceConfig = f.config
	var nb: int = rng.randi_range(cfg.calving_bergy.x, cfg.calving_bergy.y)
	var ng: int = rng.randi_range(cfg.calving_growlers.x, cfg.calving_growlers.y)
	var nr: int = rng.randi_range(cfg.calving_brash.x, cfg.calving_brash.y)
	var o: int = i * STRIDE
	f._st.pend[o + T] = t
	f._st.pend[o + BERGY] = float(nb)
	f._st.pend[o + GROWLER] = float(ng)
	f._st.pend[o + BRASH] = float(nr)
	f._st.pend[o + OWES] = 1.0 if owes_gap else 0.0
	f._st.pend[o + CREDIT] = 1.0  # the first birth comes in the first step
	if nb + ng + nr == 0:  # nothing to make (a config of zero ranges): the gap is due now
		f._st.pend[o + OWES] = 0.0
		if owes_gap:
			f._st.next_s[i] += f._draw_gap(i)
		f.calved.emit(f._sources[i].id, 0, 0)
		return
	if f.contact_on and not f.advancing:
		f._room.start(f, nb + ng, nr)
	elif not f.advancing:
		f._room.start(f, 0, nr)
	f.calved.emit(f._sources[i].id, nb if f.contact_on else 0, ng if f.contact_on else 0)
	f._calving_fx(i)
	if f.advancing:
		make(f, i, ALL)


## One inner step's births, for every source with some left.
static func step(f: IceField) -> void:
	var room: IceRoom = f._room
	if room.active:
		room.step(f)
		if room.blocks(f):
			return
	for i: int in f.source_count():
		if active(f, i):
			var o: int = i * STRIDE
			f._st.pend[o + CREDIT] += PER_STEP
			var n: int = int(f._st.pend[o + CREDIT])
			if n > 0:
				f._st.pend[o + CREDIT] -= float(n)
				make(f, i, n)


## Makes everything that is left, now (a time jump, calve_now).
static func flush(f: IceField) -> void:
	f._room.finish_now(f)
	for i: int in f.source_count():
		if active(f, i):
			make(f, i, ALL)


## A clear or a new field: the births still to come are dropped; a timed calving still draws its gap.
static func cancel(f: IceField) -> void:
	f._room.reset()
	for i: int in f.source_count():
		if active(f, i):
			var o: int = i * STRIDE
			f._st.pend[o + BERGY] = 0.0
			f._st.pend[o + GROWLER] = 0.0
			f._st.pend[o + BRASH] = 0.0
			_finish(f, i)


## Up to `limit` births of source i, in the order of a calving made at once.
static func make(f: IceField, i: int, limit: int) -> void:
	var o: int = i * STRIDE
	var pend: PackedFloat64Array = f._st.pend
	var rng: RandomNumberGenerator = f._st.rngs[i]
	var shape: IslandShapes.FjordShape = f._shapes[i]
	var t: float = pend[o + T]
	var made: int = 0
	var kinds: Array[IcePiece.Kind] = [
		IcePiece.Kind.BERGY, IcePiece.Kind.GROWLER, IcePiece.Kind.BRASH
	]
	for k: int in 3:
		while pend[o + BERGY + k] > 0.0 and made < limit:
			pend[o + BERGY + k] -= 1.0
			made += 1
			var p: IcePiece = f._new_piece(kinds[k], shape, rng)
			if p != null and (f.contact_on or kinds[k] == IcePiece.Kind.BRASH):
				if f.contact_on and not f.advancing and kinds[k] != IcePiece.Kind.BRASH:
					IceAi.clear_of_boat(f, p)  # a boat lying at the face (advance clears its own)
				f._keep(p, t)
	if (
		made > 0
		and (
			f.advancing
			or f.pieces.size() > f.config.max_pieces
			or f.brash.size() > f.config.max_brash
		)
	):
		f._trim()  # (live, room is made as it goes: only a calving bigger than the cap lands here)
	if not active(f, i):
		_finish(f, i)


static func _finish(f: IceField, i: int) -> void:
	var o: int = i * STRIDE
	if f._st.pend[o + OWES] > 0.5:
		f._st.next_s[i] += f._draw_gap(i)
	f._st.pend[o + OWES] = 0.0


## The pending births as text ("" with no source: base64 of nothing is an engine error).
static func to_text(f: IceField) -> String:
	if f._st.pend.is_empty():
		return ""
	return Marshalls.raw_to_base64(f._st.pend.to_byte_array())


static func from_array(f: IceField, a: PackedFloat64Array) -> void:
	reset(f)
	if a.size() == f._st.pend.size():
		f._st.pend = a.duplicate()
