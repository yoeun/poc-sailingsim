class_name MarkInfo
extends RefCounted
## What a mark is and what it means (#67), for the full chart's info panel when the cursor
## is snapped to a mark: "Red nun 2 · Fl R 4s: flashes red every 4 seconds · Keep to starboard
## when returning from sea"; "Lighthouse · Fl W 10s · range 12 nm".

const SEP: String = " · "
const MARKS_CONFIG: String = "res://data/marks_config.tres"


## The loaded region's mark with this id (or, for a hand-listed mark without one, this label).
static func find(id: StringName) -> MarkData:
	var r: RegionData = Seabed.region
	if r == null:
		return null
	for m: MarkData in r.marks:
		if m.id == id or (m.id == &"" and StringName(m.label) == id):
			return m
	return null


## [name, light, meaning]: the name ("Red nun 2"), the light characteristic in words (when lit),
## and what the mark tells the sailor (lateral, safe water, isolated danger, day beacon) or the
## lighthouse's range.
static func parts(m: MarkData) -> Array[String]:
	var out: Array[String] = [NavUtil.mark_name(m.kind, m.label)]
	if m.kind == MarkData.Kind.LIGHTHOUSE:
		if m.light != "":
			out.append(m.light)
		out.append(_tr("MARK_INFO_RANGE") % _num(_lighthouse_range_nm()))
		return out
	if m.light != "":
		out.append("%s: %s" % [m.light, light_words(m.light)])
	var key: String = ""
	match m.kind:
		MarkData.Kind.RED_NUN:
			key = "MARK_INFO_RED"
		MarkData.Kind.GREEN_CAN:
			key = "MARK_INFO_GREEN"
		MarkData.Kind.SAFE_WATER:
			key = "MARK_INFO_SAFE_WATER"
		MarkData.Kind.ISOLATED_DANGER:
			key = "MARK_INFO_ISOLATED_DANGER"
		MarkData.Kind.DAY_BEACON:
			key = "MARK_INFO_DAY_BEACON"
		MarkData.Kind.SPECIAL:
			key = "MARK_WEATHER_BUOY" if String(m.id).contains("weather_buoy") else ""
	if key != "":
		out.append(_tr(key))
	return out


static func text(m: MarkData) -> String:
	return SEP.join(parts(m))


## "flashes red every 4 seconds", "two white flashes every 5 seconds", "Morse A (short, long)
## in white every 8 seconds", "fixed red", "quick flashing green".
static func light_words(light: String) -> String:
	var words: PackedStringArray = light.strip_edges().split(" ", false)
	if words.is_empty():
		return ""
	var col: String = "W"
	var period: String = ""
	for i: int in range(1, words.size()):
		var w: String = words[i]
		if LightChar.COLORS.has(w):
			col = w
		elif w.ends_with("s") and w.trim_suffix("s").is_valid_float():
			period = _num(float(w.trim_suffix("s")))
	var c: String = _tr("LIGHT_COLOR_" + col)
	match words[0]:
		"Fl":
			return _tr("LIGHT_FL") % [c, period]
		"Fl(2)":
			return _tr("LIGHT_FL2") % [c, period]
		"Fl(5)":
			return _tr("LIGHT_FL5") % [c, period]
		"Mo(A)":
			return _tr("LIGHT_MO_A") % [c, period]
		"Q":
			return _tr("LIGHT_Q") % c
	return _tr("LIGHT_F") % c


## The lines wrapped to width px in font f at size px.
static func wrap(lines: Array[String], f: Font, px: int, width: float) -> Array[String]:
	var out: Array[String] = []
	for line: String in lines:
		var cur: String = ""
		for w: String in line.split(" ", false):
			var t: String = w if cur == "" else cur + " " + w
			if cur != "" and f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
				out.append(cur)
				cur = w
			else:
				cur = t
		if cur != "":
			out.append(cur)
	return out


static func _lighthouse_range_nm() -> float:
	var cfg := load(MARKS_CONFIG) as MarksConfig
	return cfg.lighthouse_range_nm if cfg != null else 12.0


## 4.0 -> "4", 2.5 -> "2.5".
static func _num(x: float) -> String:
	return str(int(x)) if is_equal_approx(x, roundf(x)) else str(snappedf(x, 0.1))


static func _tr(key: String) -> String:
	return TranslationServer.translate(key)
