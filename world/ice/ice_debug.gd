class_name IceDebug
extends RefCounted
## The ice's debug tooling (#18): the F2 items (DebugMenu.register; the World's field registers
## them and takes them off when it goes) and the F3 line. Debug only: the text is not translated.

const LABEL_CALVE: String = "Ice: calve now"
const LABEL_DENSE: String = "Ice: dense field"
const LABEL_CLEAR: String = "Ice: clear"
const LABEL_EBB: String = "Ice: tide to peak ebb"
const LABELS: Array[String] = [LABEL_CALVE, LABEL_DENSE, LABEL_CLEAR, LABEL_EBB]
const SCAN_S: float = 60.0  # the tide is scanned in steps of this many game seconds ...
const SCAN_MAX_S: float = 14.0 * 3600.0  # ... for this long (more than a tidal cycle)

## The field that registered the items (only it can take them off).
static var _owner: IceField


## Puts the four F2 items on the menu, acting on `field` (it replaces another field's).
static func register(field: IceField) -> void:
	_owner = field
	DebugMenu.register(LABEL_CALVE, func() -> void: field.calve_now(0))
	DebugMenu.register(LABEL_DENSE, field.spawn_field)
	DebugMenu.register(LABEL_CLEAR, field.clear)
	DebugMenu.register(LABEL_EBB, func() -> void: tide_to_peak_ebb())


## Takes the items off when `field` is the one that put them there.
static func unregister(field: IceField) -> void:
	if _owner == null or _owner != field:
		return
	_owner = null
	for l: String in LABELS:
		DebugMenu.unregister(l)


## Skips game time to the next peak of the ebb (Tide.norm_rate at a minimum); the field then
## advances by its jump rule. Returns the game seconds skipped (0 with no tide).
static func tide_to_peak_ebb() -> float:
	var t: float = next_ebb_peak(Clock.game_time)
	var skip: float = t - Clock.game_time
	if skip > 0.0:
		Clock.skip_game_seconds(skip)
	return maxf(skip, 0.0)


## The game time of the next local minimum of Tide.norm_rate after `from` (the strongest ebb of
## the coming cycle); `from` when there is no tide.
static func next_ebb_peak(from: float) -> float:
	if not Tide.has_tide():
		return from
	var t: float = from
	var prev: float = Tide.norm_rate(t)
	var falling: bool = false
	while t < from + SCAN_MAX_S:
		t += SCAN_S
		var v: float = Tide.norm_rate(t)
		if v < prev:
			falling = true
		elif falling and v > prev:
			return t - SCAN_S
		prev = v
	return from


## The F3 line: `ice 212 (41 bergy, 171 growler, 480 brash) · zone 1.9 km² · calve in 14 min ·
## contact 3`, or `ice brash only` while there is no contact ice.
static func status_line(f: IceField) -> String:
	if f == null:
		return ""
	if not f.contact_on:
		return "ice brash only"
	var bergy: int = f.count(IcePiece.Kind.BERGY)
	var growler: int = f.count(IcePiece.Kind.GROWLER)
	var calve_min: float = f.next_calving_s() / 60.0
	return (
		"ice %d (%d bergy, %d growler, %d brash) · zone %.1f km² · calve in %d min · contact %d"
		% [
			bergy + growler,
			bergy,
			growler,
			f.brash.size(),
			f.zone.area_km2(),
			roundi(calve_min) if is_finite(calve_min) else 0,
			f.contact_count(),
		]
	)
