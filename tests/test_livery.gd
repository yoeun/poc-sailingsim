extends GutTest
## Issue #111: the boat livery. The palette and its presets, names, the default livery, every
## preset applied to the player's boat (hull regions, sails, cover and the name on the transom;
## nav lights untouched), and a save round trip that keeps the livery.

const WORLD_SCENE: String = "res://world/world.tscn"
const TMP_DIR: String = "user://test_livery/"

var _clock: Dictionary


func before_each() -> void:
	_clock = Clock.to_dict()
	Game.pending_load = {}


func after_each() -> void:
	Clock.from_dict(_clock)
	Game.pending_load = {}


func test_palette_slots() -> void:
	var pal: LiveryPalette = LiveryPalette.main()
	assert_eq(
		pal.hull_ids,
		(
			[
				&"white",
				&"cream",
				&"navy",
				&"dark_green",
				&"red",
				&"light_blue",
				&"black",
				&"grey",
			]
			as Array[StringName]
		)
	)
	assert_eq(pal.sail_cloth_ids, [&"white", &"cream", &"tan_bark", &"grey"] as Array[StringName])
	assert_eq(pal.sail_cover_ids, [&"navy", &"green", &"red", &"tan", &"grey"] as Array[StringName])
	for id: StringName in pal.stripe_ids():
		var key: String = "LIVERY_COLOR_" + String(id).to_upper()
		assert_ne(tr(key), key, "text key " + key)
	assert_gte(pal.presets.size(), 4)
	for l: Livery in pal.presets:
		assert_true(pal.id_of(l.hull) in pal.hull_ids, "hull of " + l.resource_name)
		assert_true(pal.id_of(l.sail_cloth) in pal.sail_cloth_ids, "cloth of " + l.resource_name)
		assert_true(pal.id_of(l.sail_cover) in pal.sail_cover_ids, "cover of " + l.resource_name)
		for c: Color in [l.boot_stripe, l.sheer_stripe, l.cove_line, l.name_color]:
			assert_ne(pal.id_of(c), &"", "stripe colour of " + l.resource_name)
		assert_eq(l.name, "", "a preset keeps the boat's name")


func test_names() -> void:
	assert_eq(Livery.clean_name("Calder Wind"), "Calder Wind")
	assert_eq(Livery.clean_name("  Sea<>Spray!! "), "SeaSpray")
	assert_eq(Livery.clean_name("Jean-Luc's  2"), "Jean-Luc's 2")
	assert_eq(Livery.clean_name("Ørnen"), "Ørnen")
	assert_eq(Livery.clean_name("A very long boat name indeed"), "A very long boat")
	assert_eq(Livery.clean_name("A very long boat name").length(), Livery.NAME_MAX)
	assert_true(Livery.is_valid_name("Calder Wind"))
	assert_false(Livery.is_valid_name("Bad_name"))
	assert_false(Livery.is_valid_name(""))


func test_default_livery() -> void:
	var t: BoatType = BoatTypes.default_type()
	var l: Livery = Livery.for_type(t)
	var pal: LiveryPalette = LiveryPalette.main()
	assert_eq(l.name, "Calder Wind")
	assert_eq(pal.id_of(l.hull), &"white")
	assert_eq(pal.id_of(l.boot_stripe), &"navy")
	assert_eq(pal.id_of(l.sheer_stripe), &"navy")
	assert_eq(pal.id_of(l.sail_cloth), &"white")
	assert_eq(pal.id_of(l.sail_cover), &"navy")
	assert_ne(l, t.default_livery, "a copy, not the type's own")
	assert_true(l.equals(pal.preset(0, "Calder Wind")), "preset 0 is the default")


func test_dict_round_trip() -> void:
	var l: Livery = LiveryPalette.main().preset(2, "Marlin Bay")
	var back: Livery = Livery.from_dict(
		JSON.parse_string(JSON.stringify(l.to_dict(), "", false, true)), BoatTypes.default_type()
	)
	assert_true(back.equals(l))
	var partial: Livery = Livery.from_dict(
		{"name": "X<>Y", "hull": "bad"}, BoatTypes.default_type()
	)
	assert_eq(partial.name, "XY")
	assert_eq(partial.hull, Livery.for_type(BoatTypes.default_type()).hull)


## The display build: one surface per region, the name on the transom facing aft.
func test_hull_regions_and_name() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	var parts: Dictionary = HullMesh.build(root, BoatTypes.default_type())
	var hull: MeshInstance3D = parts["hull"]
	assert_eq(hull.mesh.get_surface_count(), HullMesh.REGION_COUNT)
	for r in HullMesh.REGION_COUNT:
		assert_gt(hull.mesh.surface_get_array_len(r), 0, "region %d has triangles" % r)
	var label := hull.get_node(^"BoatName") as Label3D
	assert_eq(label.text, "Calder Wind")
	assert_true(label.shaded, "lit like the hull (night)")
	var t: BoatType = BoatTypes.default_type()
	assert_almost_eq(label.position.z, t.transom_z(), 0.2, "on the transom")
	assert_between(label.position.y, 0.3, t.stations[t.stations.size() - 1].z)
	assert_gt(label.basis.z.z, 0.95, "faces aft")
	assert_gt(label.basis.x.x, 0.99, "reads left to right from astern")
	# A long name is shrunk to the transom.
	var long_l: Livery = Livery.for_type(t).with_name("WWWWWWWWWWWWWWWW")
	HullMesh.paint(hull, long_l)
	var w: float = (
		label.font.get_string_size(long_l.name, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x
		* label.pixel_size
	)
	assert_lte(w, float(label.get_meta(&"max_w")) + 1e-4)


func test_apply_each_preset() -> void:
	var w: Node = _world()
	var boat: PlayerBoat = w.call("boat")
	assert_eq(boat.livery.name, "Calder Wind", "the type's default")
	var hull := boat.get_node(^"Hull") as MeshInstance3D
	var rig := boat.get_node(^"SailRig") as SailRig
	var lamp_colors: Array[Color] = _lamp_colors(boat)
	var pal: LiveryPalette = LiveryPalette.main()
	for i: int in pal.presets.size():
		var l: Livery = pal.preset(i, "Boat %d" % i)
		boat.apply_livery(l)
		SimRunner.new(w).run_for(0.5)
		assert_eq(_albedo(hull, HullMesh.TOPSIDES_R), l.hull)
		assert_eq(_albedo(hull, HullMesh.SHEER_R), l.sheer_stripe)
		assert_eq(_albedo(hull, HullMesh.COVE_R), l.cove_line)
		assert_eq(_albedo(hull, HullMesh.BOOT_R), l.boot_stripe)
		assert_eq(rig.cloth, l.sail_cloth)
		assert_eq(rig.cover, l.sail_cover)
		assert_eq(rig.bundle_color(0.0), l.sail_cover, "the stowed main wears the cover")
		var label := hull.get_node(^"BoatName") as Label3D
		assert_eq(label.text, "Boat %d" % i)
		assert_eq(label.modulate, l.name_color)
		assert_eq(_lamp_colors(boat), lamp_colors, "nav lights never tinted")
		assert_true(boat.livery.equals(l))
	boat.apply_livery(null)
	assert_true(boat.livery.equals(Livery.for_type(boat.boat_type)), "null = the default")
	assert_false(is_nan(boat.physics.pos.x))


func test_setup_livery_and_save_round_trip() -> void:
	var l: Livery = LiveryPalette.main().preset(1, "Red Fox")
	var w: Node = _world(l)
	var boat: PlayerBoat = w.call("boat")
	assert_true(boat.livery.equals(l), "setup's livery is painted")
	var d: Dictionary = SaveGame.capture(w)
	assert_eq(int(d["save_version"]), SaveGame.SAVE_VERSION)
	var path: String = TMP_DIR + "livery.json"
	assert_eq(SaveGame.write(path, d), OK)
	var back: Dictionary = SaveGame.read(path)
	assert_false(back.has("error"))
	var w2: Node = _world(null, back)
	var boat2: PlayerBoat = w2.call("boat")
	assert_true(boat2.livery.equals(l), "the loaded boat has the saved livery")
	assert_eq((boat2.get_node(^"Hull/BoatName") as Label3D).text, "Red Fox")
	# A save without a livery keeps the type's default.
	var old: Dictionary = back.duplicate(true)
	old.erase("livery")
	var w3: Node = _world(null, old)
	assert_eq((w3.call("boat") as PlayerBoat).livery.name, "Calder Wind")


## Saves made before the livery (version 2: the committed fixtures, Yoeun's saves) are upgraded
## on read and load with the type's default livery.
func test_v2_saves_load_with_the_default_livery() -> void:
	for f: String in ["v2_docked.json", "v2_sailing.json"]:
		var raw: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://tests/fixtures/saves/" + f)
		)
		assert_eq(int(raw["save_version"]), 2, f + " is a version 2 file")
		assert_false(raw.has("livery"))
		var d: Dictionary = SaveGame.read("res://tests/fixtures/saves/" + f)
		assert_false(d.has("error"), f + " reads")
		assert_eq(int(d["save_version"]), SaveGame.SAVE_VERSION)
	var v1: Dictionary = {"save_version": 1, "systems": {}}
	assert_eq(SaveGame.check_version(SaveGame.migrate(v1)), "older")
	var w: Node = _world(null, SaveGame.read("res://tests/fixtures/saves/v2_sailing.json"))
	assert_eq((w.call("boat") as PlayerBoat).livery.name, "Calder Wind")


func _world(l: Livery = null, save: Dictionary = {}) -> Node:
	Game.pending_load = save
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", SaveGame.region_path(save))
	(w.get_node(^"PlayerBoat") as PlayerBoat).setup(BoatTypes.default_type(), l)
	add_child_autofree(w)
	w.set_physics_process(false)
	Game.pending_load = {}
	return w


static func _albedo(hull: MeshInstance3D, r: int) -> Color:
	return (hull.mesh.surface_get_material(r) as StandardMaterial3D).albedo_color


static func _lamp_colors(boat: PlayerBoat) -> Array[Color]:
	var out: Array[Color] = []
	for n: Node in boat.nav_lights.find_children("*", "", true, false):
		if n is NavLight:
			out.append((n as NavLight).color)
	return out
