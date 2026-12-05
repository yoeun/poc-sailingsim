class_name PlayerBoat
extends Node3D
## The player's boat in the world: owns a BoatPhysics, steps it every physics tick and
## places the visual, interpolated between the last two physics states. Its BoatControls
## child moves the control targets before each physics step; its Motor adds thrust and prop
## wash; its Anchor adds the rode tension; its SailRig draws the sails, MotorFx the exhaust and
## foam, and AnchorVisual the rode, anchor, buoy, anchor ball and anchor light.

const CONFIG_PATH := "res://data/boat_config.tres"

var physics: BoatPhysics
var controls: BoatControls
var motor: Motor
var anchor: Anchor
var heading: float = 0.0  # interpolated visual heading, rad (compass); read by CameraRig

var _boom: Node3D
var _rudder: Node3D
var _rig: SailRig
var _prev: PackedFloat32Array
var _cur: PackedFloat32Array


func _ready() -> void:
	process_physics_priority = 0  # after the wind (-90)
	var cfg := load(CONFIG_PATH) as BoatConfig
	if cfg == null:
		cfg = BoatConfig.new()
	physics = BoatPhysics.new(cfg)
	physics.pos = Vector2(position.x, position.z)
	physics.heading = wrapf(-rotation.y, 0.0, TAU)
	var parts: Dictionary = HullMesh.build(self)
	_boom = parts["boom"]
	_rudder = parts["rudder"]
	controls = BoatControls.new()
	controls.name = "BoatControls"
	controls.physics = physics
	add_child(controls)
	motor = Motor.new()
	motor.name = "Motor"
	motor.physics = physics
	add_child(motor)
	anchor = Anchor.new()
	anchor.name = "Anchor"
	anchor.physics = physics
	add_child(anchor)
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
	_cur = _snapshot()
	_prev = _cur
	_place(1.0)


func _physics_process(delta: float) -> void:
	if Clock.paused:
		return
	controls.tick(delta)
	motor.tick(delta)
	anchor.tick(delta)
	physics.step(delta)
	_prev = _cur
	_cur = _snapshot()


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
	_rig.update(physics, controls, s[6], s[8])
