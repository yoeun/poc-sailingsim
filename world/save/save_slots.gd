class_name SaveSlots
extends RefCounted
## The save slots (ticket 53, spec section 20 and I25): three manual slots and one autosave in
## user://saves/: <slot>.json (SaveGame's format, written safely: .tmp, then the old file kept
## as .bak) and <slot>.png, a 320 x 200 thumbnail of the 3D view without the HUD. load_dict falls
## back to the .bak when the main file is damaged; info gives what the slot screens show;
## newest() is the main menu's Continue. A .bak is never deleted automatically.

const DIR := "user://saves/"
const SLOTS: Array[StringName] = [&"slot1", &"slot2", &"slot3", &"auto"]
const MANUAL: Array[StringName] = [&"slot1", &"slot2", &"slot3"]
const AUTO: StringName = &"auto"
const THUMB_SIZE := Vector2i(320, 200)
const NEAR_ISLAND_M: float = 3000.0  # "Sailing near X" within this of an island's centre

## The folder in use (tests and quality scenarios point it at a scratch folder).
static var dir: String = DIR


static func path(slot: StringName) -> String:
	return dir + String(slot) + ".json"


static func thumb_path(slot: StringName) -> String:
	return dir + String(slot) + ".png"


## Writes d (SaveGame.capture) to the slot, safely, and its thumbnail when thumb is not null.
static func save(slot: StringName, d: Dictionary, thumb: Image) -> Error:
	var e: Error = SaveGame.write(path(slot), d)
	if e != OK:
		return e
	if thumb != null and not thumb.is_empty():
		var tmp: String = thumb_path(slot) + ".tmp.png"
		if thumb.save_png(tmp) == OK:
			SaveGame.replace_file(tmp, thumb_path(slot))
	return OK


## The slot's save, or its .bak when the main file is missing or damaged (no parse, no
## save_version); {"error": "missing"} for an empty slot, {"error": "damaged"} when both fail,
## {"error": "older" | "newer"} for another build's save.
static func load_dict(slot: StringName) -> Dictionary:
	var p: String = path(slot)
	var d: Dictionary = SaveGame.read(p)
	if not d.has("error"):
		return d
	var e: String = str(d["error"])
	if e == "older" or e == "newer":
		return d
	var b: Dictionary = SaveGame.read(p + ".bak")
	if not b.has("error"):
		return b
	var be: String = str(b["error"])
	if e == "missing" and be == "missing":
		return {"error": "missing"}
	if e == "missing" and (be == "older" or be == "newer"):
		return b
	return {"error": "damaged"}


## What the slot screens show: {"exists", "error" ("" when it loads), "saved_at_unix", "day",
## "time" ("15:40"), "money", "location" (text), "thumb_path" ("" when none)}.
static func info(slot: StringName) -> Dictionary:
	var p: String = path(slot)
	var out: Dictionary = {
		"exists": FileAccess.file_exists(p) or FileAccess.file_exists(p + ".bak"),
		"error": "",
		"saved_at_unix": 0,
		"day": 0,
		"time": "",
		"money": 0.0,
		"location": "",
		"thumb_path": thumb_path(slot) if FileAccess.file_exists(thumb_path(slot)) else "",
	}
	if not out["exists"]:
		out["error"] = "missing"
		return out
	var d: Dictionary = load_dict(slot)
	out["error"] = str(d.get("error", ""))
	if d.has("error"):
		d = _parse(p)  # an older or newer build's file still shows its day and place
		if d.is_empty():
			d = _parse(p + ".bak")
	if d.is_empty():
		return out
	var systems: Dictionary = d.get("systems", {}) if d.get("systems") is Dictionary else {}
	var clock: Dictionary = systems.get("clock", {}) if systems.get("clock") is Dictionary else {}
	var gt: float = float(clock.get("game_time", 0.0))
	out["saved_at_unix"] = int(d.get("saved_at_unix", 0))
	out["day"] = int(gt / 86400.0) + 1
	var minutes: int = int(fmod(gt, 86400.0) / 60.0)
	out["time"] = "%02d:%02d" % [int(minutes / 60.0), minutes % 60]
	var econ: Dictionary = (
		systems.get("economy", {}) if systems.get("economy") is Dictionary else {}
	)
	out["money"] = float(econ.get("money", 0.0))
	var loc: Dictionary = d.get("location", {}) if d.get("location") is Dictionary else {}
	out["location"] = location_text(loc)
	return out


## The slot to Continue from: the loadable save with the latest saved_at_unix; &"" if none.
static func newest() -> StringName:
	var best: StringName = &""
	var best_t: int = -1
	for s: StringName in SLOTS:
		var i: Dictionary = info(s)
		if not bool(i["exists"]) or str(i["error"]) != "":
			continue
		if int(i["saved_at_unix"]) > best_t:
			best_t = int(i["saved_at_unix"])
			best = s
	return best


## True when any slot has a file (loadable or not).
static func any_exists() -> bool:
	for s: StringName in SLOTS:
		if bool(info(s)["exists"]):
			return true
	return false


## Where the boat is, for the slot list: {"kind": "docked" | "moored" | "anchored" | "sailing" |
## "sea", "place": island name or ""}.
static func location_of(world: Node) -> Dictionary:
	if world == null:
		return {"kind": "sea", "place": ""}
	var region: RegionData = world.get("region") as RegionData
	var docking: DockingSequence = world.get("docking") as DockingSequence
	var boat: PlayerBoat = world.call("boat") as PlayerBoat if world.has_method("boat") else null
	var pos: Vector2 = boat.physics.pos if boat != null else Vector2.ZERO
	var kind: String = "sailing"
	var place: String = ""
	if docking != null and docking.state == DockingSequence.State.DOCKED and docking.dock != null:
		kind = "docked"
		place = _island_name(region, docking.dock.island_id)
	elif docking != null and docking.state == DockingSequence.State.MOORED:
		kind = "moored"
	elif boat != null and boat.anchor != null and boat.anchor.state == Anchor.State.SET:
		kind = "anchored"
	if place == "":
		place = _nearest_island(region, pos)
	if place == "" and kind == "sailing":
		kind = "sea"
	return {"kind": kind, "place": place}


## "Docked at Palm Cay", "Anchored off Isla Verde", "Sailing near Mount Ashby", "At sea".
static func location_text(loc: Dictionary) -> String:
	var kind: String = str(loc.get("kind", ""))
	var place: String = str(loc.get("place", ""))
	if kind == "":
		return ""
	var key: String = "LOC_" + kind.to_upper() + ("" if place != "" else "_SEA")
	if kind == "sea":
		key = "LOC_SEA"
	return TranslationServer.translate(key).format({"place": place})


## A 320 x 200 thumbnail of img (cropped to 16:10 from the centre, scaled with filtering).
static func make_thumb(img: Image) -> Image:
	if img == null or img.is_empty():
		return null
	var t: Image = img.duplicate() as Image
	if t.is_compressed():
		t.decompress()
	t.convert(Image.FORMAT_RGB8)
	var want: float = float(THUMB_SIZE.x) / float(THUMB_SIZE.y)
	var w: int = t.get_width()
	var h: int = t.get_height()
	if float(w) / float(h) > want:
		var cw: int = roundi(float(h) * want)
		t = t.get_region(Rect2i(int((w - cw) / 2.0), 0, cw, h))
	elif float(w) / float(h) < want:
		var ch: int = roundi(float(w) / want)
		t = t.get_region(Rect2i(0, int((h - ch) / 2.0), w, ch))
	t.resize(THUMB_SIZE.x, THUMB_SIZE.y, Image.INTERPOLATE_LANCZOS)
	return t


## True when this process renders (thumbnails and the loading background need a frame).
static func can_render() -> bool:
	return DisplayServer.get_name() != "headless"


## The next frame of vp's 3D view with every canvas item (HUD, menus) culled, full size; null
## when nothing renders. A coroutine: await it.
static func grab_view(vp: Viewport) -> Image:
	if vp == null or not can_render():
		return null
	var mask: int = vp.canvas_cull_mask
	vp.canvas_cull_mask = 0
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	vp.canvas_cull_mask = mask
	return img


## The thumbnail of vp's next frame (grab_view, make_thumb). A coroutine: await it.
static func grab_thumbnail(vp: Viewport) -> Image:
	var img: Image = await grab_view(vp)
	return make_thumb(img)


static func _parse(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(p)) != OK:
		return {}
	return json.data if json.data is Dictionary else {}


static func _island_name(region: RegionData, id: StringName) -> String:
	if region == null:
		return ""
	for d: IslandData in region.islands:
		if d.id == id:
			return d.display_name
	return ""


static func _nearest_island(region: RegionData, pos: Vector2) -> String:
	if region == null:
		return ""
	var best: String = ""
	var best_d: float = NEAR_ISLAND_M
	for d: IslandData in region.islands:
		var dist: float = d.position.distance_to(pos)
		if dist < best_d and d.display_name != "":
			best_d = dist
			best = d.display_name
	return best
