class_name IceRoom
extends RefCounted
## Room for a live calving's pieces (#18), made over many inner steps. A calving at the cap needs
## the pieces that _trim would drop for it gone first: the smallest growlers, else the smallest
## bergy bits, the earlier in the list first among equals, and the oldest brash. Finding them is a
## walk over all 300 pieces and removing them costs as much again, about 0.2 ms in all, which no
## one step (nor 16 of them) can carry. So the walk takes SCAN_PER_STEP pieces a step over a copy of
## the list made at the start, then one victim goes every CUT_EVERY steps. The choice is the one
## _trim_to makes in a single pass, and nothing here draws a number. The births wait while the walk
## runs and while the list is full (IceBirths.step). A save holds the work as it stands (to_text),
## so saving changes nothing and a load carries on exactly.

const SCAN_PER_STEP: int = 8
const CUT_EVERY: int = 2

var active: bool = false
var _scanning: bool = false
var _over: int = 0
var _max_b: int = 0
var _snap: Array[IcePiece] = []
var _pos: int = 0
var _worst: Array[IcePiece] = []  # worst first
var _cut_kind: int = -1  # once _over are found: the least bad of them
var _cut_diam: float = 0.0
var _next: int = 0
var _wait: int = 0


func reset() -> void:
	active = false
	_scanning = false
	_snap = []
	_worst = []
	_pos = 0
	_next = 0
	_wait = 0
	_cut_kind = -1
	_cut_diam = 0.0


## True while births must wait: the walk is on, or the list is still full.
func blocks(f: IceField) -> bool:
	return active and (_scanning or f.pieces.size() >= f.config.max_pieces)


## Room for `n` more contact pieces and `n_brash` more brash (a calving bigger than the cap, only
## in a test's tiny cap, makes none: its births are trimmed as they come).
func start(f: IceField, n: int, n_brash: int) -> void:
	finish_now(f)
	var cfg: IceConfig = f.config
	var max_p: int = cfg.max_pieces - n if n < cfg.max_pieces else f.pieces.size()
	_max_b = cfg.max_brash - n_brash if n_brash < cfg.max_brash else f.brash.size()
	_over = f.pieces.size() - maxi(max_p, 0)
	if _over <= 0:
		_cut_brash(f)
		return
	active = true
	_scanning = true
	_snap = f.pieces.duplicate()
	_pos = 0
	_worst = []
	_cut_kind = -1
	_cut_diam = 0.0
	_next = 0
	_wait = 0


## One inner step of the work.
func step(f: IceField) -> void:
	if not active:
		return
	if _scanning:
		var hi: int = mini(_pos + SCAN_PER_STEP, _snap.size())
		for i: int in range(_pos, hi):
			_consider(_snap[i])
		_pos = hi
		if _pos >= _snap.size():
			_scanning = false
			_snap = []
			_cut_brash(f)
		return
	_wait += 1
	if _wait >= CUT_EVERY:
		_wait = 0
		_cut_one(f)
	if _next >= _worst.size():
		reset()


## All of it now (a flush, a save, a second calving).
func finish_now(f: IceField) -> void:
	if not active:
		return
	while _scanning:
		_wait = 0
		step(f)
	while _next < _worst.size():
		_cut_one(f)
	reset()


func _consider(p: IcePiece) -> void:
	if p == null or p.dead or p.kind < _cut_kind or (p.kind == _cut_kind and p.diam_m >= _cut_diam):
		return
	var at: int = _worst.size()
	while at > 0:
		var w: IcePiece = _worst[at - 1]
		if p.kind > w.kind or (p.kind == w.kind and p.diam_m < w.diam_m):
			at -= 1
		else:
			break
	if at < _over:
		_worst.insert(at, p)
		if _worst.size() > _over:
			_worst.resize(_over)
		if _worst.size() == _over:
			var last: IcePiece = _worst[_over - 1]
			_cut_kind = last.kind
			_cut_diam = last.diam_m


func _cut_one(f: IceField) -> void:
	var p: IcePiece = _worst[_next]
	_next += 1
	if not p.dead:
		f._remove(p)


## The oldest brash goes (it is the head of the list).
func _cut_brash(f: IceField) -> void:
	if f.brash.size() > _max_b:
		var cut: int = f.brash.size() - maxi(_max_b, 0)
		for i: int in cut:
			f.brash[i].dead = true
		f.brash = f.brash.slice(cut)


## The room's state as text ("" when none is being made): the numbers as doubles in base64, the
## copy of the list and the victims as indices into `pieces` (a piece that has gone is -1; a victim
## that has gone keeps its kind and size, which the walk still compares against).
func to_text(pieces: Array[IcePiece]) -> String:
	if not active:
		return ""
	var at: Dictionary = {}
	for i: int in pieces.size():
		at[pieces[i]] = i
	var a := PackedFloat64Array(
		[
			1.0 if _scanning else 0.0,
			float(_over),
			float(_max_b),
			float(_pos),
			float(_next),
			float(_wait),
			float(_cut_kind),
			_cut_diam,
			float(_snap.size())
		]
	)
	for p: IcePiece in _snap:
		a.append(float(at.get(p, -1)) if p != null else -1.0)
	a.append(float(_worst.size()))
	for p: IcePiece in _worst:
		a.append(float(at.get(p, -1)))
		a.append(float(p.kind))
		a.append(p.diam_m)
	return Marshalls.raw_to_base64(a.to_byte_array())


## Puts back what to_text saved; `pieces` must already be unpacked.
func from_text(text: String, pieces: Array[IcePiece]) -> void:
	reset()
	if text.is_empty():
		return
	var a: PackedFloat64Array = Marshalls.base64_to_raw(text).to_float64_array()
	active = true
	_scanning = a[0] > 0.5
	_over = int(a[1])
	_max_b = int(a[2])
	_pos = int(a[3])
	_next = int(a[4])
	_wait = int(a[5])
	_cut_kind = int(a[6])
	_cut_diam = a[7]
	var n: int = int(a[8])
	var o: int = 9
	for k: int in n:
		var i: int = int(a[o + k])
		_snap.append(pieces[i] if i >= 0 and i < pieces.size() else null)
	o += n
	var w: int = int(a[o])
	o += 1
	for k: int in w:
		var i: int = int(a[o + k * 3])
		if i >= 0 and i < pieces.size():
			_worst.append(pieces[i])
		else:
			var gone := IcePiece.new()  # (a stand-in: it is only ever compared with, then skipped)
			gone.kind = int(a[o + k * 3 + 1]) as IcePiece.Kind
			gone.diam_m = a[o + k * 3 + 2]
			gone.dead = true
			_worst.append(gone)
