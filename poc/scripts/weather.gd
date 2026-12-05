## Weather and time of day: sun, partly cloudy, cloudy, rain, stormy and
## hurricane, with a day/night cycle, sunrise and sunset.
## Owns the WorldEnvironment, the sun and moon lights, the sky, stars,
## low poly clouds, rain and lightning. Changing the weather also ramps the
## wind (and so the sea state, which follows the wind in main.gd).
extends Node3D

const SkyShader = preload("res://shaders/sky.gdshader")

enum Kind { SUN, PARTLY, CLOUDY, RAIN, STORMY, HURRICANE }

const NAMES: Array[String] = ["Sunny", "Partly cloudy", "Cloudy", "Rain", "Stormy", "Hurricane"]

## Per weather: sky cover, overcast (greys the sky, dims the sun), darkness,
## rain, wind (kn), fog density, lightning flashes per minute.
const TABLE := [
	[0.05, 0.0, 0.0, 0.0, 11.0, 0.0018, 0.0],
	[0.45, 0.15, 0.0, 0.0, 13.0, 0.0020, 0.0],
	[0.85, 0.7, 0.15, 0.0, 15.0, 0.0026, 0.0],
	[1.0, 0.85, 0.35, 0.6, 18.0, 0.0050, 0.0],
	[1.0, 0.95, 0.55, 1.0, 32.0, 0.0080, 3.0],
	[1.0, 1.0, 0.7, 1.0, 75.0, 0.0120, 6.0],
]

## One game day takes this many real minutes at time speed x1 (1 game hour = 1 minute).
const DAY_MINUTES := 24.0
## Sun up at 06:00, down at 18:00 (tropics).
const SUNRISE := 6.0
const SUNSET := 18.0
const TIME_JUMPS: Array[float] = [6.0, 9.0, 12.0, 17.5, 21.0]
const WIND_RAMP := 90.0  # seconds for the wind to reach the new weather's strength
const BLEND_RATE := 0.03  # how quickly sky, clouds and rain follow the weather

const CLOUD_COUNT := 40
const CLOUD_AREA := 900.0  # clouds wrap around the camera in a square of +-this

## Sky key frames by sun height (sin of elevation):
## [sun height, sky top, sky horizon, sun colour, sun energy, ambient energy]
const SKY_KEYS := [
	[-0.30, Color(0.01, 0.015, 0.05), Color(0.03, 0.05, 0.11), Color(0.0, 0.0, 0.0), 0.0, 0.25],
	[-0.08, Color(0.07, 0.09, 0.26), Color(0.62, 0.30, 0.34), Color(0.95, 0.35, 0.2), 0.0, 0.35],
	[0.02, Color(0.18, 0.26, 0.55), Color(1.00, 0.52, 0.26), Color(1.0, 0.45, 0.22), 0.45, 0.55],
	[0.18, Color(0.25, 0.45, 0.78), Color(0.98, 0.78, 0.58), Color(1.0, 0.75, 0.5), 0.95, 0.8],
	[0.45, Color(0.22, 0.48, 0.85), Color(0.68, 0.84, 0.95), Color(1.0, 0.97, 0.9), 1.25, 0.9],
]

var wind  # wind.gd

var hours := 9.0  # time of day, 0..24
var kind: int = Kind.PARTLY
var auto_weather := true

# Current blended values (follow the table row for `kind`).
var cover := 0.45
var overcast := 0.15
var darkness := 0.0
var rain := 0.0
var fog := 0.002
var lightning := 0.0

var env: Environment
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var _flash_light: DirectionalLight3D
var _sky_mat: ShaderMaterial
var _cloud_mat: StandardMaterial3D
var _clouds: Array[MeshInstance3D] = []
var _cloud_home: Array[Vector3] = []
var _cloud_drift := Vector2.ZERO
var _rain: GPUParticles3D
var _rain_pm: ParticleProcessMaterial
var _flash := 0.0
var _flash_next := 0.0
var _auto_left := 400.0
var _wind_from := 0.0
var _wind_to := 0.0
var _wind_t := -1.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_build_sky()
	_build_lights()
	_build_clouds()
	_build_rain()
	_snap_to_kind()
	_apply(0.0)


# --- public -------------------------------------------------------------

func weather_name() -> String:
	return NAMES[kind]


func clock_text() -> String:
	var m := int(hours * 60.0) % (24 * 60)
	return "%02d:%02d" % [m / 60, m % 60]


## Menu button text: "Auto (Rain)" or "Rain".
func mode_text() -> String:
	return ("Auto (%s)" % NAMES[kind]) if auto_weather else NAMES[kind]


## Auto -> Sunny -> Partly cloudy -> ... -> Hurricane -> Auto.
func cycle_mode() -> void:
	if auto_weather:
		auto_weather = false
		set_kind(Kind.SUN)
	elif kind == Kind.HURRICANE:
		auto_weather = true
		_auto_left = _rng.randf_range(300.0, 700.0)
	else:
		set_kind(kind + 1)


func set_kind(k: int) -> void:
	kind = clampi(k, 0, NAMES.size() - 1)
	if wind != null:
		_wind_from = wind.base_speed
		_wind_to = TABLE[kind][4] / 1.94384
		_wind_t = 0.0


## Jump to the next time of day of interest: sunrise, morning, noon, sunset, night.
func skip_time() -> void:
	for h: float in TIME_JUMPS:
		if h > hours + 0.05:
			hours = h
			return
	hours = TIME_JUMPS[0]


# --- frame --------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("weather_next"):
		cycle_mode()
	elif event.is_action_pressed("time_skip"):
		skip_time()


func _process(delta: float) -> void:
	hours = fmod(hours + delta * 24.0 / (DAY_MINUTES * 60.0), 24.0)
	if auto_weather:
		_auto_left -= delta
		if _auto_left <= 0.0:
			_auto_left = _rng.randf_range(300.0, 700.0)
			_auto_step()
	_ramp_wind(delta)
	_blend(delta)
	_apply(delta)


## Auto weather wanders one step at a time between sunny and stormy, leaning
## towards fair weather. Hurricanes only come from the menu.
func _auto_step() -> void:
	var up := 0.4 if kind < Kind.RAIN else 0.3
	var k := kind + (1 if _rng.randf() < up else -1)
	if k > Kind.STORMY:
		k = Kind.RAIN
	set_kind(clampi(k, Kind.SUN, Kind.STORMY))


func _ramp_wind(delta: float) -> void:
	if _wind_t < 0.0 or wind == null:
		return
	_wind_t += delta / WIND_RAMP
	wind.base_speed = lerpf(_wind_from, _wind_to, smoothstep(0.0, 1.0, minf(_wind_t, 1.0)))
	if _wind_t >= 1.0:
		_wind_t = -1.0  # done: the wind keys can take over again


func _blend(delta: float) -> void:
	var row: Array = TABLE[kind]
	var a := 1.0 - exp(-delta * BLEND_RATE * 3.0)
	cover = lerpf(cover, row[0], a)
	overcast = lerpf(overcast, row[1], a)
	darkness = lerpf(darkness, row[2], a)
	rain = move_toward(rain, row[3], delta * 0.05)
	fog = lerpf(fog, row[5], a)
	lightning = lerpf(lightning, row[6], a)


func _snap_to_kind() -> void:
	var row: Array = TABLE[kind]
	cover = row[0]
	overcast = row[1]
	darkness = row[2]
	rain = row[3]
	fog = row[5]
	lightning = row[6]


## Direction towards the sun. East = +X, north = -Z; the noon sun stands a
## little to the south.
func sun_direction() -> Vector3:
	var a := (hours - SUNRISE) / (SUNSET - SUNRISE) * PI
	var tilt := 0.55
	return Vector3(cos(a), sin(a) * cos(tilt), sin(a) * sin(tilt)).normalized()


func _apply(delta: float) -> void:
	var sd := sun_direction()
	var k := _sky_at(sd.y)
	var top: Color = k[0]
	var hor: Color = k[1]
	var sun_col: Color = k[2]
	var sun_e: float = k[3]
	var amb: float = k[4]
	# Overcast greys the sky towards its own brightness, darkness dims it.
	var g := hor.get_luminance()
	var grey := Color(g, g * 1.02, g * 1.08)
	top = top.lerp(grey * 0.85, overcast * 0.9)
	hor = hor.lerp(grey, overcast * 0.8)
	var dim := 1.0 - darkness * 0.6
	top *= dim
	hor *= dim
	# Lightning
	if lightning > 0.05:
		_flash_next -= delta
		if _flash_next <= 0.0:
			_flash = 1.0
			_flash_next = _rng.randf_range(0.3, 2.0) * 60.0 / lightning
	_flash = maxf(0.0, _flash - delta * 5.0)
	var flicker := _flash * (0.6 + 0.4 * sin(_flash * 40.0))
	var md := Vector3(-sd.x, -sd.y, sd.z).normalized()  # roughly opposite the sun

	_sky_mat.set_shader_parameter("zenith_color", top)
	_sky_mat.set_shader_parameter("horizon_color", hor)
	_sky_mat.set_shader_parameter("sun_color", sun_col)
	_sky_mat.set_shader_parameter("sun_dir", sd)
	_sky_mat.set_shader_parameter("moon_dir", md)
	_sky_mat.set_shader_parameter("cover", cover)
	_sky_mat.set_shader_parameter("overcast", overcast)
	_sky_mat.set_shader_parameter("darkness", darkness)
	_sky_mat.set_shader_parameter("star_alpha", clampf(-sd.y * 5.0, 0.0, 1.0) * (1.0 - cover))
	_sky_mat.set_shader_parameter("flash", flicker)
	_sky_mat.set_shader_parameter("cloud_offset", _cloud_drift / 600.0)
	var cloud_col := Color(1, 1, 1).lerp(hor, 0.35) * (1.0 - darkness * 0.55)
	cloud_col = cloud_col.lerp(Color(0.04, 0.05, 0.08), clampf(-sd.y * 4.0, 0.0, 0.9))
	env.fog_light_color = hor.lerp(Color(0.85, 0.87, 0.95), flicker * 0.6)
	env.fog_density = fog
	env.ambient_light_energy = amb * (1.0 - darkness * 0.4) + flicker * 1.5

	# Sun and moon
	sun.basis = Basis.looking_at(-sd, Vector3.UP)
	sun.light_color = sun_col
	sun.light_energy = sun_e * (1.0 - overcast * 0.8)
	sun.visible = sd.y > -0.12
	moon.basis = Basis.looking_at(-md, Vector3.UP)
	moon.light_energy = 0.22 * clampf(md.y * 3.0, 0.0, 1.0) * (1.0 - overcast * 0.7)
	moon.visible = md.y > 0.0
	_flash_light.light_energy = flicker * 2.0
	_flash_light.visible = flicker > 0.01

	# Stars, clouds and rain follow the camera.
	var cam := get_viewport().get_camera_3d()
	var cp := cam.global_position if cam != null else Vector3.ZERO
	_update_clouds(delta, cp, cloud_col)
	_update_rain(cp, cam)


## Interpolates SKY_KEYS: returns [top, horizon, sun colour, sun energy, ambient].
func _sky_at(h: float) -> Array:
	var keys: Array = SKY_KEYS
	if h <= keys[0][0]:
		return keys[0].slice(1)
	for i in range(1, keys.size()):
		var b: Array = keys[i]
		if h <= b[0]:
			var a: Array = keys[i - 1]
			var t: float = (h - a[0]) / (b[0] - a[0])
			return [
				(a[1] as Color).lerp(b[1], t),
				(a[2] as Color).lerp(b[2], t),
				(a[3] as Color).lerp(b[3], t),
				lerpf(a[4], b[4], t),
				lerpf(a[5], b[5], t),
			]
	return keys[keys.size() - 1].slice(1)


func _update_clouds(delta: float, cp: Vector3, col: Color) -> void:
	if wind != null:
		var wv: Vector2 = wind.velocity_2d()
		_cloud_drift += wv * 0.8 * delta
	var shown := int(round(clampf(cover * 1.15, 0.0, 1.0) * CLOUD_COUNT))
	var low := 1.0 - darkness * 0.45  # storm clouds sit lower
	_cloud_mat.albedo_color = col
	for i in _clouds.size():
		var c := _clouds[i]
		c.visible = i < shown
		if not c.visible:
			continue
		var h := _cloud_home[i]
		var x := wrapf(h.x + _cloud_drift.x - cp.x, -CLOUD_AREA, CLOUD_AREA) + cp.x
		var z := wrapf(h.z + _cloud_drift.y - cp.z, -CLOUD_AREA, CLOUD_AREA) + cp.z
		c.position = Vector3(x, h.y * low, z)


func _update_rain(cp: Vector3, cam: Camera3D) -> void:
	_rain.amount_ratio = clampf(rain, 0.0, 1.0)
	_rain.emitting = rain > 0.01
	if not _rain.emitting:
		return
	var ahead := Vector3.ZERO
	if cam != null:
		var f := -cam.global_transform.basis.z
		ahead = Vector3(f.x, 0.0, f.z).normalized() * 14.0
	_rain.global_position = cp + ahead + Vector3(0.0, 14.0, 0.0)
	var wv := Vector3.ZERO
	if wind != null:
		wv = wind.velocity()
	var v := Vector3(wv.x, -11.0, wv.z)
	_rain_pm.direction = v.normalized()
	_rain_pm.initial_velocity_min = v.length() * 0.9
	_rain_pm.initial_velocity_max = v.length() * 1.1


# --- building -----------------------------------------------------------

func _build_sky() -> void:
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = SkyShader
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL  # the sky changes every frame
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_sky_affect = 0.2  # keep sunsets vivid
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_lights() -> void:
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 250.0
	add_child(sun)
	moon = DirectionalLight3D.new()
	moon.light_color = Color(0.6, 0.7, 1.0)
	moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(moon)
	_flash_light = DirectionalLight3D.new()
	_flash_light.light_color = Color(0.85, 0.88, 1.0)
	_flash_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_flash_light.rotation_degrees = Vector3(-70.0, 40.0, 0.0)
	_flash_light.visible = false
	add_child(_flash_light)


## Low poly cumulus: a few squashed, faceted blobs merged into one mesh.
func _build_clouds() -> void:
	_cloud_mat = StandardMaterial3D.new()
	_cloud_mat.vertex_color_use_as_albedo = true
	_cloud_mat.roughness = 1.0
	_cloud_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var meshes: Array[ArrayMesh] = []
	for _m in 6:
		meshes.append(_puff_mesh(rng))
	for i in CLOUD_COUNT:
		var c := MeshInstance3D.new()
		c.mesh = meshes[i % meshes.size()]
		c.material_override = _cloud_mat
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.rotation.y = rng.randf() * TAU
		c.scale = Vector3.ONE * rng.randf_range(0.8, 1.6)
		add_child(c)
		_clouds.append(c)
		_cloud_home.append(Vector3(rng.randf_range(-CLOUD_AREA, CLOUD_AREA), rng.randf_range(150.0, 230.0), rng.randf_range(-CLOUD_AREA, CLOUD_AREA)))


func _puff_mesh(rng: RandomNumberGenerator) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 7
	sphere.rings = 4
	var arrays := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var blobs := rng.randi_range(3, 5)
	for b in blobs:
		var r := rng.randf_range(14.0, 26.0)
		var s := Vector3(r * rng.randf_range(1.0, 1.5), r * 0.55, r)
		var o := Vector3(rng.randf_range(-30.0, 30.0), rng.randf_range(0.0, 6.0), rng.randf_range(-14.0, 14.0))
		var t := Transform3D(Basis.from_euler(Vector3(0.0, rng.randf() * TAU, 0.0)).scaled(s), o)
		for i in range(0, idx.size() - 2, 3):
			var a := t * verts[idx[i]]
			var bb := t * verts[idx[i + 1]]
			var c := t * verts[idx[i + 2]]
			var n := (c - a).cross(bb - a).normalized()
			# Undersides a touch darker, like real cumulus.
			var shade := 0.82 + 0.18 * clampf(n.y * 0.5 + 0.5, 0.0, 1.0)
			for v: Vector3 in [a, bb, c]:
				st.set_normal(n)
				st.set_color(Color(shade, shade, shade))
				st.add_vertex(v)
	return st.commit()


func _build_rain() -> void:
	_rain_pm = ParticleProcessMaterial.new()
	_rain_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_pm.emission_box_extents = Vector3(30.0, 2.0, 30.0)
	_rain_pm.direction = Vector3(0, -1, 0)
	_rain_pm.spread = 2.0
	_rain_pm.gravity = Vector3.ZERO
	_rain_pm.initial_velocity_min = 10.0
	_rain_pm.initial_velocity_max = 12.0
	_rain_pm.particle_flag_align_y = true
	var drop := BoxMesh.new()
	drop.size = Vector3(0.03, 0.7, 0.03)
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.albedo_color = Color(0.75, 0.8, 0.9, 0.4)
	drop.material = dm
	_rain = GPUParticles3D.new()
	_rain.amount = 5000
	_rain.lifetime = 2.2
	_rain.local_coords = false
	_rain.process_material = _rain_pm
	_rain.draw_pass_1 = drop
	_rain.visibility_aabb = AABB(Vector3(-50, -40, -50), Vector3(100, 60, 100))
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain.emitting = false
	add_child(_rain)
