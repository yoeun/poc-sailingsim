class_name Animal
extends Node3D
## One marine animal (#61): position, velocity and a behaviour (a state machine from
## world/wildlife/behaviours/), drawn as a low-poly MeshInstance3D swimming in
## shaders/swim.gdshader (anim_phase, anim_amp per instance). Moves in world space (MarineLife
## sits at the origin). Visual only: never applies a force, not in the hull contact layer, not
## saved. #27: a far LOD instance when the mesh has one (meta "far" and "lod_m", see
## MarineLife._build_meshes), orca variants by the index in the group (meta "variants": the first
## animal the adult male, the others females and young, drawn smaller), and `bob`, a visual
## height offset for the poses (the behaviours' positions are unchanged by it).

const GRAVITY: float = 9.81
const MAX_PITCH: float = 1.3  # rad, nose up or down while swimming
const FLOOR_CLEARANCE_M: float = 0.4  # never deeper than the sea floor minus this
const MIN_BEAT: float = 0.3  # beat rate at rest, as a fraction of the cruising beat
const PITCH_FULL_MPS: float = 0.4  # the velocity pitch is drawn in full from this speed up
const VARIANT_SIZE: float = 0.82  # females, drawn this much smaller than the male (#27)
const YOUNG_SIZE: float = 0.62  # young: every YOUNG_EVERY-th animal of a group with variants
const YOUNG_EVERY: int = 3

var species: SpeciesData
var group: MarineGroup
var behaviour: AnimalBehaviour
var index: int = 0  # in its group
var pos := Vector3.ZERO
var vel := Vector3.ZERO
var airborne: bool = false
var done: bool = false
var beat_hz: float = 1.0  # tail beats (or wing flaps) per second at cruising speed
var phase: float = 0.0
var amp: float = 1.0  # beat amplitude 0..1 (0 = gliding)
var roll: float = 0.0  # rad about the body axis
var pitch_bias: float = 0.0  # rad added nose-up (turtle breathing, whale fluke-dive)
var bob: float = 0.0  # m, visual only: the body is drawn this much above pos (#27 poses)
var size: float = 1.0  # visual only: the drawn body's scale (#27: orca females, young)
var warned: bool = false  # whales: "keep clear" shown
var leaps: int = 0
var rng := RandomNumberGenerator.new()
var mesh_instance: MeshInstance3D
var far_instance: MeshInstance3D  # the far LOD, or null

var _dir := Vector3.FORWARD  # last horizontal heading (unit)


func setup(
	sp: SpeciesData, i: int, g: MarineGroup, b: AnimalBehaviour, mesh: Mesh, seed_value: int
) -> void:
	species = sp
	index = i
	group = g
	behaviour = b
	rng.seed = seed_value
	phase = rng.randf() * TAU
	name = "%s_%d" % [sp.id, i]
	var near: Mesh = mesh
	var variants: Array = mesh.get_meta(&"variants", []) if mesh != null else []
	if i > 0 and not variants.is_empty():
		near = variants[(i - 1) % variants.size()]
		size = YOUNG_SIZE if i % YOUNG_EVERY == 0 else VARIANT_SIZE
	mesh_instance = _instance("Mesh", near)
	if near != null and near.has_meta(&"far"):
		far_instance = _instance("MeshFar", near.get_meta(&"far"))
		MarineMesh.set_lod(mesh_instance, far_instance, float(near.get_meta(&"lod_m")))


func _instance(node_name: String, mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Sets the heading (horizontal direction, x z) the animal faces before it has moved.
func face(dir: Vector2) -> void:
	if dir.length_squared() > 1e-6:
		dir = dir.normalized()
		_dir = Vector3(dir.x, 0.0, dir.y)


## Steers toward velocity `want` (m/s) with this agility (1/s) and moves.
func move(want: Vector3, dt: float, agility: float = 1.5) -> void:
	vel = vel.lerp(want, 1.0 - exp(-dt * agility))
	pos += vel * dt


## Velocity toward `target` at `speed`, slowing inside `slow_m`.
func toward(target: Vector3, speed: float, slow_m: float = 3.0) -> Vector3:
	var to: Vector3 = target - pos
	var d: float = to.length()
	if d < 1e-4:
		return Vector3.ZERO
	return to / d * speed * minf(1.0, d / maxf(slow_m, 1e-3))


## Leaves the water: from now on a ballistic arc until re-entry.
func launch(up_mps: float, horizontal: Vector3) -> void:
	airborne = true
	leaps += 1
	vel = Vector3(horizontal.x, up_mps, horizontal.z)


## One ballistic step; true on the step it falls back into the water.
func fall(dt: float) -> bool:
	vel.y -= GRAVITY * dt
	pos += vel * dt
	if vel.y < 0.0 and pos.y < surface():
		airborne = false
		return true
	return false


## Water surface height (m) above the animal.
func surface() -> float:
	return Waves.height(Vector2(pos.x, pos.z))


## Depth of water (m) under the animal.
func water_depth() -> float:
	return Seabed.depth(Vector2(pos.x, pos.z))


## A swimming height: `below` m under the still surface (raised by the tide, #69), never
## under the sea floor.
func swim_y(below: float) -> float:
	var still: float = Waves.tide_m
	var floor_y: float = still - water_depth() + FLOOR_CLEARANCE_M
	return maxf(still - below, minf(floor_y, still - 0.2))


func xz() -> Vector2:
	return Vector2(pos.x, pos.z)


## Horizontal heading (unit, x z).
func heading_dir() -> Vector2:
	return Vector2(_dir.x, _dir.z)


## Advances the swim beat and places the node and its mesh.
func update_visual(dt: float) -> void:
	var speed: float = vel.length()
	var cruise: float = maxf(species.swim_speed_mps, 0.1)
	var rate: float = beat_hz * clampf(speed / cruise, MIN_BEAT, 2.0)
	if airborne:
		rate = beat_hz * 0.5
	phase = fmod(phase + dt * rate * TAU, TAU * 1000.0)
	var hz := Vector2(vel.x, vel.z)
	if hz.length() > 0.05:
		hz = hz.normalized()
		_dir = Vector3(hz.x, 0.0, hz.y)
	var pitch: float = atan2(vel.y, Vector2(vel.x, vel.z).length()) if speed > 0.05 else 0.0
	if not airborne:
		# #27: barely moving, the velocity's direction is noise; its pitch fades out.
		pitch = clampf(pitch, -MAX_PITCH, MAX_PITCH) * smoothstep(0.05, PITCH_FULL_MPS, speed)
	pitch = clampf(pitch + pitch_bias, -1.5, 1.5)
	var fwd: Vector3 = _dir * cos(pitch) + Vector3.UP * sin(pitch)
	var b := Basis.looking_at(fwd, Vector3.UP if absf(pitch) < 1.45 else -_dir)
	if absf(roll) > 1e-4:
		b = Basis(fwd.normalized(), roll) * b
	if size != 1.0:
		b = b.scaled(Vector3.ONE * size)
	transform = Transform3D(b, pos + Vector3.UP * bob)
	for mi: MeshInstance3D in [mesh_instance, far_instance]:
		if mi != null:
			mi.set_instance_shader_parameter(&"anim_phase", phase)
			mi.set_instance_shader_parameter(&"anim_amp", amp)
