class_name QuizImage
extends RefCounted
## Builds the 480 x 270 picture for a quiz question (ticket 63):
## - boat_part: the display boat (PartTags.build_boat, the menu stage's model) in its own small
##   world, the camera framed on the part, the part glowing gold (PartTags.highlight);
## - chart: a live ChartView centred on a chart spot (data/quiz/chart_spots.tres), the spot's
##   mark ringed in gold;
## - mark / day_shape: a mark kind of ticket 66 (Mark) on calm water from a 3/4 view by day; a
##   "_night" arg shows it at night with its light on (mid-flash); day shapes hang in the
##   rigging of a plain boat;
## - lights: the baked night-lights PNG (tools/quiz/render_lights.tscn);
## - knot: the drawn knot SVG.

const SIZE := Vector2i(480, 270)
const LIGHTS_DIR: String = "res://assets/quiz/lights/"
const KNOTS_DIR: String = "res://assets/quiz/knots/"
const SPOTS_PATH: String = "res://data/quiz/chart_spots.tres"
const STUDIO := Color("#5d7282")
const STUDIO_FLOOR := Color("#4a5d6b")
const DAY_SKY := Color("#9cc4de")
const NIGHT_SKY := Color("#070b14")
const WATER := Color("#2f6f8f")
const NIGHT_WATER := Color("#03070c")
const FOV: float = 40.0
const MARK_DIST_M: float = 13.0
const RING := Color("#e2b33c")
## mark arg -> [MarkData.Kind, light characteristic]
const MARKS: Dictionary = {
	&"red_nun": [MarkData.Kind.RED_NUN, "Fl R 4s"],
	&"green_can": [MarkData.Kind.GREEN_CAN, "Fl G 4s"],
	&"safe_water": [MarkData.Kind.SAFE_WATER, "Mo(A) W 8s"],
	&"isolated_danger": [MarkData.Kind.ISOLATED_DANGER, "Fl(2) W 5s"],
	&"day_beacon": [MarkData.Kind.DAY_BEACON, ""],
	&"lighthouse": [MarkData.Kind.LIGHTHOUSE, "Fl W 10s"],
}
## day shape arg -> shapes top to bottom (&"ball", &"diamond", &"cone_up", &"cone_down")
const DAY_SHAPES: Dictionary = {
	&"ball": [&"ball"],
	&"two_balls": [&"ball", &"ball"],
	&"ball_diamond_ball": [&"ball", &"diamond", &"ball"],
	&"two_cones": [&"cone_down", &"cone_up"],
	&"cone_down": [&"cone_down"],
	&"diamond": [&"diamond"],
}
const LIGHTS: Array[StringName] = [
	&"power_ahead",
	&"power_starboard",
	&"power_port",
	&"power_astern",
	&"power_long_ahead",
	&"sail_ahead",
	&"sail_starboard",
	&"sail_astern",
	&"sail_tricolour",
	&"anchored",
	&"towing_astern",
	&"trawling_ahead",
	&"nuc",
	&"ram",
]
const KNOTS: Array[StringName] = [
	&"bowline",
	&"cleat_hitch",
	&"clove_hitch",
	&"figure_eight",
	&"reef_knot",
	&"round_turn",
	&"sheet_bend",
	&"rolling_hitch",
]


## The picture for q (null when it has none or its arg is unknown).
static func make(q: QuizQuestion, ctx: Dictionary = {}) -> Control:
	if q == null:
		return null
	match q.image_kind:
		&"boat_part":
			return boat_part(q.image_arg)
		&"chart":
			return chart(q.image_arg, ctx)
		&"mark":
			return mark(q.image_arg)
		&"day_shape":
			return day_shape(q.image_arg)
		&"lights":
			return texture(lights_path(q.image_arg))
		&"knot":
			return texture(knot_path(q.image_arg))
	return null


static func lights_path(arg: StringName) -> String:
	return LIGHTS_DIR + String(arg) + ".png"


static func knot_path(arg: StringName) -> String:
	return KNOTS_DIR + String(arg) + ".svg"


## Whether the picture for (kind, arg) can be built.
static func has_image(kind: StringName, arg: StringName) -> bool:
	match kind:
		&"":
			return true
		&"boat_part":
			return PartTags.has(arg)
		&"chart":
			return spot(arg) != null
		&"mark":
			return MARKS.has(StringName(String(arg).trim_suffix("_night")))
		&"day_shape":
			return DAY_SHAPES.has(arg)
		&"lights":
			return ResourceLoader.exists(lights_path(arg))
		&"knot":
			return ResourceLoader.exists(knot_path(arg))
	return false


static func texture(path: String) -> Control:
	if not ResourceLoader.exists(path):
		return null
	var r := TextureRect.new()
	r.name = "QuizPicture"
	r.texture = load(path) as Texture2D
	r.custom_minimum_size = Vector2(SIZE)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return r


# --- live 3D pictures ---


## A 480 x 270 SubViewport with its own 3D world: [container, viewport].
static func viewport(bg: Color) -> Array:
	var c := SubViewportContainer.new()
	c.name = "QuizPicture"
	c.stretch = true
	c.custom_minimum_size = Vector2(SIZE)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.name = "View"
	vp.size = SIZE
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	c.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = bg
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.8, 0.85)
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	vp.add_child(env)
	return [c, vp]


static func _camera(vp: SubViewport, eye: Vector3, look: Vector3) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = FOV
	cam.near = 0.05
	cam.far = 500.0
	vp.add_child(cam)
	cam.position = eye
	cam.look_at_from_position(eye, look, Vector3.UP)
	cam.current = true
	return cam


static func _sun(vp: SubViewport, energy: float, rot_deg: Vector3) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = rot_deg
	sun.light_energy = energy
	sun.shadow_enabled = true
	vp.add_child(sun)


## The display boat with part `id` glowing, the camera on the part (studio background).
static func boat_part(id: StringName) -> Control:
	if not PartTags.has(id):
		return null
	var parts: Array = viewport(STUDIO)
	var vp: SubViewport = parts[1]
	_sun(vp, 1.1, Vector3(-48.0, 35.0, 0.0))
	var boat := Node3D.new()
	boat.name = "Boat"
	vp.add_child(boat)
	PartTags.build_boat(boat)
	PartTags.highlight(boat, id)
	var e: Dictionary = PartTags.parts()[id]
	_camera(vp, e["eye"], e["look"])
	return parts[0]


static func _water(vp: SubViewport, col: Color) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(800.0, 800.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.25
	mat.metallic_specular = 0.6
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = plane
	mi.material_override = mat
	vp.add_child(mi)


## A mark kind on calm water (3/4 view); "<kind>_night" at night with the lamp on.
static func mark(arg: StringName) -> Control:
	var night: bool = String(arg).ends_with("_night")
	var kind: StringName = StringName(String(arg).trim_suffix("_night"))
	if not MARKS.has(kind):
		return null
	var def: Array = MARKS[kind]
	var parts: Array = viewport(NIGHT_SKY if night else DAY_SKY)
	var vp: SubViewport = parts[1]
	if night:
		var env: WorldEnvironment = vp.get_child(0) as WorldEnvironment
		env.environment.ambient_light_energy = 0.08
		env.environment.glow_enabled = true
	else:
		_sun(vp, 1.2, Vector3(-40.0, -30.0, 0.0))
	_water(vp, NIGHT_WATER if night else WATER)
	var d := MarkData.new()
	d.kind = def[0]
	d.light = String(def[1])
	d.id = kind
	var cfg := load("res://data/marks_config.tres") as MarksConfig
	var m := Mark.new()
	m.setup(d, cfg, 0.0)
	m.position = Vector3.ZERO
	vp.add_child(m)
	m.set_lamp(1.0 if night and d.light != "" else 0.0)
	var lighthouse: bool = d.kind == MarkData.Kind.LIGHTHOUSE
	var h: float = 16.0 if lighthouse else 4.5
	var dist: float = 48.0 if lighthouse else MARK_DIST_M
	var look := Vector3(0.0, h * 0.42, 0.0)
	var eye: Vector3 = look + Vector3(dist * 0.72, h * 0.18 + 1.2, dist * 0.7)
	_camera(vp, eye, look)
	return parts[0]


## Day shapes (black balls, diamonds, cones) hung in the forestay of a plain boat by day.
static func day_shape(arg: StringName) -> Control:
	if not DAY_SHAPES.has(arg):
		return null
	var parts: Array = viewport(DAY_SKY)
	var vp: SubViewport = parts[1]
	_sun(vp, 1.2, Vector3(-40.0, -30.0, 0.0))
	_water(vp, WATER)
	var boat := Node3D.new()
	vp.add_child(boat)
	HullMesh.build(boat)
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.05, 0.05, 0.06)
	black.roughness = 0.8
	var shapes: Array = DAY_SHAPES[arg]
	var y: float = 9.5
	var z: float = -2.6
	for s: Variant in shapes:
		var mi := MeshInstance3D.new()
		mi.material_override = black
		match StringName(s):
			&"ball":
				var sp := SphereMesh.new()
				sp.radius = 0.3
				sp.height = 0.6
				mi.mesh = sp
			&"diamond":
				var dm := CylinderMesh.new()
				dm.top_radius = 0.0
				dm.bottom_radius = 0.3
				dm.height = 0.45
				mi.mesh = dm
				var lower := MeshInstance3D.new()
				var lm := CylinderMesh.new()
				lm.top_radius = 0.3
				lm.bottom_radius = 0.0
				lm.height = 0.45
				lower.mesh = lm
				lower.material_override = black
				lower.position = Vector3(0.0, -0.45, 0.0)
				mi.add_child(lower)
				mi.position.y += 0.22
			&"cone_up", &"cone_down":
				var cm := CylinderMesh.new()
				cm.top_radius = 0.0 if StringName(s) == &"cone_up" else 0.3
				cm.bottom_radius = 0.3 if StringName(s) == &"cone_up" else 0.0
				cm.height = 0.6
				mi.mesh = cm
		mi.position += Vector3(0.0, y, z)
		boat.add_child(mi)
		y -= 1.05 if StringName(s) == &"diamond" else 0.85
	var line := CylinderMesh.new()
	line.top_radius = 0.008
	line.bottom_radius = 0.008
	line.height = 10.0 - y
	var hoist := MeshInstance3D.new()
	hoist.mesh = line
	hoist.material_override = black
	hoist.position = Vector3(0.0, (10.0 + y) * 0.5, z)
	boat.add_child(hoist)
	_camera(vp, Vector3(17.0, 5.0, -12.0), Vector3(0.0, 6.0, -1.5))
	return parts[0]


# --- chart ---


static func spots() -> Array[Dictionary]:
	var r: Resource = load(SPOTS_PATH) if ResourceLoader.exists(SPOTS_PATH) else null
	var out: Array[Dictionary] = []
	if r != null:
		for d: Variant in r.get(&"spots"):
			out.append(d)
	return out


## The chart spot with this id: { id, center: Vector2, m_per_px, mark: StringName, from:
## Vector2, from_key }, or null.
static func spot(id: StringName) -> Variant:
	for d: Dictionary in spots():
		if StringName(d.get("id", &"")) == id:
			return d
	return null


## A live chart (the loaded region) centred on a chart spot, its mark ringed in gold.
static func chart(id: StringName, _ctx: Dictionary = {}) -> Control:
	var s: Variant = spot(id)
	if s == null:
		return null
	var d: Dictionary = s
	var holder := Control.new()
	holder.name = "QuizPicture"
	holder.custom_minimum_size = Vector2(SIZE)
	holder.clip_contents = true
	var v := ChartView.new()
	v.name = "Chart"
	v.size = Vector2(SIZE)
	v.custom_minimum_size = Vector2(SIZE)
	v.center = d.get("center", Vector2.ZERO)
	v.m_per_px = float(d.get("m_per_px", 3.0))
	var mark_id: StringName = StringName(d.get("mark", &""))
	var from: Variant = d.get("from", null)
	v.overlays.append(
		func(view: ChartView) -> void:
			var ci: Control = view.canvas()
			var m: MarkData = MarkInfo.find(mark_id)
			if m != null:
				ci.draw_arc(view.world_to_view(m.position), 14.0, 0.0, TAU, 32, RING, 3.0, true)
			if from is Vector2:
				var q: Vector2 = view.world_to_view(from)
				ci.draw_circle(q, 5.0, Color(0.85, 0.15, 0.1), true, -1.0, true)
				ci.draw_arc(q, 8.0, 0.0, TAU, 24, Color(0.85, 0.15, 0.1), 2.0, true)
	)
	holder.add_child(v)
	return holder
