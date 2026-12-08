class_name SimSnapshot
extends RefCounted
## Captures and restores the whole simulation state of a World: Clock, Game seed, Wind, the
## weather (ticket 13), the Waves sea state, and the boat's physics, controls, motor, anchor and autopilot.
## Each system's to_dict() (the save-game view, ticket 25) is stored and restored through
## from_dict(); on top of that every plain script variable is copied ("exact"), so a restored
## run continues bit for bit like the unbroken one (timers, rates and filters that a save file
## does not need are kept too). In memory only: values are not JSON-safe.

const KEEP_TYPES: Array[int] = [
	TYPE_BOOL,
	TYPE_INT,
	TYPE_FLOAT,
	TYPE_STRING,
	TYPE_STRING_NAME,
	TYPE_VECTOR2,
	TYPE_VECTOR3,
	TYPE_VECTOR4,
	TYPE_PACKED_FLOAT32_ARRAY,
	TYPE_PACKED_FLOAT64_ARRAY,
	TYPE_PACKED_INT32_ARRAY,
	TYPE_PACKED_VECTOR2_ARRAY,
	TYPE_ARRAY,
	TYPE_DICTIONARY,
]


static func capture(world: Node) -> Dictionary:
	var boat: PlayerBoat = world.call("boat")
	var region: RegionData = world.get("region") as RegionData
	return {
		"region": String(region.id) if region != null else "",  # ticket 44
		"seed": Game.seed_text,
		"clock": Clock.to_dict(),
		"wind": Wind.main.to_dict(),
		"weather": Weather.main.to_dict() if Weather.main != null else {},
		"squalls": Squalls.main.to_dict() if Squalls.main != null else {},
		"waves":
		{
			"time": Waves.time,
			"sea_dir": Waves.sea_dir,
			"sea_scale": Waves.sea_scale,
			"wave_phase": Waves.wave_phase.duplicate(),
		},
		"physics": boat.physics.to_dict(),
		"controls": boat.controls.to_dict(),
		"motor": boat.motor.to_dict(),
		"anchor": boat.anchor.to_dict(),
		"autopilot": boat.autopilot.to_dict(),
		"exact": _systems(world).map(func(o: Object) -> Dictionary: return _vars(o)),
	}


## Ticket 44: the region file a World must load (World.region_path) before restore(d): the
## snapshot's region (RegionIndex.path_for), or "" for open water.
static func region_path(d: Dictionary) -> String:
	var id: String = str(d.get("region", ""))
	return RegionIndex.path_for(StringName(id)) if id != "" else ""


static func restore(world: Node, d: Dictionary) -> void:
	var boat: PlayerBoat = world.call("boat")
	if str(d.get("seed", Game.seed_text)) != Game.seed_text:
		Game.set_seed(str(d["seed"]))
	Clock.from_dict(d.get("clock", {}))
	Wind.main.from_dict(d.get("wind", {}))
	if Weather.main != null and not (d.get("weather", {}) as Dictionary).is_empty():
		Weather.main.from_dict(d["weather"])
	if Squalls.main != null and not (d.get("squalls", {}) as Dictionary).is_empty():
		Squalls.main.from_dict(d["squalls"])
	var w: Dictionary = d.get("waves", {})
	Waves.time = float(w.get("time", Clock.sim_time))
	Waves.sea_dir = w.get("sea_dir", Waves.sea_dir)
	Waves.sea_scale = float(w.get("sea_scale", Waves.sea_scale))
	Waves.wave_phase = PackedFloat64Array(w.get("wave_phase", PackedFloat64Array()))
	boat.physics.from_dict(d.get("physics", {}))
	boat.controls.from_dict(d.get("controls", {}))
	boat.motor.from_dict(d.get("motor", {}))
	boat.anchor.from_dict(d.get("anchor", {}))
	boat.autopilot.from_dict(d.get("autopilot", {}))
	var exact: Array = d.get("exact", [])
	var systems: Array[Object] = _systems(world)
	if exact.size() == systems.size():
		for i in systems.size():
			_set_vars(systems[i], exact[i])
	boat.snap_visual()


## Every object whose script variables make up the simulation state, in a fixed order.
static func _systems(world: Node) -> Array[Object]:
	var boat: PlayerBoat = world.call("boat")
	var out: Array[Object] = [
		Clock,
		Wind.main,
		boat.physics,
		boat.controls,
		boat.motor,
		boat.anchor,
		boat.autopilot,
	]
	var g: Object = world.get("grounding")
	if g != null:
		out.append(g)
	var wx: Object = world.get("weather")
	if wx != null:
		out.append(wx)
	var sq: Object = world.get("squalls")
	if sq != null:
		out.append(sq)
	return out


## The object's script variables whose values are plain data (no objects or callables).
static func _vars(o: Object) -> Dictionary:
	var out: Dictionary = {}
	for p: Dictionary in o.get_property_list():
		if not (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var name: String = p["name"]
		var value: Variant = o.get(name)
		if not KEEP_TYPES.has(typeof(value)) or not _plain(value):
			continue
		if value is Array or value is Dictionary:
			value = value.duplicate(true)
		out[name] = value
	return out


static func _set_vars(o: Object, vars: Dictionary) -> void:
	for name: String in vars:
		var value: Variant = vars[name]
		if value is Array or value is Dictionary:
			value = value.duplicate(true)
		o.set(name, value)


## False when an Array or Dictionary holds objects or callables (not part of the state).
static func _plain(value: Variant) -> bool:
	if value is Array:
		if value.is_typed() and not KEEP_TYPES.has(value.get_typed_builtin()):
			return false
		for e: Variant in value:
			if not KEEP_TYPES.has(typeof(e)) or not _plain(e):
				return false
	elif value is Dictionary:
		for k: Variant in value:
			if not _plain(k) or not _plain(value[k]):
				return false
	return KEEP_TYPES.has(typeof(value))
