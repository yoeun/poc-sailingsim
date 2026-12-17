class_name Mark
extends Node3D
## One navigation mark built from a MarkData (#91): its low-poly body (≤ 300 triangles,
## meshes shared per kind), and for a lit mark an emissive lens and a camera-facing glow drawn by
## shaders/nav_light.gdshader (#62's lamp shader, all round), which keeps min_px on screen
## out to the light's range. Floating marks (buoys, mooring balls, practice marks) bob and tilt
## on the waves through a low-pass; fixed marks (lighthouses, beacons, breakwater lights) stand
## still. MarksLayer drives tick(): the lamp is lit at night (or by day in a storm) during the
## "on" parts of its characteristic (LightChar), offset by a seeded phase.

const NAV_SHADER: Shader = preload("res://shaders/nav_light.gdshader")
const NM: float = 1852.0
const C_RED := Color(0.82, 0.16, 0.14)
const C_GREEN := Color(0.10, 0.52, 0.24)
const C_WHITE := Color(0.95, 0.95, 0.92)
const C_BLACK := Color(0.08, 0.08, 0.09)
const C_YELLOW := Color(0.98, 0.80, 0.15)
const C_BLUE := Color(0.15, 0.35, 0.75)
const C_PANEL := Color(0.08, 0.12, 0.24)  # a solar panel
const C_METAL := Color(0.24, 0.25, 0.27)
const C_LANTERN := Color(1.0, 0.92, 0.6)
const SIDES: int = 8
const BOB_EVERY: int = 3  # frames between updates beyond MarksConfig.bob_full_rate_m (#117)
const FLAT_EPS: float = 1e-4  # m and slope: the bob has died away
## Lamp height above the mark's origin, by kind (MarkData.Kind order).
const LAMP_Y: Array[float] = [2.75, 2.45, 3.3, 4.05, 0.0, 14.75, 0.0, 0.0, 0.0, 4.75, 3.35, 0.0]
const C_ORANGE := Color(0.95, 0.42, 0.1)
## Issue #17: the weather buoy's deck height (perches) and a float's top.
const DISCUS_DECK_Y: float = 0.45
const FLOAT_TOP_Y: float = 0.32
const SEAL_SCALE: float = 1.4
const SEAL_AT_RAD: float = 0.3  # where on the deck rim it lies (it lies along the rim)
const SEAL_RIM_M: float = 0.72
const SEAL_LIFT_M: float = 0.02  # the hauled-out mesh has its belly at y = 0

static var _meshes: Dictionary = {}  # "<kind>/<colour>" -> ArrayMesh

@export var data: MarkData
var light_on: bool = false  # the lamp right now (night and in an "on" part of its pattern)
var floating: bool = false
var lit_range_m: float = 0.0  # 0: unlit
var phase_s: float = 0.0
## Issue #117: the mark's place in the layer; far marks take turns by it.
var turn: int = 0

var _cfg: MarksConfig
var _char: Dictionary = {}
var _body: MeshInstance3D
var _lamp_nodes: Array[Node3D] = []
var _lamp_mats: Array[ShaderMaterial] = []
var _omni: OmniLight3D
var _heave: float = 0.0
var _long: float = 0.0  # #118: the long waves' height, taken as it is; _heave is the rest
var _rides_long: bool = false
var _tilt := Vector2.ZERO
var _settled: bool = false
var _unspent: float = 0.0  # s since the last bob
var _level: float = -1.0
var _letter: Label3D  # #77: colour-blind marks ("R" / "G"), made when first shown
var _seal: Node3D  # #17: a harbour seal hauled out on the weather buoy (near and far mesh)


## Builds the mark for `d` with tuning `cfg`; base_y is the ground under a fixed mark.
func setup(d: MarkData, cfg: MarksConfig, base_y: float) -> Mark:
	data = d
	_cfg = cfg
	name = String(d.id) if d.id != &"" else "Mark"
	floating = is_floating(d.kind)
	position = Vector3(d.position.x, 0.0 if floating else base_y, d.position.y)
	phase_s = phase_for(d)
	_body = MeshInstance3D.new()
	_body.name = "Body"
	_body.mesh = mesh_for(d)
	_body.material_override = LowPoly.material()
	var lighthouse: bool = d.kind == MarkData.Kind.LIGHTHOUSE
	_body.visibility_range_end = cfg.lighthouse_draw_m if lighthouse else cfg.buoy_draw_m
	add_child(_body)
	if d.light != "" and LAMP_Y[d.kind] > 0.0:
		_char = LightChar.parse(d.light)
		lit_range_m = range_nm(d.kind, cfg) * NM
		_add_lamp(lighthouse)
	set_lamp(0.0)
	if d.perch == &"harbor_seal":
		_add_seal()
	return self


## Issue #17: where perched birds sit on this mark (local, above its origin); empty for marks
## without a perch of birds.
func perch_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	if data == null or not data.perch in [&"gull", &"booby"]:
		return out
	if data.kind == MarkData.Kind.SPECIAL:
		for a: float in [0.6, 2.4, 4.3]:
			out.append(Vector3(cos(a) * 1.15, DISCUS_DECK_Y, sin(a) * 1.15))
	else:
		out.append(Vector3(0.0, FLOAT_TOP_Y, 0.0))
	return out


## Issue #17: the hauled-out seal (false: it has slid into the water).
func set_seal_out(out: bool) -> void:
	if _seal != null:
		_seal.visible = out


func seal_out() -> bool:
	return _seal != null and _seal.visible


func has_seal() -> bool:
	return _seal != null


## The hauled-out seal of #27 (near, and its far LOD beyond MarineMesh.LOD_SWITCH_M).
func _add_seal() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9  # a matte coat, as on Shaw Rocks
	mat.metallic_specular = 0.1
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_seal = Node3D.new()
	_seal.name = "Seal"
	# Lying along the deck rim, clear of the mast (the banana pose is in the mesh).
	var b := Basis(Vector3.UP, -SEAL_AT_RAD)
	var at := Vector3(cos(SEAL_AT_RAD), 0.0, sin(SEAL_AT_RAD)) * SEAL_RIM_M
	_seal.transform = Transform3D(
		b.scaled(Vector3.ONE * SEAL_SCALE), at + Vector3.UP * (DISCUS_DECK_Y + SEAL_LIFT_M)
	)
	var kind: MarineMesh.Kind = MarineMesh.Kind.SEAL_HAULED
	var near_mi := MeshInstance3D.new()
	near_mi.mesh = MarineMesh.build(kind)
	var far_mi := MeshInstance3D.new()
	far_mi.mesh = MarineMesh.build_far(kind)
	for mi: MeshInstance3D in [near_mi, far_mi]:
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_seal.add_child(mi)
	var end_m: float = _cfg.buoy_draw_m if _cfg != null else 2500.0
	MarineMesh.set_lod(near_mi, far_mi, MarineMesh.LOD_SWITCH_M[kind], end_m)
	add_child(_seal)


## Colour-blind marks (#77): "R" on red lateral marks, "G" on green, "" otherwise (their
## tops are already a cone / triangle and a flat can / square).
static func colour_letter(kind: MarkData.Kind) -> String:
	match kind:
		MarkData.Kind.RED_NUN:
			return "R"
		MarkData.Kind.GREEN_CAN:
			return "G"
	return ""


## Shows or hides the colour letter (Settings accessibility/colour_blind_marks).
func set_colour_blind(on: bool) -> void:
	var letter: String = colour_letter(data.kind) if data != null else ""
	if letter == "":
		return
	if _letter == null:
		if not on:
			return
		_letter = Label3D.new()
		_letter.name = "ColourLetter"
		_letter.text = letter
		_letter.font_size = 96
		_letter.outline_size = 18
		_letter.pixel_size = 0.009
		_letter.modulate = Color.WHITE
		_letter.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
		_letter.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		_letter.position = Vector3.UP * 1.35
		_letter.visibility_range_end = _body.visibility_range_end if _body != null else 400.0
		_letter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_letter)
	_letter.visible = on


func colour_letter_shown() -> bool:
	return _letter != null and _letter.visible


static func is_floating(kind: MarkData.Kind) -> bool:
	match kind:
		MarkData.Kind.LIGHTHOUSE, MarkData.Kind.DAY_BEACON, MarkData.Kind.BREAKWATER_LIGHT:
			return false
	return true


static func range_nm(kind: MarkData.Kind, cfg: MarksConfig) -> float:
	match kind:
		MarkData.Kind.LIGHTHOUSE:
			return cfg.lighthouse_range_nm
		MarkData.Kind.BREAKWATER_LIGHT:
			return cfg.breakwater_range_nm
	return cfg.buoy_range_nm


## Seeded 0..period offset so neighbouring buoys don't flash together.
static func phase_for(d: MarkData) -> float:
	var period: float = LightChar.period_of(d.light) if d.light != "" else 0.0
	if period <= 0.0:
		return 0.0
	var h: int = hash(str(d.id) + "/" + str(d.position)) & 0x7fffffff
	return float(h % 10000) / 10000.0 * period


## Advances the bob and the lamp. t: sim seconds; lit: night or storm; cam: camera position.
func tick(dt: float, t: float, lit: bool, cam: Vector3, reduced_flashes: bool) -> void:
	if floating:
		var d: float = Vector2(cam.x - position.x, cam.z - position.z).length()
		_unspent += dt
		if cam.x == INF or d < _cfg.bob_full_rate_m:  # no camera (headless): always
			_bob(_unspent)
		elif d >= _cfg.bob_range_m:
			_ride_far(d)
		else:
			turn += 1
			if turn % BOB_EVERY == 0 or not _settled:
				_bob(_unspent)
	if lit_range_m <= 0.0:
		return
	var level: float = 0.0
	if lit:
		var fade: float = _cfg.reduced_fade_s if reduced_flashes else 0.0
		level = LightChar.level_parsed(_char, t + phase_s, fade)
	light_on = level > 0.5
	set_lamp(level)


func _bob(dt: float) -> void:
	var p := Vector2(position.x, position.z)
	var hs: Vector3 = Waves.height_slope(p)
	if Waves.swell != null:
		_take_long(true, Waves.swell_height(p) - Waves.tide_m)
	_ride(dt, hs.x - _long, Vector2(hs.y, hs.z))


## Beyond bob_range_m: flat, or with big seas on (#118) on the long waves out to
## SwellConfig.buoy_range_m, every few frames and in turns.
func _ride_far(d: float) -> void:
	if Waves.swell == null or d >= Swell.cfg().buoy_range_m:
		_take_long(false, 0.0)
		_lie_flat(_unspent)
		return
	turn += 1
	if turn % Swell.cfg().ride_every == 0 or not _settled:
		_take_long(true, Waves.swell_height(Vector2(position.x, position.z)) - Waves.tide_m)
		_ride(_unspent, Waves.tide_m, Vector2.ZERO)


## The long waves' part of the height. Where the mark starts or stops following them the difference
## goes to _heave, whose low-pass eases it away.
func _take_long(on: bool, h: float) -> void:
	if on != _rides_long:
		_heave += _long - h
		_rides_long = on
	_long = h


## Beyond bob_range_m: the bob dies away, then the mark follows the tide alone (no wave query).
func _lie_flat(dt: float) -> void:
	var tide: float = Waves.tide_m
	if _settled and _tilt.length() < FLAT_EPS and absf(_heave - tide) < FLAT_EPS:
		_unspent = 0.0
		return
	_ride(dt, tide, Vector2.ZERO)


## Moves the heave and the tilt toward h and slope through the low-pass, dt after the last time.
func _ride(dt: float, h: float, slope: Vector2) -> void:
	_unspent = 0.0
	var k: float = 1.0
	if _settled and dt > 0.0:
		k = 1.0 - exp(-dt * TAU / maxf(_cfg.heave_period_s, 0.01))
	_settled = true
	_heave = lerpf(_heave, h, k)
	_tilt = _tilt.lerp(slope, k)
	var lim: float = deg_to_rad(_cfg.max_tilt_deg)
	var b := Basis(Vector3.BACK, clampf(atan(_tilt.x), -lim, lim))
	b = Basis(Vector3.RIGHT, clampf(-atan(_tilt.y), -lim, lim)) * b
	transform = Transform3D(b, Vector3(position.x, _heave + _long, position.z))


## Lamp brightness 0..1 (0 hides it).
func set_lamp(level: float) -> void:
	if is_equal_approx(level, _level):
		return
	_level = level
	var on: bool = level > 0.001
	for n: Node3D in _lamp_nodes:
		n.visible = on
	if on:
		for m: ShaderMaterial in _lamp_mats:
			m.set_shader_parameter(&"energy", _cfg.energy * level)
	if _omni != null:
		_omni.light_energy = _cfg.omni_energy * level


func _add_lamp(lighthouse: bool) -> void:
	var col: Color = _char["color"]
	var at := Vector3.UP * LAMP_Y[data.kind]
	var lens_r: float = (_cfg.lighthouse_lens_m if lighthouse else _cfg.buoy_lens_m) * 0.5
	var lens := SphereMesh.new()
	lens.radius = lens_r
	lens.height = lens_r * 2.0
	lens.radial_segments = 8
	lens.rings = 4
	var lens_mi: MeshInstance3D = _lamp_instance(lens, false, col, lighthouse)
	lens_mi.name = "Lens"
	lens_mi.position = at
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var glow: MeshInstance3D = _lamp_instance(quad, true, col, lighthouse)
	glow.name = "Glow"
	glow.position = at
	glow.extra_cull_margin = lit_range_m
	if lighthouse:
		_omni = OmniLight3D.new()
		_omni.name = "Omni"
		_omni.omni_range = _cfg.omni_range_m
		_omni.light_color = col
		_omni.shadow_enabled = false
		_omni.position = at
		add_child(_omni)
		_lamp_nodes.append(_omni)


func _lamp_instance(mesh: Mesh, sprite: bool, col: Color, lighthouse: bool) -> MeshInstance3D:
	var mat := ShaderMaterial.new()
	mat.shader = NAV_SHADER
	mat.set_shader_parameter(&"lamp_color", col)
	mat.set_shader_parameter(&"energy", _cfg.energy)
	mat.set_shader_parameter(&"arc_center_deg", 0.0)
	mat.set_shader_parameter(&"arc_half_deg", 180.0)
	mat.set_shader_parameter(&"sprite", sprite)
	mat.set_shader_parameter(&"glow_m", _cfg.lighthouse_glow_m if lighthouse else _cfg.buoy_glow_m)
	mat.set_shader_parameter(&"min_px", _cfg.lighthouse_min_px if lighthouse else _cfg.min_px)
	mat.set_shader_parameter(&"fade_start_m", lit_range_m * (1.0 - _cfg.fade_share))
	mat.set_shader_parameter(&"fade_end_m", lit_range_m)
	mat.set_shader_parameter(&"toward_cam_m", 1.0 if lighthouse else 0.4)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_lamp_nodes.append(mi)
	_lamp_mats.append(mat)
	return mi


# ---------------------------------------------------------------- meshes


## The body mesh for d (shared by every mark of its kind and colour).
static func mesh_for(d: MarkData) -> ArrayMesh:
	var top: Color = C_RED if d.light.contains(" R ") or d.light.ends_with(" R") else C_GREEN
	var key: String = (
		"%d/%s" % [d.kind, top.to_html() if d.kind == MarkData.Kind.BREAKWATER_LIGHT else ""]
	)
	var style: String = float_style()
	var alt: bool = false
	if d.kind == MarkData.Kind.FLOAT:
		alt = (hash(String(d.id)) & 1) == 1
		key += "%s/%d" % [style, int(alt)]
	if _meshes.has(key):
		return _meshes[key]
	var st: SurfaceTool = LowPoly.new_st()
	var rng := RandomNumberGenerator.new()
	rng.seed = 660 + d.kind
	match d.kind:
		MarkData.Kind.RED_NUN:
			_nun(st)
		MarkData.Kind.GREEN_CAN:
			_can(st)
		MarkData.Kind.SAFE_WATER:
			_safe_water(st, rng)
		MarkData.Kind.ISOLATED_DANGER:
			_isolated_danger(st, rng)
		MarkData.Kind.DAY_BEACON:
			_day_beacon(st)
		MarkData.Kind.LIGHTHOUSE:
			_lighthouse(st)
		MarkData.Kind.MOORING:
			_mooring(st, rng)
		MarkData.Kind.ANCHORAGE:
			_anchorage(st)
		MarkData.Kind.PRACTICE:
			LowPoly.blob(st, Vector3.UP * 0.3, Vector3.ONE * 0.5, C_YELLOW, rng, 0.04, 0.0)
		MarkData.Kind.BREAKWATER_LIGHT:
			_breakwater_light(st, top)
		MarkData.Kind.SPECIAL:
			_weather_buoy(st)
		MarkData.Kind.FLOAT:
			if style == "crab_pot":
				_crab_pot(st, alt)
			else:
				_trap_float(st, alt, rng)
	var mesh: ArrayMesh = st.commit()
	_meshes[key] = mesh
	return mesh


static func _lamp_post(st: SurfaceTool, y0: float, y1: float) -> void:
	LowPoly.prism(st, Vector3.UP * y0, Vector3.UP * y1, 0.06, 0.06, 4, C_METAL)


## Red nun: a can body with a cone on top (lateral mark, starboard side returning).
static func _nun(st: SurfaceTool) -> void:
	LowPoly.prism(st, Vector3.DOWN * 0.6, Vector3.UP * 1.0, 0.7, 0.7, SIDES, C_RED, false, true)
	LowPoly.prism(st, Vector3.UP * 1.0, Vector3.UP * 2.4, 0.66, 0.06, SIDES, C_RED)
	LowPoly.prism(st, Vector3.UP * 0.15, Vector3.UP * 0.3, 0.72, 0.72, SIDES, C_WHITE, false)
	_lamp_post(st, 2.3, LAMP_Y[0] - 0.1)


## Green can: a flat-topped cylinder (lateral mark, port side returning).
static func _can(st: SurfaceTool) -> void:
	LowPoly.prism(st, Vector3.DOWN * 0.6, Vector3.UP * 2.2, 0.6, 0.6, SIDES, C_GREEN, true, true)
	LowPoly.prism(st, Vector3.UP * 0.15, Vector3.UP * 0.3, 0.62, 0.62, SIDES, C_WHITE, false)
	_lamp_post(st, 2.2, LAMP_Y[1] - 0.1)


## Safe water: red and white vertical stripes, a red ball topmark.
static func _safe_water(st: SurfaceTool, rng: RandomNumberGenerator) -> void:
	for i: int in SIDES:
		var a0: float = TAU * i / SIDES
		var a1: float = TAU * (i + 1) / SIDES
		var col: Color = C_RED if i % 2 == 0 else C_WHITE
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var n: Vector3 = (d0 + d1).normalized()
		LowPoly.quad(
			st,
			d0 * 0.75 + Vector3.DOWN * 0.5,
			d1 * 0.75 + Vector3.DOWN * 0.5,
			d1 * 0.5 + Vector3.UP * 2.0,
			d0 * 0.5 + Vector3.UP * 2.0,
			col,
			n
		)
		LowPoly.tri(
			st,
			Vector3.UP * 2.0,
			d0 * 0.5 + Vector3.UP * 2.0,
			d1 * 0.5 + Vector3.UP * 2.0,
			col,
			Vector3.UP
		)
	_lamp_post(st, 2.0, 2.4)
	LowPoly.blob(st, Vector3.UP * 2.75, Vector3.ONE * 0.35, C_RED, rng, 0.04, 0.0)
	_lamp_post(st, 3.05, LAMP_Y[2] - 0.1)


## Isolated danger: black pillar with a red band, two black balls on top.
static func _isolated_danger(st: SurfaceTool, rng: RandomNumberGenerator) -> void:
	LowPoly.prism(st, Vector3.DOWN * 0.6, Vector3.UP * 0.7, 0.75, 0.7, SIDES, C_BLACK, false, true)
	LowPoly.prism(st, Vector3.UP * 0.7, Vector3.UP * 1.5, 0.7, 0.62, SIDES, C_RED, false)
	LowPoly.prism(st, Vector3.UP * 1.5, Vector3.UP * 2.3, 0.62, 0.55, SIDES, C_BLACK)
	_lamp_post(st, 2.3, 3.6)
	LowPoly.blob(st, Vector3.UP * 2.75, Vector3.ONE * 0.28, C_BLACK, rng, 0.04, 0.0)
	LowPoly.blob(st, Vector3.UP * 3.4, Vector3.ONE * 0.28, C_BLACK, rng, 0.04, 0.0)


## Day beacon: a black steel pole from the rock to 4 m with a red triangle topmark.
static func _day_beacon(st: SurfaceTool) -> void:
	LowPoly.prism(st, Vector3.DOWN * 3.0, Vector3.UP * 4.0, 0.12, 0.1, 6, C_BLACK)
	var a := Vector3(-0.5, 4.0, 0.0)
	var b := Vector3(0.5, 4.0, 0.0)
	var c := Vector3(0.0, 4.85, 0.0)
	for z: float in [-0.04, 0.04]:
		var o := Vector3(0, 0, z)
		LowPoly.tri(st, a + o, b + o, c + o, C_RED, Vector3(0, 0, signf(z)))
	LowPoly.quad(
		st,
		a + Vector3(0, 0, -0.04),
		b + Vector3(0, 0, -0.04),
		b + Vector3(0, 0, 0.04),
		a + Vector3(0, 0, 0.04),
		C_RED,
		Vector3.DOWN
	)


## Lighthouse: a white 14 m tower with a red band, a gallery and a red-roofed lantern room.
static func _lighthouse(st: SurfaceTool) -> void:
	var h: float = 14.0
	var bands: Array[Vector3] = [Vector3(0.0, 6.0, 0), Vector3(6.0, 8.5, 1), Vector3(8.5, h, 0)]
	for bd: Vector3 in bands:
		var r0: float = lerpf(1.7, 1.05, bd.x / h)
		var r1: float = lerpf(1.7, 1.05, bd.y / h)
		var col: Color = C_RED if bd.z > 0.5 else C_WHITE
		LowPoly.prism(st, Vector3.UP * (bd.x - 0.4), Vector3.UP * bd.y, r0, r1, SIDES, col, false)
	LowPoly.prism(
		st, Vector3.UP * h, Vector3.UP * (h + 0.2), 1.55, 1.55, SIDES, C_METAL, true, true
	)
	LowPoly.prism(
		st, Vector3.UP * (h + 0.85), Vector3.UP * (h + 0.92), 1.5, 1.5, SIDES, C_METAL, false
	)
	for i: int in 4:
		var a: float = TAU * i / 4.0 + 0.4
		var q := Vector3(cos(a) * 1.45, h, sin(a) * 1.45)
		LowPoly.prism(st, q, q + Vector3.UP * 0.9, 0.03, 0.03, 4, C_METAL, false)
	LowPoly.prism(
		st, Vector3.UP * (h + 0.2), Vector3.UP * (h + 1.4), 0.8, 0.8, SIDES, C_LANTERN, false
	)
	LowPoly.prism(
		st, Vector3.UP * (h + 1.3), Vector3.UP * (h + 1.45), 0.85, 0.85, SIDES, C_RED, false
	)
	LowPoly.prism(st, Vector3.UP * (h + 1.4), Vector3.UP * (h + 2.4), 1.0, 0.05, SIDES, C_RED)


## Mooring ball: 0.6 m white ball with a blue band.
static func _mooring(st: SurfaceTool, rng: RandomNumberGenerator) -> void:
	LowPoly.blob(st, Vector3.UP * 0.12, Vector3(0.3, 0.27, 0.3), C_WHITE, rng, 0.04, 0.0)
	LowPoly.prism(st, Vector3.UP * 0.04, Vector3.UP * 0.16, 0.32, 0.31, SIDES, C_BLUE, false)


## Anchorage marker: a yellow can with a black anchor sign on both faces.
static func _anchorage(st: SurfaceTool) -> void:
	LowPoly.prism(st, Vector3.DOWN * 0.4, Vector3.UP * 1.4, 0.45, 0.45, SIDES, C_YELLOW, true, true)
	for z: float in [-0.47, 0.47]:
		var f := Vector3(0, 0, z)
		LowPoly.box(
			st, Transform3D(Basis(), f + Vector3.UP * 0.75), Vector3(0.07, 0.7, 0.02), C_BLACK
		)
		LowPoly.box(
			st, Transform3D(Basis(), f + Vector3.UP * 1.0), Vector3(0.35, 0.06, 0.02), C_BLACK
		)
		LowPoly.box(
			st, Transform3D(Basis(), f + Vector3.UP * 0.42), Vector3(0.45, 0.07, 0.02), C_BLACK
		)


## Breakwater light: a 4 m white post with a top in the light's colour.
static func _breakwater_light(st: SurfaceTool, top: Color) -> void:
	LowPoly.prism(st, Vector3.DOWN * 1.0, Vector3.UP * 4.0, 0.45, 0.35, SIDES, C_WHITE)
	LowPoly.prism(st, Vector3.UP * 4.0, Vector3.UP * 4.5, 0.4, 0.4, SIDES, top)
	LowPoly.prism(st, Vector3.UP * 4.5, Vector3.UP * 4.6, 0.3, 0.3, SIDES, C_METAL)


## Issue #17: the loaded region's float look ("trap" or "crab_pot"; RegionData.route_buoys).
static func float_style() -> String:
	var r: RegionData = Seabed.region
	return String(r.route_buoys.get("float_style", "trap")) if r != null else "trap"


## Weather buoy (IALA special mark): a 3 m yellow discus, a mast with the lamp, a yellow X
## topmark, an anemometer, a wind vane and a solar panel.
static func _weather_buoy(st: SurfaceTool) -> void:
	LowPoly.prism(
		st, Vector3.DOWN * 0.35, Vector3.UP * 0.25, 1.5, 1.5, SIDES, C_YELLOW, false, true
	)
	LowPoly.prism(st, Vector3.UP * 0.25, Vector3.UP * DISCUS_DECK_Y, 1.5, 1.2, SIDES, C_YELLOW)
	LowPoly.prism(st, Vector3.UP * DISCUS_DECK_Y, Vector3.UP * 4.35, 0.09, 0.06, 4, C_YELLOW, false)
	# Solar panel, angled on the mast.
	var panel := Basis(Vector3.RIGHT, -0.6)
	LowPoly.box(st, Transform3D(panel, Vector3(0.0, 1.9, 0.22)), Vector3(0.45, 0.32, 0.03), C_PANEL)
	# Yellow X topmark (two crossed bars, faced both ways).
	for a: float in [PI * 0.25, -PI * 0.25]:
		var b := Basis(Vector3.BACK, a)
		LowPoly.box(st, Transform3D(b, Vector3.UP * 3.9), Vector3(0.12, 0.75, 0.06), C_YELLOW)
	# Anemometer: an arm with two cups; a wind vane beside it.
	LowPoly.box(st, Transform3D(Basis(), Vector3.UP * 4.42), Vector3(0.5, 0.04, 0.04), C_METAL)
	for x: float in [-0.25, 0.25]:
		LowPoly.box(st, Transform3D(Basis(), Vector3(x, 4.42, 0.0)), Vector3.ONE * 0.09, C_WHITE)
	LowPoly.box(
		st, Transform3D(Basis(), Vector3(0.0, 4.6, -0.12)), Vector3(0.03, 0.14, 0.3), C_WHITE
	)
	_lamp_post(st, 3.0, LAMP_Y[MarkData.Kind.SPECIAL] - 0.1)


## A fish-trap float: a small orange (or white) ball with a short line.
static func _trap_float(st: SurfaceTool, white: bool, rng: RandomNumberGenerator) -> void:
	var col: Color = C_WHITE if white else C_ORANGE
	LowPoly.blob(st, Vector3.UP * 0.08, Vector3.ONE * 0.24, col, rng, 0.03, 0.0)
	LowPoly.prism(st, Vector3.UP * 0.25, Vector3.UP * FLOAT_TOP_Y, 0.02, 0.02, 4, C_BLACK, false)


## A crab-pot float: a two-colour bullet with a short stick.
static func _crab_pot(st: SurfaceTool, alt: bool) -> void:
	var a: Color = C_ORANGE if not alt else C_YELLOW
	var b: Color = C_WHITE if not alt else C_GREEN
	LowPoly.prism(st, Vector3.DOWN * 0.15, Vector3.UP * 0.1, 0.16, 0.18, 6, a, false, true)
	LowPoly.prism(st, Vector3.UP * 0.1, Vector3.UP * 0.25, 0.18, 0.06, 6, b)
	LowPoly.prism(st, Vector3.UP * 0.25, Vector3.UP * FLOAT_TOP_Y, 0.025, 0.025, 4, C_BLACK, false)
