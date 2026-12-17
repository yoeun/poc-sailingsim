class_name PlayerBoat
extends Node3D
## The player's boat in the world: owns a BoatPhysics, steps it when World.sim_step says so and
## places the visual, interpolated between the last two physics states. Its BoatControls
## child moves the control targets before each physics step; its Motor adds thrust and prop
## wash; its Anchor adds the rode tension; its SailRig draws the sails, MotorFx the exhaust and
## foam, AnchorVisual the rode, anchor, buoy and anchor ball, NavLights the navigation lights
## (#62), WakeTrail, BowWave, HullFoam (#135) and Spray the water effects, Wheel and Flag the moving
## details and CockpitDetail the close-up cockpit (#63). Its Autopilot (auto-sail) runs
## first each tick and drives the others through their command APIs. BoatProps holds the fenders
## and dock lines; `docking` (#55, World sets it) drives the boat kinematically around the
## physics step while it docks, casts off or lies at a berth. Its BoatSystems (#85:
## battery, breakers, VHF, pumps, seacocks, tiller, extinguishers) ticks first each step.
## Issue #86: its Emergencies (World wires the hull, tow and docking and ticks it after the
## docking) and RigVisuals (the dismasted look).
## Issue #110: every boat-specific number comes from boat_type (a BoatType; setup() before the
## boat enters the tree, else the save's type or the default). Children read it through
## BoatTypes.of(self). #111: its livery (apply_livery; saved by SaveGame).

const DEBUG_DEST_M: float = 1852.0  # F8 (debug builds): destination 1 nm upwind

var physics: BoatPhysics
var controls: BoatControls
var motor: Motor
var anchor: Anchor
var autopilot: Autopilot
var nav_lights: NavLights
var systems: BoatSystems  # #85
var emergencies: Emergencies  # #86
var rig_visuals: RigVisuals  # #86: the dismasted look
var props: BoatProps  # #55: fenders and dock lines
var docking: DockingSequence  # #55; null = no docking (open water tests)
var heading: float = 0.0  # interpolated visual heading, rad (compass); read by CameraRig
var boat_type: BoatType  # #110
var livery: Livery  # #111: apply_livery(); the type's default until then

var _boom: Node3D
var _hull: MeshInstance3D
var _rudder: Node3D
var _rig: SailRig
var _wheel: Wheel
var _prev: PackedFloat32Array
var _cur: PackedFloat32Array


## Issue #110: the boat type to build (and the livery, #111; null = the default). Call
## before the boat enters the tree.
func setup(type: BoatType, boat_livery: Livery = null) -> void:
	assert(not is_inside_tree(), "PlayerBoat.setup: call before adding the boat")
	boat_type = type
	livery = boat_livery


func _ready() -> void:
	if boat_type == null:
		boat_type = BoatTypes.get_type(SaveGame.boat_type_id(Game.pending_load))
	physics = BoatPhysics.new(boat_type.physics)
	physics.boat_type = boat_type
	physics.pos = Vector2(position.x, position.z)
	physics.heading = wrapf(-rotation.y, 0.0, TAU)
	var parts: Dictionary = HullMesh.build(self, boat_type)
	_boom = parts["boom"]
	_hull = parts["hull"]
	_rudder = parts["rudder"]
	controls = BoatControls.new()
	controls.name = "BoatControls"
	controls.physics = physics
	add_child(controls)
	motor = Motor.new()
	motor.name = "Motor"
	motor.use_config(boat_type.motor)
	motor.physics = physics
	add_child(motor)
	systems = BoatSystems.new()
	systems.name = "BoatSystems"
	systems.physics = physics
	systems.motor = motor
	motor.systems = systems
	add_child(systems)
	anchor = Anchor.new()
	anchor.name = "Anchor"
	anchor.cfg = boat_type.anchor
	anchor.physics = physics
	add_child(anchor)
	autopilot = Autopilot.new()
	autopilot.name = "Autopilot"
	add_child(autopilot)
	autopilot.setup(physics, controls, motor, anchor)
	AutoTuning.apply(autopilot, boat_type)
	if not Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.connect(_on_settings_changed)
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)
	var anchor_vis := AnchorVisual.new()
	anchor_vis.name = "AnchorVisual"
	anchor_vis.anchor = anchor
	add_child(anchor_vis)
	var fx := MotorFx.new()
	fx.name = "MotorFx"
	fx.motor = motor
	add_child(fx)
	_rig = SailRig.new()
	_rig.name = "SailRig"
	add_child(_rig)
	_wheel = Wheel.new()
	_wheel.name = "Wheel"
	add_child(_wheel)
	var flag := Flag.new()
	flag.name = "Flag"
	flag.physics = physics
	add_child(flag)
	rig_visuals = RigVisuals.new()
	rig_visuals.physics = physics
	rig_visuals.mast = parts["mast"]
	rig_visuals.rigging = parts["rigging"]
	rig_visuals.hide_on_down.assign([_boom, _rig, flag])
	add_child(rig_visuals)
	emergencies = Emergencies.new()
	emergencies.boat = self
	add_child(emergencies)
	var cockpit := CockpitDetail.new()
	cockpit.name = "CockpitDetail"
	add_child(cockpit)
	nav_lights = NavLights.new()
	nav_lights.name = "NavLights"
	nav_lights.motor = motor
	nav_lights.anchor = anchor
	nav_lights.systems = systems
	add_child(nav_lights)
	props = BoatProps.new()
	props.name = "BoatProps"
	add_child(props)
	_add_water_fx()
	apply_livery(livery)
	_cur = _snapshot()
	_prev = _cur
	_place(1.0)


## Issue #111: paints the boat in livery l (null = the type's default) at any time: hull,
## stripes, the name on the transom, sail cloth and covers. No rebuild; physics untouched.
func apply_livery(l: Livery) -> void:
	if _hull == null:
		livery = l  # not built yet: _ready paints it
		return
	livery = l if l != null else Livery.for_type(boat_type)
	HullMesh.paint(_hull, livery)
	_rig.cloth = livery.sail_cloth
	_rig.cover = livery.sail_cover


## #6: fades the mainsail, mast, boom, whisker pole, backstay and shrouds (the telltale view
## sees the jib through them); 0 = solid. The jib, forestay and hull stay solid; shadows stay.
func set_rig_transparency(transparency: float) -> void:
	var parts: Array[Node] = [rig_visuals.mast, rig_visuals.rigging]
	parts.append_array(_boom.get_children())
	for id: StringName in [&"steaming", &"anchor"]:  # the lamps on the mast
		var lamp: NavLight = nav_lights.lamp(id)
		if lamp != null:
			parts.append_array(lamp.find_children("*", "GeometryInstance3D", true, false))
	for n: Node in parts:
		if n is GeometryInstance3D:
			(n as GeometryInstance3D).transparency = transparency
	_rig.set_main_transparency(transparency)


func _add_water_fx() -> void:
	var wake := WakeTrail.new()
	wake.name = "WakeTrail"
	wake.physics = physics
	wake.boat = self
	add_child(wake)
	var bow := BowWave.new()
	bow.name = "BowWave"
	bow.physics = physics
	bow.boat = self
	add_child(bow)
	var foam := HullFoam.new()  # #135: foam sliding past the hull
	foam.name = "HullFoam"
	foam.physics = physics
	foam.boat = self
	add_child(foam)
	var spray := Spray.new()
	spray.name = "Spray"
	spray.physics = physics
	spray.boat = self
	add_child(spray)


## Steps 5 and 6 of World.sim_step: systems, autopilot, controls, motor, anchor, then the physics.
func sim_step(delta: float) -> void:
	systems.tick(delta)
	autopilot.tick(delta)
	controls.tick(delta)
	motor.tick(delta)
	anchor.tick(delta)
	if docking != null:
		docking.pre_physics(delta)
	physics.step(delta)
	if docking != null:
		docking.post_physics(delta)
	_prev = _cur
	_cur = _snapshot()


## Puts the visual on the current physics state (after a snapshot restore).
func snap_visual() -> void:
	_cur = _snapshot()
	_prev = _cur
	_place(1.0)
	if rig_visuals != null:
		rig_visuals.snap()


## Issue #82 (a lesson's replay): puts the visual on a recorded pose; the physics is untouched
## (the World is paused, so the pose stays until the next one).
func show_pose(pos: Vector2, hdg: float, heel: float, boom: float, jib: float) -> void:
	var s: PackedFloat32Array = _snapshot()
	s[0] = pos.x
	s[1] = pos.y
	s[2] = hdg
	s[3] = 0.0
	s[4] = 0.0
	s[5] = heel
	s[6] = boom
	s[8] = jib
	_cur = s
	_prev = s
	_place(1.0)


## Settings > Gameplay "Auto mode allowed" (#77): off hides the auto-sail toggle and
## starts Cruise with auto-sail off (docking stays automatic).
static func auto_allowed() -> bool:
	return bool(Settings.get_or_default("gameplay", "auto_mode_allowed"))


func _on_settings_changed(section: String, _key: String, _value: Variant) -> void:
	if section == "gameplay" and not auto_allowed() and autopilot.enabled:
		autopilot.toggle()


func _on_command(name: StringName) -> void:
	match name:
		&"auto_toggle":
			if auto_allowed():
				autopilot.toggle()
		&"cancel_sequence":
			autopilot.cancel_sequence()


func _unhandled_key_input(event: InputEvent) -> void:
	if not Game.debug_build:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_F8:
		return
	toggle_debug_destination()
	get_viewport().set_input_as_handled()


## Debug (F8, F2 menu): sets an auto-sail destination 1 nm upwind, or clears it if the
## debug destination is the current one.
func toggle_debug_destination() -> void:
	if autopilot.destination_id == &"debug" and autopilot.destination_kind != &"":
		autopilot.clear_destination()
		return
	var from: float = autopilot.wind_from()
	var dest: Vector2 = physics.pos + DEBUG_DEST_M * Vector2(sin(from), -cos(from))
	autopilot.set_destination(dest, &"point", &"debug")
	Events.message.emit(tr("AUTO_DEBUG_DEST"), &"info")


func _process(_delta: float) -> void:
	_place(Engine.get_physics_interpolation_fraction())


func _snapshot() -> PackedFloat32Array:
	var p: BoatPhysics = physics
	return PackedFloat32Array(
		[
			p.pos.x,
			p.pos.y,
			p.heading,
			p.vis_height,
			p.vis_pitch,
			p.heel + p.vis_wave_roll,
			p.boom,
			p.rudder,
			p.jib_angle,
		]
	)


func _place(t: float) -> void:
	var s: PackedFloat32Array = PackedFloat32Array()
	for i in _cur.size():
		s.append(lerpf(_prev[i], _cur[i], t))
	s[2] = lerp_angle(_prev[2], _cur[2], t)
	heading = wrapf(s[2], 0.0, TAU)
	position = Vector3(s[0], s[3], s[1])
	# Godot yaw is counter-clockwise; + roll in Godot lifts starboard, so heel is negated.
	rotation = Vector3(s[4], -s[2], -s[5])
	_boom.rotation.y = s[6]
	_rudder.rotation.y = s[7]
	_wheel.set_rudder(s[7])
	_rig.update(physics, controls, s[6], s[8])
