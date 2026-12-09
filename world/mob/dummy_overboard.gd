class_name DummyOverboard
extends Node3D
## The crew-overboard dummy (ticket 35, spec M21): an orange horseshoe life ring tied to a dan
## buoy (a 2 m pole with an orange flag and a white strobe on top that flashes every 2 s at
## night), low-poly. drop_from() puts it in the water behind the transom with a share of the
## boat's velocity; tick() lets that ease into the drift (the surface current plus 3% of the wind,
## downwind) and floats it on the waves with their slope and a small bob. The flag and the strobe
## keep at least min_px on screen out to 1 nm (MobConfig). The Cruise practice (MobPractice) and
## the Learn lessons K7 and C10 (ticket 64) make one each.

const CONFIG_PATH := "res://data/mob_config.tres"
const NAV_SHADER: Shader = preload("res://shaders/nav_light.gdshader")
const MARKER_SHADER: Shader = preload("res://shaders/min_px_marker.gdshader")
const ORANGE := Color("#ff5a14")
const WHITE := Color("#f4f1ea")
const POLE_COL := Color("#f2d23a")
const FLOAT_COL := Color("#ff6a1a")
const STRAP_COL := Color("#e8e2d0")
const LINE_COL := Color("#d8d0b8")
const LAMP_COL := Color("#fff8ee")
const RING_SEGMENTS: int = 14
const RING_GAP_DEG: float = 50.0  # the horseshoe's open side
const RING_TUBE_M: float = 0.09
const POLE_R_M: float = 0.025
const POLE_OFFSET_M: float = 0.75  # the pole floats this far from the ring's centre
const FLOAT_H_M: float = 0.45
const FLOAT_R_M: float = 0.15
const SINK_M: float = -0.02  # < 0: the ring rides this far up (a buoyant foam ring)
const TILT_SAMPLE_M: float = 0.6
const MAX_TILT_DEG: float = 25.0

var cfg: MobConfig
var pos: Vector2 = Vector2.ZERO  # world x, z
var vel: Vector2 = Vector2.ZERO  # m/s over ground
var drop_sim_time: float = 0.0
var dropped: bool = false
var light_on: bool = false  # the strobe is lit now (night, in a flash)
var _flag_pivot: Node3D
var _light: Node3D
var _marker: MeshInstance3D
var _night: bool = false
var _phase: float = 0.0  # the bob's phase offset (s)


func _init() -> void:
	cfg = load(CONFIG_PATH) as MobConfig
	name = "DummyOverboard"


func _ready() -> void:
	_build()
	_place()


## Drops the dummy drop_behind_m behind the transom of `boat`, moving at the boat's velocity times
## drop_velocity_factor, now (Clock.sim_time).
func drop_from(boat: BoatPhysics) -> void:
	var back: float = cfg.transom_m + cfg.drop_behind_m
	pos = boat.pos - boat.forward() * back
	vel = boat.world_velocity() * cfg.drop_velocity_factor
	drop_sim_time = Clock.sim_time
	_phase = fposmod(boat.heading * 7.0, cfg.bob_period_s)
	dropped = true
	if is_inside_tree():
		_place()


## The velocity a floating object settles to at p: the surface current plus leeway_share of the
## wind, downwind.
func drift_velocity(p: Vector2) -> Vector2:
	var air: Vector2 = Wind.main.velocity_at(p) if Wind.main != null else Vector2.ZERO
	return Waves.current(p) + air * cfg.leeway_share


## One sim step: the drop's push eases into the drift, then the dummy floats and the strobe runs.
func tick(dt: float) -> void:
	if not dropped or dt <= 0.0:
		return
	var k: float = 1.0 - exp(-dt / maxf(cfg.velocity_ease_s, 1e-3))
	vel = vel.lerp(drift_velocity(pos), k)
	pos += vel * dt
	var sun: float = SunCalc.elevation_deg(Clock.game_time)
	_night = sun < cfg.flash_sun_deg
	light_on = strobe_lit(Clock.sim_time - drop_sim_time, sun)
	if is_inside_tree():
		_place()


## Whether the strobe shows `since_drop` seconds after the drop with the sun at sun_deg.
func strobe_lit(since_drop: float, sun_deg: float) -> bool:
	if sun_deg >= cfg.flash_sun_deg:
		return false
	return fposmod(since_drop, cfg.flash_period_s) < cfg.flash_on_s


## Seconds since the drop.
func age() -> float:
	return Clock.sim_time - drop_sim_time if dropped else 0.0


# --- look ---


func _place() -> void:
	var h: float = Waves.height(pos)
	var e: float = TILT_SAMPLE_M
	var gx: float = (
		(Waves.height(pos + Vector2(e, 0)) - Waves.height(pos - Vector2(e, 0))) / (2 * e)
	)
	var gz: float = (
		(Waves.height(pos + Vector2(0, e)) - Waves.height(pos - Vector2(0, e))) / (2 * e)
	)
	var w: float = TAU * (Clock.sim_time + _phase) / maxf(cfg.bob_period_s, 0.1)
	var lim: float = deg_to_rad(MAX_TILT_DEG)
	var roll: float = deg_to_rad(cfg.bob_roll_deg) * sin(w * 0.7)
	var b := Basis(Vector3.BACK, clampf(atan(gx) + roll, -lim, lim))
	b = Basis(Vector3.RIGHT, clampf(-atan(gz), -lim, lim)) * b
	transform = Transform3D(b, Vector3(pos.x, h + cfg.bob_amp_m * sin(w) - SINK_M, pos.y))
	if _flag_pivot != null:
		var air: Vector2 = Wind.main.velocity_at(pos) if Wind.main != null else Vector2(1, 0)
		if air.length_squared() > 1e-6:
			var d: Vector3 = b.inverse() * Vector3(air.x, 0.0, air.y)
			_flag_pivot.rotation.y = atan2(-d.z, d.x)
	if _light != null:
		_light.visible = light_on
	if _marker != null:
		_marker.visible = not _night  # by night the strobe is what shows far off


func _build() -> void:
	var st: SurfaceTool = LowPoly.new_st()
	_ring(st)
	var base := Vector3(POLE_OFFSET_M, 0.0, 0.0)
	var top: Vector3 = base + Vector3.UP * cfg.pole_h_m
	# The dan buoy: a foam float at the waterline, a weight below it, the pole, a lamp housing.
	LowPoly.prism(
		st,
		base + Vector3.DOWN * 0.12,
		base + Vector3.UP * FLOAT_H_M,
		FLOAT_R_M,
		0.08,
		7,
		FLOAT_COL,
		true,
		true
	)
	LowPoly.prism(
		st, base + Vector3.DOWN * 0.5, base + Vector3.DOWN * 0.12, 0.03, 0.03, 5, STRAP_COL
	)
	LowPoly.prism(st, base + Vector3.UP * FLOAT_H_M, top, POLE_R_M, POLE_R_M * 0.8, 5, POLE_COL)
	LowPoly.prism(st, top, top + Vector3.UP * 0.1, 0.035, 0.03, 6, WHITE)
	# The line from the ring to the float (a thin strip just above the water).
	var a := Vector3(cfg.ring_d_m * 0.5, 0.05, 0.0)
	LowPoly.prism(st, a, base + Vector3(-FLOAT_R_M, 0.05, 0.0), 0.012, 0.012, 4, LINE_COL)
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = st.commit()
	var body_mat: StandardMaterial3D = LowPoly.material(true, 0.7)
	body_mat.emission_enabled = true  # the safety orange stays bright against the water
	body_mat.emission = ORANGE * 0.12
	mi.material_override = body_mat
	add_child(mi)
	_add_flag(top)
	_add_light(top + Vector3.UP * 0.16)
	_add_marker(top + Vector3.DOWN * cfg.flag_size_m.y * 0.5)


## The horseshoe: RING_SEGMENTS tube pieces round the ring with a gap, white straps across it.
func _ring(st: SurfaceTool) -> void:
	var r: float = cfg.ring_d_m * 0.5 - RING_TUBE_M
	var gap: float = deg_to_rad(RING_GAP_DEG)
	var span: float = TAU - gap
	var pts: Array[Vector3] = []
	for i: int in RING_SEGMENTS + 1:
		var t: float = PI + gap * 0.5 + span * float(i) / float(RING_SEGMENTS)
		pts.append(Vector3(cos(t) * r, RING_TUBE_M * 0.5, sin(t) * r))
	for i: int in RING_SEGMENTS:
		var col: Color = STRAP_COL if i % 4 == 2 else ORANGE
		var cap: bool = i == 0 or i == RING_SEGMENTS - 1
		LowPoly.prism(st, pts[i], pts[i + 1], RING_TUBE_M, RING_TUBE_M, 6, col, cap, cap)


## The flag: a double-sided orange rectangle on a pivot at the pole top that turns downwind.
func _add_flag(top: Vector3) -> void:
	_flag_pivot = Node3D.new()
	_flag_pivot.name = "FlagPivot"
	_flag_pivot.position = top + Vector3.DOWN * 0.02
	add_child(_flag_pivot)
	var st: SurfaceTool = LowPoly.new_st()
	var fw: float = cfg.flag_size_m.x
	var fh: float = cfg.flag_size_m.y
	var p0 := Vector3(0.0, 0.0, 0.0)
	var p1 := Vector3(fw, -0.03, 0.0)
	var p2 := Vector3(fw, -fh + 0.02, 0.0)
	var p3 := Vector3(0.0, -fh, 0.0)
	LowPoly.quad(st, p0, p1, p2, p3, ORANGE, Vector3.BACK)
	LowPoly.quad(st, p0, p3, p2, p1, ORANGE, Vector3.FORWARD)
	var mi := MeshInstance3D.new()
	mi.name = "Flag"
	mi.mesh = st.commit()
	var mat: StandardMaterial3D = LowPoly.material(true, 0.85)
	mat.emission_enabled = true
	mat.emission = ORANGE * 0.15
	mi.material_override = mat
	_flag_pivot.add_child(mi)


## The strobe: a small emissive lens and a glow sprite (ticket 30's lamp shader), all round.
func _add_light(at: Vector3) -> void:
	_light = Node3D.new()
	_light.name = "Strobe"
	_light.position = at
	_light.visible = false
	add_child(_light)
	var lens := SphereMesh.new()
	lens.radius = 0.04
	lens.height = 0.08
	lens.radial_segments = 8
	lens.rings = 4
	_light.add_child(_lamp(lens, false))
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var glow: MeshInstance3D = _lamp(quad, true)
	glow.extra_cull_margin = cfg.visible_m
	_light.add_child(glow)


func _lamp(mesh: Mesh, sprite: bool) -> MeshInstance3D:
	var mat := ShaderMaterial.new()
	mat.shader = NAV_SHADER
	mat.set_shader_parameter(&"lamp_color", LAMP_COL)
	mat.set_shader_parameter(&"energy", cfg.light_energy)
	mat.set_shader_parameter(&"arc_half_deg", 180.0)
	mat.set_shader_parameter(&"sprite", sprite)
	mat.set_shader_parameter(&"glow_m", cfg.light_glow_m)
	mat.set_shader_parameter(&"min_px", cfg.min_px)
	mat.set_shader_parameter(&"fade_start_m", cfg.visible_m * 1.5)
	mat.set_shader_parameter(&"fade_end_m", cfg.visible_m * 2.0)
	mat.set_shader_parameter(&"toward_cam_m", 0.3)
	var mi := MeshInstance3D.new()
	mi.name = "Glow" if sprite else "Lens"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## The flag's far stand-in: an orange dot of at least min_px once the flag gets smaller.
func _add_marker(at: Vector3) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = MARKER_SHADER
	mat.set_shader_parameter(&"color", ORANGE)
	mat.set_shader_parameter(&"size_m", cfg.flag_size_m.x)
	mat.set_shader_parameter(&"min_px", cfg.min_px)
	mat.set_shader_parameter(&"fade_end_m", cfg.visible_m * 1.2)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mi := MeshInstance3D.new()
	mi.name = "FarMarker"
	mi.mesh = quad
	mi.material_override = mat
	mi.position = at
	mi.extra_cull_margin = cfg.visible_m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_marker = mi
