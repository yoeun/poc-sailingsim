## Builds the world: sky, sun, ocean, a few islands, the wind, the boat, the
## camera and the HUD. Also drives the sea state from the wind.
extends Node3D

const InputSetup = preload("res://scripts/input_setup.gd")
const Waves = preload("res://scripts/waves.gd")
const MeshUtil = preload("res://scripts/mesh_util.gd")
const WindScript = preload("res://scripts/wind.gd")
const BoatScript = preload("res://scripts/boat.gd")
const CameraScript = preload("res://scripts/camera_rig.gd")
const HudScript = preload("res://scripts/hud.gd")
const WeatherScript = preload("res://scripts/weather.gd")
const BirdsScript = preload("res://scripts/birds.gd")
const OceanShader = preload("res://shaders/ocean.gdshader")

const OCEAN_SIZE := 600.0
const OCEAN_SUBDIV := 199
const OCEAN_STEP := OCEAN_SIZE / (OCEAN_SUBDIV + 1)

## Component waves relative to the sea direction: (angle offset rad, amplitude m, wavelength m)
## at the reference wind of 7 m/s.
const BASE_WAVES: Array[Vector3] = [
	Vector3(0.0, 0.35, 34.0),
	Vector3(0.5, 0.20, 19.0),
	Vector3(-0.6, 0.12, 11.0),
	Vector3(1.1, 0.07, 9.0),
]

const ISLANDS := [
	[Vector2(180, -420), 55.0],
	[Vector2(-350, -150), 40.0],
	[Vector2(420, 260), 70.0],
	[Vector2(-140, 380), 30.0],
	[Vector2(650, -300), 45.0],
]

var wind  # wind.gd
var weather  # weather.gd: sky, sun, clouds, rain, time of day
var boat  # boat.gd (Node3D)
var ocean: MeshInstance3D
var ocean_mat: ShaderMaterial
var island_data: Array = []
var cam  # camera_rig.gd


func _ready() -> void:
	process_physics_priority = -10  # update wind and waves before the boat
	process_priority = -10
	InputSetup.setup()
	wind = WindScript.new()
	add_child(wind)
	weather = WeatherScript.new()
	weather.wind = wind
	add_child(weather)
	var wv: Vector2 = wind.velocity_2d()
	Waves.sea_dir = wv.normalized()
	Waves.sea_scale = _sea_target()
	_apply_waves()
	_build_ocean()
	_build_islands()
	boat = BoatScript.new()
	boat.wind = wind
	boat.islands = island_data
	add_child(boat)
	var birds := BirdsScript.new()
	birds.islands = island_data
	birds.boat = boat
	birds.weather = weather
	add_child(birds)
	cam = CameraScript.new()
	cam.target = boat
	add_child(cam)
	var hud := HudScript.new()
	hud.boat = boat
	hud.wind = wind
	hud.weather = weather
	add_child(hud)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("wind_up"):
		wind.base_speed = clampf(wind.base_speed + 1.0, 0.5, 40.0)
	elif event.is_action_pressed("wind_down"):
		wind.base_speed = clampf(wind.base_speed - 1.0, 0.5, 40.0)
	elif event.is_action_pressed("wind_veer"):
		wind.base_from_deg = wrapf(wind.base_from_deg + 15.0, 0.0, 360.0)
	elif event.is_action_pressed("wind_back"):
		wind.base_from_deg = wrapf(wind.base_from_deg - 15.0, 0.0, 360.0)


func _sea_target() -> float:
	return clampf(pow(wind.speed / 7.0, 1.5), 0.15, 7.0)


func _physics_process(delta: float) -> void:
	Waves.time += delta
	# The sea follows the wind slowly: waves take minutes to build and turn.
	var wv: Vector2 = wind.velocity_2d()
	if wv.length() > 0.1:
		Waves.sea_dir = Waves.sea_dir.slerp(wv.normalized(), 1.0 - exp(-delta * 0.02))
	Waves.sea_scale = lerpf(Waves.sea_scale, _sea_target(), 1.0 - exp(-delta * 0.03))
	_apply_waves()


func _apply_waves() -> void:
	var base := Waves.sea_dir.angle()
	var arr: Array[Vector4] = []
	for b: Vector3 in BASE_WAVES:
		var d := Vector2.from_angle(base + b.x)
		arr.append(Vector4(d.x, d.y, b.y * Waves.sea_scale, b.z))
	Waves.waves = arr


func _process(_delta: float) -> void:
	var w := Waves.waves
	ocean_mat.set_shader_parameter("wave_a", w[0])
	ocean_mat.set_shader_parameter("wave_b", w[1])
	ocean_mat.set_shader_parameter("wave_c", w[2])
	ocean_mat.set_shader_parameter("wave_d", w[3])
	ocean_mat.set_shader_parameter("t", Waves.time)
	ocean_mat.set_shader_parameter("steepness", Waves.steepness)
	ocean_mat.set_shader_parameter("amp_ref", 0.4 * Waves.sea_scale + 0.1)
	# Keep the ocean grid under the boat, snapped so the mesh does not swim.
	# The camera looks out to the horizon, so centre the detailed grid ahead of the boat.
	if boat != null and cam != null:
		var ahead: Vector2 = cam.look_dir() * OCEAN_SIZE * 0.3
		ocean.position = Vector3(snappedf(boat.position.x + ahead.x, OCEAN_STEP), 0.0, snappedf(boat.position.z + ahead.y, OCEAN_STEP))


func _build_ocean() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(OCEAN_SIZE, OCEAN_SIZE)
	pm.subdivide_width = OCEAN_SUBDIV
	pm.subdivide_depth = OCEAN_SUBDIV
	ocean_mat = ShaderMaterial.new()
	ocean_mat.shader = OceanShader
	ocean = MeshInstance3D.new()
	ocean.mesh = pm
	ocean.material_override = ocean_mat
	ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Waves displace vertices, so keep it from being culled at the edges.
	ocean.extra_cull_margin = 4.0
	add_child(ocean)
	# A flat far sea out to the horizon.
	var far := PlaneMesh.new()
	far.size = Vector2(20000, 20000)
	var far_mi := MeshInstance3D.new()
	far_mi.mesh = far
	far_mi.position.y = -0.6
	far_mi.material_override = MeshUtil.solid(Color(0.03, 0.3, 0.48), 0.4)
	far_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(far_mi)


func _build_islands() -> void:
	var sand := Color(0.93, 0.85, 0.62)
	var green := Color(0.25, 0.6, 0.3)
	var reef := Color(0.35, 0.85, 0.8)
	var trunk_c := Color(0.5, 0.36, 0.22)
	var leaf_c := Color(0.2, 0.55, 0.22)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for def: Array in ISLANDS:
		var p: Vector2 = def[0]
		var r: float = def[1]
		var root := Node3D.new()
		root.position = Vector3(p.x, 0.0, p.y)
		add_child(root)
		# Pale reef ring just under the surface
		var ring := CylinderMesh.new()
		ring.top_radius = r * 1.35
		ring.bottom_radius = r * 1.5
		ring.height = 0.5
		ring.radial_segments = 10
		ring.rings = 1
		root.add_child(MeshUtil.instance(ring, reef, Vector3(0.0, -0.3, 0.0)))
		var beach := CylinderMesh.new()
		beach.top_radius = r
		beach.bottom_radius = r * 1.2
		beach.height = 3.0
		beach.radial_segments = 9
		beach.rings = 1
		root.add_child(MeshUtil.instance(beach, sand, Vector3(0.0, -0.5, 0.0)))
		var hill := CylinderMesh.new()
		hill.top_radius = r * 0.12
		hill.bottom_radius = r * 0.75
		hill.height = r * 0.45
		hill.radial_segments = 7
		hill.rings = 2
		root.add_child(MeshUtil.instance(hill, green, Vector3(0.0, 1.0 + hill.height * 0.5, 0.0)))
		var palms := int(r / 8.0)
		for i in palms:
			var a := TAU * i / palms + rng.randf_range(-0.2, 0.2)
			var pr := r * rng.randf_range(0.78, 0.92)
			var palm := Node3D.new()
			palm.position = Vector3(cos(a) * pr, 1.0, sin(a) * pr)
			palm.rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, rng.randf_range(-0.2, 0.2))
			root.add_child(palm)
			var trunk := CylinderMesh.new()
			trunk.top_radius = 0.2
			trunk.bottom_radius = 0.32
			trunk.height = 6.0
			trunk.radial_segments = 5
			trunk.rings = 1
			palm.add_child(MeshUtil.instance(trunk, trunk_c, Vector3(0.0, 3.0, 0.0)))
			for j in 5:
				var leaf := BoxMesh.new()
				leaf.size = Vector3(0.9, 0.08, 3.4)
				var lm := MeshUtil.instance(leaf, leaf_c, Vector3.ZERO)
				var holder := Node3D.new()
				holder.position = Vector3(0.0, 6.0, 0.0)
				holder.rotation = Vector3(0.0, TAU * j / 5.0, 0.0)
				palm.add_child(holder)
				lm.position = Vector3(0.0, -0.4, 1.5)
				lm.rotation = Vector3(0.35, 0.0, 0.0)
				holder.add_child(lm)
		island_data.append({"pos": p, "r": r * 1.3})
