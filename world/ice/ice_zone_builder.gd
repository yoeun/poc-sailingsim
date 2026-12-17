class_name IceZoneBuilder
extends RefCounted
## Builds the IceZone grid (#18) from the contact pieces, in small chunks spread over the inner
## steps, so a rebuild never lands on one step. The work is a pure function of the piece cells
## snapshotted at its start (`snap_ix`, `snap_iy`) and how far it has got (`stage`, `done`), so a
## load mid-rebuild (to_dict / from_dict) replays the finished chunks and continues identically.
##
## Stages: SNAP (each piece's cell, now), MARK (every piece marks the cells within zone_pad_m and
## counts toward the cells within 200 m), DILATE and ERODE (close the grid by zone_close_m / 2),
## PUBLISH (find the thick cells, crop, and swap the result into the IceZone at once).
## Grids are bit rows (64 cells a word), so the closing is a few word operations per row.

enum Stage { SNAP, MARK, DILATE, ERODE, PUBLISH }

## Chunks run per sim second, and the pieces one chunk handles. A rebuild of 300 pieces is
## 15 + 75 + 2 x 8 + 1 chunks (the closing is cut in MORPH_PARTS row bands for each of its two
## passes, so no chunk is much dearer than the rest), so it fills most of the time between rebuilds
## and no 16 steps (x16) carry more than a few of them.
const CHUNKS_PER_S: float = 34.0
const MORPH_PARTS: int = 4
const SNAP_CHUNK: int = 20
const MARK_CHUNK: int = 4
## "A cell is thick with at least thick_count contact pieces within 200 m" (spec).
const THICK_R_M: float = 200.0

var active: bool = false
var next_s: float = 0.0  # sim time the next rebuild starts
var credit: float = 0.0
var stage: Stage = Stage.SNAP
var n: int = 0  # pieces at the start
var done: int = 0  # pieces done in the current stage
var snap_ix := PackedInt32Array()
var snap_iy := PackedInt32Array()
var chunks_run: int = 0  # chunks run so far (tests and the F3 line; not saved)

var _cfg: IceConfig
var _list: Array[IcePiece] = []  # the pieces to snapshot, taken at begin (SNAP only)
var _pad_hw := PackedInt32Array()  # per dy in -R..R: the half width in cells of the pad disk
var _pad_pat := PackedInt64Array()  # the same as bit patterns
var _pad_r: int = 0
var _close_r: int = 1
var _margin: int = 0
var _thick := PackedInt32Array()  # the 200 m disk as (dx, dy) pairs
var _cur := PackedInt64Array()  # the closing under way: after the row pass (not saved)
var _out := PackedInt64Array()  # and after the column pass
# Working grid, rebuilt from the snapshot (not saved).
var _ix_lo: int = 0  # world cell index of working column 0 (a multiple of 64)
var _iy_lo: int = 0
var _words: int = 1
var _h: int = 1
var _rows := PackedInt64Array()
var _thick_rows := PackedInt64Array()
var _thick_lin := PackedInt32Array()  # the disk as offsets into _cnt
var _cnt := PackedInt32Array()


func setup(cfg: IceConfig) -> void:
	_cfg = cfg
	_pad_r = floori(cfg.zone_pad_m / cfg.grid_m + 1e-9)
	_pad_hw.resize(_pad_r * 2 + 1)
	_pad_pat.resize(_pad_r * 2 + 1)
	var rp: float = cfg.zone_pad_m / cfg.grid_m
	for dy: int in range(-_pad_r, _pad_r + 1):
		_pad_hw[dy + _pad_r] = floori(sqrt(maxf(rp * rp - dy * dy, 0.0)) + 1e-9)
		_pad_pat[dy + _pad_r] = (1 << (_pad_hw[dy + _pad_r] * 2 + 1)) - 1
	_close_r = maxi(floori(cfg.zone_close_m * 0.5 / cfg.grid_m + 1e-9), 1)
	var rt: float = THICK_R_M / cfg.grid_m
	var rt_i: int = ceili(rt)
	_thick.clear()
	for dy: int in range(-rt_i, rt_i + 1):
		for dx: int in range(-rt_i, rt_i + 1):
			if dx * dx + dy * dy <= rt * rt + 1e-9:
				_thick.append(dx)
				_thick.append(dy)
	_margin = maxi(_pad_r, rt_i) + _close_r + 1
	reset()


## Drops any rebuild in progress.
func reset() -> void:
	active = false
	credit = 0.0
	stage = Stage.SNAP
	n = 0
	done = 0
	snap_ix = PackedInt32Array()
	snap_iy = PackedInt32Array()
	_list = []
	_release()


func _release() -> void:
	_rows = PackedInt64Array()
	_thick_rows = PackedInt64Array()
	_cnt = PackedInt32Array()
	_cur = PackedInt64Array()
	_out = PackedInt64Array()


## Starts a rebuild of the contact pieces alive now. The snapshot walks a copy of the list taken
## here, so a piece that melts away (it is marked `dead`) and shifts the live list during the
## ~0.3 s the snapshot takes can neither hide another piece nor be missed. A piece born or
## converted meanwhile: a calving's newborn joins the next rebuild (it appears at the glacier
## face, at most one cycle late); a bergy bit that becomes a growler is the same object and is
## snapped as it is.
func begin(list: Array[IcePiece]) -> void:
	active = true
	credit = 0.0
	stage = Stage.SNAP
	n = list.size()
	_list = list.duplicate()
	done = 0
	snap_ix.resize(0)
	snap_iy.resize(0)


## One chunk of work. `now_s` is the field's sim time (the snapshot carries each piece's
## position on to it), `zone` takes the result. false when the rebuild finished.
func chunk(now_s: float, zone: IceZone) -> bool:
	chunks_run += 1
	match stage:
		Stage.SNAP:
			var hi: int = mini(done + SNAP_CHUNK, n)
			for k: int in range(done, hi):
				var p: IcePiece = _list[k]
				if p != null and not p.dead:
					var q: Vector2 = p.pos_at(now_s)
					snap_ix.append(floori(q.x / _cfg.grid_m))
					snap_iy.append(floori(q.y / _cfg.grid_m))
			done = hi
			if done >= n:
				_list = []
				_prepare()
				stage = Stage.MARK
				done = 0
		Stage.MARK:
			var hi: int = mini(done + MARK_CHUNK, snap_ix.size())
			_mark_range(done, hi)
			done = hi
			if done >= snap_ix.size():
				stage = Stage.DILATE
				done = 0
		Stage.DILATE:
			_morph_step(true)
		Stage.ERODE:
			_morph_step(false)
		_:
			_publish(zone)
			active = false
			_release()
			return false
	return true


## Everything at once, from the pieces as they are (warm start, load without a zone, tests).
func build_now(pieces: Array[IcePiece], now_s: float, zone: IceZone) -> void:
	begin(pieces)
	while chunk(now_s, zone):
		pass


## The cells the snapshot covers: working grid size and origin, the arrays.
func _prepare() -> void:
	var m: int = snap_ix.size()
	if m == 0:
		_words = 0
		_h = 0
		_rows = PackedInt64Array()
		_thick_rows = PackedInt64Array()
		_cnt = PackedInt32Array()
		return
	var x0: int = snap_ix[0]
	var x1: int = x0
	var y0: int = snap_iy[0]
	var y1: int = y0
	for k: int in m:
		x0 = mini(x0, snap_ix[k])
		x1 = maxi(x1, snap_ix[k])
		y0 = mini(y0, snap_iy[k])
		y1 = maxi(y1, snap_iy[k])
	x0 -= _margin
	x1 += _margin
	y0 -= _margin
	y1 += _margin
	var w0: int = floori(x0 / 64.0)
	_ix_lo = w0 * 64
	_iy_lo = y0
	_words = floori(x1 / 64.0) - w0 + 1
	_h = y1 - y0 + 1
	_rows = PackedInt64Array()
	_rows.resize(_words * _h)
	_thick_rows = PackedInt64Array()
	_thick_rows.resize(_words * _h)
	_cnt = PackedInt32Array()
	_cnt.resize(_words * 64 * _h)
	_thick_lin = PackedInt32Array()
	for j: int in range(0, _thick.size(), 2):
		_thick_lin.append(_thick[j + 1] * _words * 64 + _thick[j])


func _mark_range(from: int, to: int) -> void:
	var w: int = _words * 64
	var tc: int = _cfg.thick_count
	for k: int in range(from, to):
		var cx: int = snap_ix[k] - _ix_lo
		var cy: int = snap_iy[k] - _iy_lo
		# The pad disk: one word-spanning bit pattern per row.
		for dy: int in range(-_pad_r, _pad_r + 1):
			var hw: int = _pad_hw[dy + _pad_r]
			var b: int = cx - hw
			var sh: int = b & 63
			var at: int = (cy + dy) * _words + (b >> 6)
			var pat: int = _pad_pat[dy + _pad_r]
			_rows[at] |= pat << sh
			if sh + hw * 2 + 1 > 64:
				_rows[at + 1] |= pat >> (64 - sh)
		# The cells within 200 m count this piece; a cell reaching thick_count is thick.
		var base: int = cy * w + cx
		for j: int in _thick_lin.size():
			var i: int = base + _thick_lin[j]
			var c: int = _cnt[i] + 1
			_cnt[i] = c
			if c == tc:
				@warning_ignore("integer_division")
				var ty: int = i / w
				_thick_rows[ty * _words + ((i - ty * w) >> 6)] |= 1 << ((i - ty * w) & 63)


## Crops the closed grid and hands it to the zone.
func _publish(zone: IceZone) -> void:
	if _words == 0:
		zone.set_grid(0, 0, 0, 0, PackedInt64Array(), PackedInt64Array())
		return
	var closed: PackedInt64Array = _rows
	# thick only counts inside the zone
	var tk := PackedInt64Array()
	tk.resize(closed.size())
	for i: int in closed.size():
		tk[i] = closed[i] & _thick_rows[i]
	var r0: int = -1
	var r1: int = -1
	var w0: int = _words
	var w1: int = -1
	for y: int in _h:
		var any: bool = false
		for wi: int in _words:
			if closed[y * _words + wi] != 0:
				any = true
				w0 = mini(w0, wi)
				w1 = maxi(w1, wi)
		if any:
			if r0 < 0:
				r0 = y
			r1 = y
	if r0 < 0:
		zone.set_grid(0, 0, 0, 0, PackedInt64Array(), PackedInt64Array())
		return
	var cw: int = w1 - w0 + 1
	var ch: int = r1 - r0 + 1
	var out := PackedInt64Array()
	var out_t := PackedInt64Array()
	out.resize(cw * ch)
	out_t.resize(cw * ch)
	for y: int in ch:
		for wi: int in cw:
			out[y * cw + wi] = closed[(r0 + y) * _words + w0 + wi]
			out_t[y * cw + wi] = tk[(r0 + y) * _words + w0 + wi]
	zone.set_grid(_ix_lo + w0 * 64, _iy_lo + r0, cw, ch, out, out_t)


## Square dilation (dilate) or erosion by _close_r cells: along the rows by shifts of the
## words, then down the columns by combining rows. Cells outside the grid count as clear.
func _morph(src: PackedInt64Array, dilate: bool) -> PackedInt64Array:
	var cur: PackedInt64Array = src.duplicate()
	_morph_rows(src, cur, dilate, 0, _h)
	var out: PackedInt64Array = cur.duplicate()
	_morph_cols(cur, out, dilate, 0, _h)
	return out


## One part of the closing (done counts them: the row pass in MORPH_PARTS bands, then the column
## pass in as many); the last one leaves the closed grid in _rows and moves on to the next stage.
@warning_ignore("integer_division")
func _morph_step(dilate: bool) -> void:
	var part: int = done % MORPH_PARTS
	var lo: int = part * _h / MORPH_PARTS
	var hi: int = (part + 1) * _h / MORPH_PARTS
	if done == 0:
		_cur = _rows.duplicate()
	if done < MORPH_PARTS:
		_morph_rows(_rows, _cur, dilate, lo, hi)
	else:
		if done == MORPH_PARTS:
			_out = _cur.duplicate()
		_morph_cols(_cur, _out, dilate, lo, hi)
	done += 1
	if done >= MORPH_PARTS * 2:
		_rows = _out
		_cur = PackedInt64Array()
		_out = PackedInt64Array()
		done = 0
		stage = Stage.ERODE if dilate else Stage.PUBLISH


## The row pass of the closing for rows y_from to y_to: `src` shifted along its rows into `cur`.
func _morph_rows(
	src: PackedInt64Array, cur: PackedInt64Array, dilate: bool, y_from: int, y_to: int
) -> void:
	var wd: int = _words
	for s: int in range(1, _close_r + 1):
		var low: int = (1 << s) - 1  # the s bits a left shift brings in from the word below
		var high: int = 0x7FFFFFFFFFFFFFFF >> (s - 1)  # the 64 - s bits a right shift keeps
		for y: int in range(y_from, y_to):
			var base: int = y * wd
			for wi: int in wd:
				var a: int = src[base + wi]
				var left: int = a << s
				var right: int = (a >> s) & high
				if wi > 0:
					left |= (src[base + wi - 1] >> (64 - s)) & low
				if wi < wd - 1:
					right |= src[base + wi + 1] << (64 - s)
				if dilate:
					cur[base + wi] |= left | right
				else:
					cur[base + wi] &= left & right


## The column pass for rows y_from to y_to: `cur` combined down its columns into `out`.
func _morph_cols(
	cur: PackedInt64Array, out: PackedInt64Array, dilate: bool, y_from: int, y_to: int
) -> void:
	var wd: int = _words
	for y: int in range(y_from, y_to):
		for s: int in range(1, _close_r + 1):
			for yy: int in [y - s, y + s]:
				for wi: int in wd:
					var v: int = cur[yy * wd + wi] if yy >= 0 and yy < _h else 0
					if dilate:
						out[y * wd + wi] |= v
					else:
						out[y * wd + wi] &= v


## The rebuild's state, to be saved exactly. The working grid is not saved: from_dict
## replays the finished chunks from the snapshot. While snapshotting, `pend` holds for each piece
## not yet snapped its index in `pieces` (-1: gone), so a load walks the same pieces.
func to_dict(pieces: Array[IcePiece]) -> Dictionary:
	var pend := PackedInt32Array()
	if active and stage == Stage.SNAP:
		var at: Dictionary = {}
		for i: int in pieces.size():
			at[pieces[i]] = i
		for k: int in range(done, n):
			var p: IcePiece = _list[k]
			pend.append(at.get(p, -1) if p != null and not p.dead else -1)
	return {
		"active": active,
		"stage": int(stage),
		"n": n,
		"done": done,
		"next_s": IceZone.b64(PackedFloat64Array([next_s, credit]).to_byte_array()),
		"ix": IceZone.b64(snap_ix.to_byte_array()),
		"iy": IceZone.b64(snap_iy.to_byte_array()),
		"pend": IceZone.b64(pend.to_byte_array()),
	}


func from_dict(d: Dictionary, pieces: Array[IcePiece]) -> void:
	reset()
	var t: PackedFloat64Array = Marshalls.base64_to_raw(str(d["next_s"])).to_float64_array()
	next_s = t[0]
	credit = t[1]
	active = bool(d["active"])
	stage = int(d["stage"]) as Stage
	n = int(d["n"])
	done = int(d["done"])
	snap_ix = Marshalls.base64_to_raw(str(d["ix"])).to_int32_array()
	snap_iy = Marshalls.base64_to_raw(str(d["iy"])).to_int32_array()
	if active and stage == Stage.SNAP:
		var pend: PackedInt32Array = Marshalls.base64_to_raw(str(d["pend"])).to_int32_array()
		_list.resize(done)
		for i: int in pend.size():
			_list.append(pieces[pend[i]] if pend[i] >= 0 and pend[i] < pieces.size() else null)
	if active and stage != Stage.SNAP:
		_prepare()
		var parts: int = done  # (the closing's parts so far, or the pieces marked so far)
		_mark_range(0, parts if stage == Stage.MARK else snap_ix.size())
		if stage >= Stage.ERODE:
			_rows = _morph(_rows, true)
		if stage >= Stage.PUBLISH:
			_rows = _morph(_rows, false)
		if stage == Stage.DILATE or stage == Stage.ERODE:
			done = 0
			for k: int in mini(parts, MORPH_PARTS * 2 - 1):
				_morph_step(stage == Stage.DILATE)
