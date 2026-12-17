class_name QualityScript
extends RefCounted
## Scripted inputs for one quality scenario (#93). The runner calls setup() once, then
## tick(t) before every World.sim_step (both in the headless telemetry run and the windowed
## render run, so both see the same simulation). A script steers through BoatControls
## (cmd_steer), sets the sheets for a target angle of attack, and works the Motor through its
## commands. Subclasses override setup() and tick(); mark() records a named sim time that
## stills and clips can use (Scenario.stills `at`).

const KN: float = 0.514444
const WORLD_SCENE: String = "res://world/world.tscn"
const OPEN_DEPTH_M: float = 50.0
const HELM_P: float = 1.3
const HELM_D: float = 1.6

var runner: Node  # ScenarioRunner: mark(), set_done()
var sc: Scenario
var world: Node
var boat: PlayerBoat
var target_heading: float = 0.0
var helm_on: bool = false
var main_aoa_deg: float = 15.0  # NAN = leave the main sheet alone
var jib_aoa_deg: float = 14.0
var big_seas: bool = false  # #118: World.big_seas, read when open_water() builds the World
var ground_boost: bool = false  # #135: World.ground_boost_on, read when open_water() builds it
var _marks: Dictionary = {}  # this run's marks (the runner's also hold the telemetry run's)


## Builds the World under parent. Default: open water, the scenario's wind, the boat at the
## origin heading `heading_deg`, auto-sail off, the player's input ignored.
func setup(parent: Node) -> void:
	open_water(parent, 0.0)


## Called before every sim step; t = Clock.sim_time.
func tick(_t: float) -> void:
	pass


## Render run, after the last still: images the script renders itself into dir (saved as
## <name>.png). Returns render.json "saved" entries: { name, camera, ... } (#52).
func render_extras(_host: Node, _dir: String) -> Array:
	return []


## Extra fields for the telemetry JSON (phase speeds and the like).
func result() -> Dictionary:
	return {}


## contact_ice (#18): the World's contact ice on, as in the player's Cruise game (set before it
## enters the tree, where it makes its IceField).
func open_water(
	parent: Node, heading_deg: float, region: bool = false, contact_ice: bool = false
) -> void:
	Game.set_seed(sc.seed)
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.set_start(0, sc.time_of_day_h)
	if not region:
		Seabed.depth_override = func(_p: Vector2) -> float: return OPEN_DEPTH_M
	Waves.time = 0.0
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("big_seas", big_seas)
	world.set("ground_boost_on", ground_boost)  # #135
	world.set("varied_wind", sc.varied_wind)  # #120
	if not region:
		world.set("region_path", "")
	TriangleRun.apply_boat_type(world, sc.boat_type)  # issue #7
	if contact_ice:
		world.set("ice", true)
	parent.add_child(world)
	TriangleRun.lock_weather(world, sc.weather)
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	boat = world.call("boat")
	if not region:
		boat.physics.pos = Vector2.ZERO
	boat.physics.heading = wrapf(deg_to_rad(heading_deg), 0.0, TAU)
	boat.snap_visual()
	target_heading = boat.physics.heading
	boat.controls.input_enabled = false
	boat.motor.input_enabled = false


## Wind and a sea fully built for it (as TriangleRun does).
func set_wind(kn: float, from_deg: float, gustiness: float) -> void:
	var from: float = deg_to_rad(from_deg)
	var tws: float = kn * KN
	Wind.main.set_now(from, tws, gustiness)
	var flow: IslandFlow = world.get("island_flow") if world != null else null
	if flow != null:
		flow.skip_ahead()  # #120: the islands' swirls lie in the new wind at once
	var wc: WaterConfig = Waves.cfg()
	Waves.sea_scale = clampf(
		pow(tws / wc.ref_wind_mps, wc.wind_exponent), wc.sea_scale_min, wc.sea_scale_max
	)
	Waves.sea_dir = Vector2(sin(from + PI), -cos(from + PI))


## Heading (rad) that puts the base true wind at twa_deg (+ = from starboard).
func heading_for_twa(twa_deg: float) -> float:
	return wrapf(Wind.main.base_from - deg_to_rad(twa_deg), 0.0, TAU)


func mark(name: String) -> void:
	_marks[name] = true
	runner.call("mark", name)


## Issue #114: a position written for the layout before the islands moved closer (layout 1),
## mapped into the region's current layout (LayoutMap); unchanged without a region.
func old_layout(p: Vector2) -> Vector2:
	var r: RegionData = world.get("region") as RegionData if world != null else null
	return LayoutMap.for_region(r, 1).map_point(p) if r != null else p


## The region island with this id (region worlds only), or null.
func island(id: StringName) -> Island:
	for isl: Island in world.get("islands"):
		if isl.data != null and isl.data.id == id:
			return isl
	return null


## [T-head centre (x, z), unit direction out to sea] of an island's dock, in world space.
func dock_head(isl: Island) -> Array[Vector2]:
	var d: DockBuilder = isl.get("_dock") as DockBuilder
	if d == null:
		return [isl.data.position, Vector2.RIGHT]
	var c: Vector3 = isl.transform * d.head_center
	var out: Vector3 = isl.transform.basis * d.dir
	return [Vector2(c.x, c.z), Vector2(out.x, out.z).normalized()]


## Moves the boat (at rest) and its wake, and lets the chase camera snap to it.
func teleport(p: Vector2, heading: float) -> void:
	# A boat a dock zone took in while it lay still is let go first (a docked boat would stay).
	var seq: DockingSequence = world.get("docking") as DockingSequence
	if seq != null and seq.state != DockingSequence.State.NONE:
		seq.call("_finish_cancel")
	var bp: BoatPhysics = boat.physics
	bp.pos = p
	bp.heading = wrapf(heading, 0.0, TAU)
	bp.u = 0.0
	bp.v = 0.0
	bp.yaw_rate = 0.0
	boat.snap_visual()
	target_heading = bp.heading
	var wake: WakeTrail = boat.get_node_or_null("WakeTrail") as WakeTrail
	if wake != null:
		wake.clear()
	var rig: CameraRig = world.get_node("CameraRig") as CameraRig
	rig.set("_snapped", false)


## Compass bearing (rad) from a to b.
static func bearing(a: Vector2, b: Vector2) -> float:
	var d: Vector2 = b - a
	return wrapf(atan2(d.x, -d.y), 0.0, TAU)


## Shallowest depth (m) along a straight leg, sampled every 10 m.
static func min_depth(a: Vector2, b: Vector2) -> float:
	var n: int = maxi(1, ceili(a.distance_to(b) / 10.0))
	var m: float = INF
	for i in n + 1:
		m = minf(m, Seabed.depth(a.lerp(b, float(i) / float(n))))
	return m


## Whether this run has passed mark(name) yet.
func has_mark(name: String) -> bool:
	return _marks.has(name)


func finish() -> void:
	runner.call("set_done")


## Rudder stick from a PD helm on target_heading (call from tick when helm_on).
func steer_to_heading() -> void:
	var p: BoatPhysics = boat.physics
	var err: float = angle_difference(target_heading, p.heading)
	var stick: float = (-HELM_P * err - HELM_D * p.yaw_rate) / deg_to_rad(p.cfg.rudder_max_deg)
	boat.controls.cmd_steer(clampf(stick, -1.0, 1.0), false)


## Fixed rudder angle (degrees, + = bow to starboard).
func set_rudder_deg(deg: float) -> void:
	boat.controls.cmd_steer(clampf(deg / boat.physics.cfg.rudder_max_deg, -1.0, 1.0), false)


## Sheets set so each sail meets the apparent wind at the given angle of attack (the ideal
## trimmer of tests/helpers/test_trimmer.gd with an offset); NAN leaves that sheet alone.
func trim_sheets() -> void:
	var p: BoatPhysics = boat.physics
	var cfg: BoatConfig = p.cfg
	var b: float = absf(rad_to_deg(p.awa))
	if not is_nan(main_aoa_deg):
		p.main_sheet = clampf(
			(b - main_aoa_deg - cfg.main_sheet_min_deg) / cfg.main_sheet_range_deg, 0.0, 1.0
		)
	if not is_nan(jib_aoa_deg):
		p.jib_sheet = clampf(
			(b - jib_aoa_deg - cfg.jib_sheet_min_deg) / cfg.jib_sheet_range_deg, 0.0, 1.0
		)


## Shared per-tick driving: helm and sheets.
func drive() -> void:
	if helm_on:
		steer_to_heading()
	trim_sheets()


## Best close-hauled TWA (deg) from the polar at the scenario's wind.
func best_upwind_twa() -> float:
	return polar().best_upwind_twa(sc.wind_kn)


## The scenario's boat type's polar table (issue #7).
func polar() -> PolarTable:
	return BoatTypes.get_type(sc.boat_type).polar


## The `share` percentile (0..1; 1 = the largest) of these times in microseconds, as ms.
static func percentile_ms(usec: PackedInt32Array, share: float) -> float:
	if usec.is_empty():
		return 0.0
	var sorted: PackedInt32Array = usec.duplicate()
	sorted.sort()
	var i: int = clampi(ceili(share * sorted.size()) - 1, 0, sorted.size() - 1)
	return snappedf(float(sorted[i]) / 1000.0, 0.001)
