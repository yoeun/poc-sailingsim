class_name ClayLook
extends Node
## Art style test: the "clay diorama" look (soft clay models, pastel Blender renders, Tunic).
## Off by default. On with the SAILING_LOOK=clay environment variable or `-- --look=clay`;
## F10 toggles it live. It changes only how things are drawn, never the simulation:
## - every StandardMaterial3D turns matte (full roughness, a faint broad sheen, Burley diffuse)
##   with a soft rim, so faces read as painted clay;
## - a grade that follows the clock (GRADE: cool morning, neutral midday, warm afternoon,
##   lilac dusk) tints the sun, shade and haze, so shadows are coloured, never grey; crisp cast
##   shadows (no PCSS); part of the ambient comes from the sky for a top-to-side gradient;
## - strong SSAO plus light SSIL (contact shading and bounced light), AgX tonemapping, a soft
##   bloom, the grade's saturation, sky-tinted fog;
## - depth of field near and far (a mild tilt-shift, the world reads as a miniature);
## - the sea gets a pastel palette and sharp sun sparkles on single facets.
## - (restart only) the shared low-poly builders bevel their edges (LowPoly.bevel_m = BEVEL_M):
##   houses, docks, marina, marks and AI boats get rounded edges that catch the light.
## Weather, Celestial and SkyController keep driving the light; this node runs after them each
## frame and re-tints what they set (it remembers what it wrote, so nothing compounds).
## Created by world.gd next to the GraphicsApplier.

const ENV_VAR: String = "SAILING_LOOK"
const TOGGLE_KEY: Key = KEY_F10
const OCEAN_SHADER: String = "res://shaders/ocean.gdshader"
const META: StringName = &"clay_look_orig"

## Materials: matte, wrap diffuse, a faint broad sheen and a soft rim light.
const ROUGHNESS: float = 1.0
const SPECULAR: float = 0.2
const RIM: float = 0.18
const RIM_TINT: float = 0.6
## Plain Lambert: wrap lighting looked softer but washed the shade out of every form.
const DIFFUSE: BaseMaterial3D.DiffuseMode = BaseMaterial3D.DIFFUSE_BURLEY
## Light: a warm sun with wide soft shadows; a cool, lifted ambient.
## Grading by the time of day (game hour): cool blue mornings, neutral midday, warm late
## afternoons, lilac dusk. Each key: hour, sun tint, ambient (shade) tint, fog tint, saturation,
## sky cool share (SkyController.color_filter).
## The tints multiply what Celestial and Weather set (their low sun is already golden, so the
## morning key cools it). Between keys the values blend linearly, wrapping round midnight.
const GRADE: Array[Array] = [
	[5.5, Color(0.62, 0.76, 1.22), Color(0.60, 0.72, 1.16), Color(0.70, 0.82, 1.16), 0.9, 0.85],
	[8.0, Color(0.80, 0.90, 1.16), Color(0.64, 0.78, 1.14), Color(0.78, 0.90, 1.12), 0.94, 0.6],
	[10.0, Color(0.92, 0.97, 1.06), Color(0.74, 0.82, 1.06), Color(0.93, 0.97, 1.04), 1.03, 0.15],
	[13.0, Color(1.0, 0.98, 0.95), Color(0.80, 0.80, 1.0), Color(1.0, 1.0, 1.0), 1.08, 0.0],
	[15.5, Color(1.0, 0.92, 0.82), Color(0.78, 0.74, 1.0), Color(1.0, 0.95, 0.94), 1.12, 0.0],
	[18.0, Color(1.0, 0.94, 0.88), Color(0.80, 0.70, 0.96), Color(1.0, 0.90, 0.93), 1.12, 0.0],
	[20.0, Color(1.0, 1.0, 1.0), Color(0.74, 0.76, 1.0), Color(0.90, 0.92, 1.0), 1.0, 0.2],
]
## The sky's cool colours for the grade's last column (0 = the sky as keyed, 1 = these): the
## sky's dawn keys are the same as its sunset ones; the clay morning pulls them blue.
const SKY_COOL_HORIZON := Color(0.70, 0.82, 0.98)
const SKY_COOL_ZENITH := Color(0.30, 0.48, 0.82)
const SUN_ENERGY: float = 1.45  # x the sun's own energy
## No PCSS (light_angular_distance 0): even 0.6 degrees blurred every cast shadow away.
const SUN_ANGLE_DEG: float = 0.0
const SHADOW_BLUR: float = 1.5
const AMBIENT_BOOST: float = 0.6
## Share of the ambient light taken from the sky (blue from above, warm horizon from the sides):
## the forms get a soft top-to-side gradient, as under a Blender world light. The sky's
## radiance map is already drawn (64 px), so this costs next to nothing.
const AMBIENT_SKY_SHARE: float = 0.3
## Post: AgX, AO, bounce light, bloom, grading.
const EXPOSURE: float = 1.15
const SSAO_RADIUS: float = 2.5
const SSAO_INTENSITY: float = 4.0
const SSAO_POWER: float = 1.8
const SSAO_DETAIL: float = 0.8
const SSAO_LIGHT_AFFECT: float = 0.35  # AO darkens direct light too: pressed-together contacts
const SSIL_RADIUS: float = 6.0
const SSIL_INTENSITY: float = 0.5
const GLOW_INTENSITY: float = 0.35
const GLOW_BLOOM: float = 0.06
const GLOW_THRESHOLD: float = 1.0
const CONTRAST: float = 1.08
const BRIGHTNESS: float = 1.0
const FOG_TINT_SHARE: float = 0.35
const FOG_SCALE: float = 1.0
## Depth of field (m): sharp from NEAR to FAR, softening beyond.
const DOF_NEAR_M: float = 4.0
const DOF_NEAR_TRANSITION_M: float = 3.0
const DOF_FAR_M: float = 90.0
const DOF_FAR_TRANSITION_M: float = 200.0
const DOF_AMOUNT: float = 0.04
## Sea: the region's colours by depth turned pastel (lifted toward a pale blue, a little
## greyed), and sun sparkles on single facets.
const SEA_LIFT := Color(0.90, 0.94, 0.98)
const SEA_LIFT_SHARE: float = 0.08
const SEA_SATURATION: float = 1.1
const SPARKLE: float = 1.5
## The sea takes more of the sun's shadow than in the standard look (WaterConfig 0.6).
const SEA_SHADOW: float = 0.9
## Edge bevel for the shared low-poly builders (LowPoly.bevel_m), set before the World builds.
const BEVEL_M: float = 0.06
const SPARKLE_COS: float = 0.997

static var main: ClayLook

var on: bool = false
var environment: Environment
var world_environment: WorldEnvironment
var celestial: Celestial

var _env_orig: Dictionary = {}
var _attrs: CameraAttributesPractical
var _attrs_orig: CameraAttributes
## What this node last wrote (the base is re-read whenever someone else changed it).
var _wrote_ambient := Color(-1, -1, -1)
var _base_ambient := Color.WHITE
var _wrote_ambient_e: float = -1.0
var _base_ambient_e: float = 1.0
var _wrote_fog := Color(-1, -1, -1)
var _base_fog := Color.WHITE
var _wrote_fog_d: float = -1.0
var _base_fog_d: float = 0.0
var _wrote_sun := Color(-1, -1, -1)
var _base_sun := Color.WHITE
var _wrote_sun_e: float = -1.0
var _base_sun_e: float = 1.0
var _sun_orig: Dictionary = {}
var _materials: Array[Material] = []


## True when the clay look was asked for (environment variable or command line).
static func wanted() -> bool:
	if OS.get_environment(ENV_VAR).strip_edges().to_lower() == "clay":
		return true
	return OS.get_cmdline_user_args().has("--look=clay")


## Sets the mesh-side parts (bevels) for a World about to build; F10 cannot change them.
static func prepare_build() -> void:
	LowPoly.bevel_m = BEVEL_M if wanted() else 0.0


func _enter_tree() -> void:
	main = self
	process_priority = 1000  # after Weather, Celestial and the sky have set the light


func _exit_tree() -> void:
	if main == self:
		main = null
		SkyController.color_filter = Callable()  # a static: the next World starts unfiltered
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)


func _ready() -> void:
	set_on(wanted())


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == TOGGLE_KEY:
		set_on(not on)
		print("Clay look ", "on" if on else "off")
		get_viewport().set_input_as_handled()


func set_on(v: bool) -> void:
	if v == on and (v or _materials.is_empty()):
		return
	on = v
	if on:
		_apply_environment()
		_apply_sun()
		_convert_tree(get_tree().root)
		_set_sky_filter(true)
		if not get_tree().node_added.is_connected(_on_node_added):
			get_tree().node_added.connect(_on_node_added)
	else:
		if get_tree().node_added.is_connected(_on_node_added):
			get_tree().node_added.disconnect(_on_node_added)
		_restore_materials()
		_set_sky_filter(false)
		_restore_environment()
		_restore_sun()


func _set_sky_filter(v: bool) -> void:
	SkyController.color_filter = ClayLook.filter_sky if v else Callable()
	if SkyController.main != null and is_instance_valid(SkyController.main):
		SkyController.main.update_now()


func _process(_delta: float) -> void:
	if on:
		_retint()


# --- environment ---


func _apply_environment() -> void:
	var e: Environment = environment
	if e == null:
		return
	for p: String in [
		"tonemap_mode",
		"tonemap_exposure",
		"ssao_enabled",
		"ssao_radius",
		"ssao_intensity",
		"ssao_power",
		"ssao_detail",
		"ssao_light_affect",
		"ssil_enabled",
		"ssil_radius",
		"ssil_intensity",
		"glow_enabled",
		"glow_intensity",
		"glow_bloom",
		"glow_hdr_threshold",
		"glow_blend_mode",
		"adjustment_enabled",
		"adjustment_saturation",
		"adjustment_contrast",
		"adjustment_brightness",
		"ambient_light_sky_contribution",
	]:
		_env_orig[p] = e.get(p)
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = EXPOSURE
	e.ssao_enabled = true
	e.ssao_radius = SSAO_RADIUS
	e.ssao_intensity = SSAO_INTENSITY
	e.ssao_power = SSAO_POWER
	e.ssao_detail = SSAO_DETAIL
	e.ssao_light_affect = SSAO_LIGHT_AFFECT
	e.ssil_enabled = true
	e.ssil_radius = SSIL_RADIUS
	e.ssil_intensity = SSIL_INTENSITY
	e.glow_enabled = true
	e.glow_intensity = GLOW_INTENSITY
	e.glow_bloom = GLOW_BLOOM
	e.glow_hdr_threshold = GLOW_THRESHOLD
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	e.adjustment_enabled = true
	e.adjustment_saturation = float(grade_at(Clock.time_of_day())[3])
	e.adjustment_contrast = CONTRAST
	e.adjustment_brightness = BRIGHTNESS
	if world_environment != null:
		_attrs_orig = world_environment.camera_attributes
		_attrs = CameraAttributesPractical.new()
		_attrs.dof_blur_near_enabled = true
		_attrs.dof_blur_near_distance = DOF_NEAR_M
		_attrs.dof_blur_near_transition = DOF_NEAR_TRANSITION_M
		_attrs.dof_blur_far_enabled = true
		_attrs.dof_blur_far_distance = DOF_FAR_M
		_attrs.dof_blur_far_transition = DOF_FAR_TRANSITION_M
		_attrs.dof_blur_amount = DOF_AMOUNT
		world_environment.camera_attributes = _attrs
	_wrote_ambient = Color(-1, -1, -1)
	_wrote_fog = Color(-1, -1, -1)
	_wrote_ambient_e = -1.0
	_wrote_fog_d = -1.0
	_retint()


func _restore_environment() -> void:
	var e: Environment = environment
	if e == null:
		return
	for p: String in _env_orig:
		e.set(p, _env_orig[p])
	_env_orig.clear()
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR  # Weather's own source
	if e.ambient_light_color == _wrote_ambient:
		e.ambient_light_color = _base_ambient
	if is_equal_approx(e.ambient_light_energy, _wrote_ambient_e):
		e.ambient_light_energy = _base_ambient_e
	if e.fog_light_color == _wrote_fog:
		e.fog_light_color = _base_fog
	if is_equal_approx(e.fog_density, _wrote_fog_d):
		e.fog_density = _base_fog_d
	if world_environment != null and world_environment.camera_attributes == _attrs:
		world_environment.camera_attributes = _attrs_orig


## The grade at game hour h: [sun tint, ambient tint, fog tint, saturation, sky cool share].
static func grade_at(h: float) -> Array:
	var n: int = GRADE.size()
	var i: int = n - 1
	for k: int in n:
		if float(GRADE[k][0]) <= h:
			i = k
	var a: Array = GRADE[i]
	var b: Array = GRADE[(i + 1) % n]
	var ha: float = float(a[0])
	var hb: float = float(b[0])
	var span: float = fposmod(hb - ha, 24.0)
	var t: float = clampf(fposmod(h - ha, 24.0) / maxf(span, 1e-3), 0.0, 1.0)
	return [
		(a[1] as Color).lerp(b[1] as Color, t),
		(a[2] as Color).lerp(b[2] as Color, t),
		(a[3] as Color).lerp(b[3] as Color, t),
		lerpf(float(a[4]), float(b[4]), t),
		lerpf(float(a[5]), float(b[5]), t),
	]


## SkyController.color_filter while on: the sky's zenith and horizon (and so the fog) pulled
## toward the cool colours by the grade's sky share, keeping their brightness (night stays dark).
static func filter_sky(c: Dictionary) -> Dictionary:
	var k: float = float(grade_at(Clock.time_of_day())[4])
	if k <= 0.0:
		return c
	var out: Dictionary = c.duplicate()
	out["zenith"] = _cool(c["zenith"] as Color, SKY_COOL_ZENITH, k)
	out["horizon"] = _cool(c["horizon"] as Color, SKY_COOL_HORIZON, k)
	out["fog"] = _cool(c["fog"] as Color, SKY_COOL_HORIZON, k)
	return out


static func _cool(c: Color, target: Color, k: float) -> Color:
	var t: Color = target * (c.get_luminance() / maxf(target.get_luminance(), 1e-4))
	var r: Color = c.lerp(t, k)
	r.a = 1.0
	return r


## Re-tints the light Weather and Celestial set, by the time of day's grade. A value that differs
## from what this node last wrote is someone else's new base; the tint is applied to the base
## every frame, so the grade follows the clock.
func _retint() -> void:
	var g: Array = grade_at(Clock.time_of_day())
	var e: Environment = environment
	if e != null:
		# Weather sets a flat colour ambient on every update; the sky share goes back on each frame.
		if e.background_mode == Environment.BG_SKY and e.sky != null:
			e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
			e.ambient_light_sky_contribution = AMBIENT_SKY_SHARE
		if e.ambient_light_color != _wrote_ambient:
			_base_ambient = e.ambient_light_color
		_wrote_ambient = _base_ambient * (g[1] as Color)
		e.ambient_light_color = _wrote_ambient
		if not is_equal_approx(e.ambient_light_energy, _wrote_ambient_e):
			_base_ambient_e = e.ambient_light_energy
			_wrote_ambient_e = _base_ambient_e * AMBIENT_BOOST
			e.ambient_light_energy = _wrote_ambient_e
		if e.fog_light_color != _wrote_fog:
			_base_fog = e.fog_light_color
		_wrote_fog = _base_fog.lerp(_base_fog * (g[2] as Color), FOG_TINT_SHARE)
		e.fog_light_color = _wrote_fog
		if not is_equal_approx(e.fog_density, _wrote_fog_d):
			_base_fog_d = e.fog_density
			_wrote_fog_d = _base_fog_d * FOG_SCALE
			e.fog_density = _wrote_fog_d
		e.adjustment_saturation = float(g[3])
	var sun: DirectionalLight3D = _sun()
	if sun != null:
		if sun.light_color != _wrote_sun:
			_base_sun = sun.light_color
		_wrote_sun = _base_sun * (g[0] as Color)
		sun.light_color = _wrote_sun
		if not is_equal_approx(sun.light_energy, _wrote_sun_e):
			_base_sun_e = sun.light_energy
			_wrote_sun_e = _base_sun_e * SUN_ENERGY
			sun.light_energy = _wrote_sun_e


func _sun() -> DirectionalLight3D:
	var c: Celestial = celestial
	if c == null and Celestial.main != null and is_instance_valid(Celestial.main):
		c = Celestial.main
	return c.sun if c != null else null


func _apply_sun() -> void:
	var sun: DirectionalLight3D = _sun()
	if sun == null:
		return
	_sun_orig = {
		"light_angular_distance": sun.light_angular_distance, "shadow_blur": sun.shadow_blur
	}
	sun.light_angular_distance = SUN_ANGLE_DEG
	sun.shadow_blur = SHADOW_BLUR
	_wrote_sun = Color(-1, -1, -1)
	_wrote_sun_e = -1.0


func _restore_sun() -> void:
	var sun: DirectionalLight3D = _sun()
	if sun == null:
		return
	for p: String in _sun_orig:
		sun.set(p, _sun_orig[p])
	_sun_orig.clear()
	if sun.light_color == _wrote_sun:
		sun.light_color = _base_sun
	if is_equal_approx(sun.light_energy, _wrote_sun_e):
		sun.light_energy = _base_sun_e


# --- materials ---


func _on_node_added(n: Node) -> void:
	if n is GeometryInstance3D:
		_convert_node.call_deferred(n)  # meshes and materials are often set right after adding


func _convert_tree(n: Node) -> void:
	_convert_node(n)
	for c: Node in n.get_children():
		_convert_tree(c)


func _convert_node(n: Node) -> void:
	if not on or not is_instance_valid(n):
		return
	var g := n as GeometryInstance3D
	if g == null:
		return
	_convert_material(g.material_override)
	var mi := g as MeshInstance3D
	if mi != null:
		for i: int in mi.get_surface_override_material_count():
			_convert_material(mi.get_surface_override_material(i))
		if mi.mesh != null:
			for i: int in mi.mesh.get_surface_count():
				_convert_material(mi.mesh.surface_get_material(i))
	var mm := g as MultiMeshInstance3D
	if mm != null and mm.multimesh != null and mm.multimesh.mesh != null:
		var m: Mesh = mm.multimesh.mesh
		for i: int in m.get_surface_count():
			_convert_material(m.surface_get_material(i))


func _convert_material(m: Material) -> void:
	if m == null or m.has_meta(META):
		return
	var sm := m as ShaderMaterial
	if sm != null:
		if sm.shader != null and sm.shader.resource_path == OCEAN_SHADER:
			_convert_sea(sm)
		return
	var bm := m as BaseMaterial3D
	if bm == null or bm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return
	(
		bm
		. set_meta(
			META,
			{
				"roughness": bm.roughness,
				"metallic": bm.metallic,
				"metallic_specular": bm.metallic_specular,
				"diffuse_mode": bm.diffuse_mode,
				"rim_enabled": bm.rim_enabled,
				"rim": bm.rim,
				"rim_tint": bm.rim_tint,
			}
		)
	)
	bm.roughness = ROUGHNESS
	bm.metallic = 0.0
	bm.metallic_specular = SPECULAR
	bm.diffuse_mode = DIFFUSE
	if bm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		bm.rim_enabled = true
		bm.rim = RIM
		bm.rim_tint = RIM_TINT
	_materials.append(bm)


func _convert_sea(sm: ShaderMaterial) -> void:
	var keys: Array[String] = [
		"deep_color",
		"mid_color",
		"shallow_color",
		"sand_color",
		"sky_color",
		"sparkle_strength",
		"sparkle_cos",
		"shadow_strength",
	]
	var orig: Dictionary = {}
	for k: String in keys:
		orig[k] = sm.get_shader_parameter(k)
	sm.set_meta(META, orig)
	for k: String in ["deep_color", "mid_color", "shallow_color", "sand_color", "sky_color"]:
		var v: Variant = orig[k]
		if v == null:  # never set: the shader's own default
			v = RenderingServer.shader_get_parameter_default(sm.shader.get_rid(), k)
		if v is Vector3:
			var v3: Vector3 = v
			v = Color(v3.x, v3.y, v3.z)
		if v is Color:
			sm.set_shader_parameter(k, pastel(v as Color))
	sm.set_shader_parameter("sparkle_strength", SPARKLE)
	sm.set_shader_parameter("sparkle_cos", SPARKLE_COS)
	sm.set_shader_parameter("shadow_strength", SEA_SHADOW)
	_materials.append(sm)


## A sea colour turned pastel: lifted toward SEA_LIFT and a little greyed.
static func pastel(c: Color) -> Color:
	var g: float = c.get_luminance()
	var d := Color(g, g, g).lerp(c, SEA_SATURATION)
	return d.lerp(SEA_LIFT, SEA_LIFT_SHARE)


func _restore_materials() -> void:
	for m: Material in _materials:
		if not is_instance_valid(m) or not m.has_meta(META):
			continue
		var orig: Dictionary = m.get_meta(META)
		var sm := m as ShaderMaterial
		for k: String in orig:
			if sm != null:
				sm.set_shader_parameter(k, orig[k])
			else:
				m.set(k, orig[k])
		m.remove_meta(META)
	_materials.clear()
