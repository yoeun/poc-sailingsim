class_name LightChar
extends RefCounted
## Light characteristics of navigation marks (#91): "Fl R 4s", "Fl(2) W 5s", "Mo(A) W 8s",
## "F R", "Q G". Timing is in real sim seconds (Clock.sim_time), so a flash lasts what it says.
## Fl: one 0.5 s flash every P s (a lighthouse's Fl W 10s or longer: a 1.0 s flash). Fl(2): two
## 0.5 s flashes 1.0 s apart (Fl(3) to Fl(5) likewise, #17). Mo(A): Morse A, short 0.5 s,
## gap 0.5 s, long 1.5 s. F: fixed. Q: 0.5 s on, 0.5 s off.

const FLASH_S: float = 0.5
const LONG_FLASH_S: float = 1.0  # Fl with a period of LONG_FLASH_FROM_S or more (lighthouses)
const LONG_FLASH_FROM_S: float = 10.0
const GROUP_GAP_S: float = 1.0  # Fl(2): dark between the two flashes
const MORSE_SHORT_S: float = 0.5
const MORSE_GAP_S: float = 0.5
const MORSE_LONG_S: float = 1.5
const QUICK_S: float = 0.5
const DEFAULT_PERIOD_S: float = 4.0
const COLORS: Dictionary = {
	"W": Color("#fff6d8"),
	"R": Color("#ff3a2a"),
	"G": Color("#3aff5a"),
	"Y": Color("#ffd23a"),
}

static var _cache: Dictionary = {}  # text -> parsed Dictionary


## { "color": Color, "period": float, "pattern": PackedFloat32Array (on, off, on, off… s),
## "fixed": bool }. An empty or unknown text gives a fixed white light.
static func parse(text: String) -> Dictionary:
	if _cache.has(text):
		return _cache[text]
	var words: PackedStringArray = text.strip_edges().split(" ", false)
	var code: String = words[0] if words.size() > 0 else "F"
	var color: Color = COLORS["W"]
	var period: float = DEFAULT_PERIOD_S
	for i: int in range(1, words.size()):
		var w: String = words[i]
		if COLORS.has(w):
			color = COLORS[w]
		elif w.ends_with("s") and w.trim_suffix("s").is_valid_float():
			period = float(w.trim_suffix("s"))
	var pattern := PackedFloat32Array()
	var fixed: bool = false
	match code:
		"Fl":
			var f: float = LONG_FLASH_S if period >= LONG_FLASH_FROM_S else FLASH_S
			pattern = PackedFloat32Array([f, period - f])
		"Fl(2)", "Fl(3)", "Fl(4)", "Fl(5)":
			pattern = group_pattern(int(code.substr(3, 1)), period)
		"Mo(A)":
			pattern = PackedFloat32Array(
				[
					MORSE_SHORT_S,
					MORSE_GAP_S,
					MORSE_LONG_S,
					period - MORSE_SHORT_S - MORSE_GAP_S - MORSE_LONG_S
				]
			)
		"Q":
			period = QUICK_S * 2.0
			pattern = PackedFloat32Array([QUICK_S, QUICK_S])
		_:
			fixed = true
			period = 0.0
	var out: Dictionary = {"color": color, "period": period, "pattern": pattern, "fixed": fixed}
	_cache[text] = out
	return out


## Fl(n): n 0.5 s flashes GROUP_GAP_S apart, then dark to the end of the period (#17's
## weather buoy: Fl(5) Y 20s).
static func group_pattern(n: int, period: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i: int in n:
		out.append(FLASH_S)
		out.append(GROUP_GAP_S if i < n - 1 else period - n * FLASH_S - (n - 1) * GROUP_GAP_S)
	return out


## Is the light on at sim time t (no phase offset)?
static func is_on(text: String, t: float) -> bool:
	return is_on_parsed(parse(text), t)


static func is_on_parsed(ch: Dictionary, t: float) -> bool:
	return level_parsed(ch, t, 0.0) > 0.5


## 0..1: the lamp's brightness at t. fade_s > 0 ramps each flash in and out over fade_s (the
## "reduced flashes" accessibility setting); 0 switches hard.
static func level_parsed(ch: Dictionary, t: float, fade_s: float) -> float:
	if ch["fixed"]:
		return 1.0
	var period: float = ch["period"]
	var pattern: PackedFloat32Array = ch["pattern"]
	if period <= 0.0 or pattern.is_empty():
		return 1.0
	var x: float = fposmod(t, period)
	var start: float = 0.0
	for i: int in pattern.size():
		var dur: float = pattern[i]
		if i % 2 == 0 and x >= start - fade_s and x < start + dur + fade_s:
			if fade_s <= 0.0:
				return 1.0 if x < start + dur else 0.0
			var up: float = clampf((x - start + fade_s) / (2.0 * fade_s), 0.0, 1.0)
			var down: float = clampf((start + dur + fade_s - x) / (2.0 * fade_s), 0.0, 1.0)
			return minf(up, down)
		start += dur
	if fade_s > 0.0 and x > period - fade_s:  # the first flash fading in before the wrap
		return clampf((x - period + fade_s) / (2.0 * fade_s), 0.0, 1.0)
	return 0.0


static func color_of(text: String) -> Color:
	return parse(text)["color"]


static func period_of(text: String) -> float:
	return parse(text)["period"]
