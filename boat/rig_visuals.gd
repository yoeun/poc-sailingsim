class_name RigVisuals
extends Node3D
## The dismasted look (ticket 61): when BoatPhysics.dismasted turns true the mast and its
## rigging fall to leeward about the break point (FALL_S), then the mast, rigging, boom, sails
## and flag are hidden and a broken stump STUMP_M tall stands on deck. When the rig comes back
## (a dock repair) everything shows again. Child of PlayerBoat, which hands it the parts; it
## follows the physics flag each frame, so a loaded dismasted boat just shows the stump (snap).

enum Look { INTACT, FALLING, DOWN }

const FALL_S: float = 0.5
const FALL_DEG: float = 85.0
const STUMP_M: float = 1.5
const STUMP_R: float = 0.09
const SPLINTER := Vector3(0.07, 0.35, 0.05)  # the jagged end on the stump's top
const SPAR := Color(0.75, 0.76, 0.78)  # HullMesh.SPAR

var physics: BoatPhysics
var mast: Node3D
var rigging: Node3D
var hide_on_down: Array[Node3D] = []  # boom, SailRig, flag: hidden once the mast is down
var look: Look = Look.INTACT
var fall_t: float = 0.0
var lee: float = 1.0  # +1 falls to starboard, -1 to port

var _stump: MeshInstance3D
var _mast_xf: Transform3D
var _rig_xf: Transform3D
var _pivot := Vector3.ZERO


func _ready() -> void:
	name = "RigVisuals"
	if mast != null:
		_mast_xf = mast.transform
	if rigging != null:
		_rig_xf = rigging.transform
	var t: BoatType = BoatTypes.of(self)  # ticket 86: the mast step per boat type
	_pivot = Vector3(0.0, t.deck_y + STUMP_M, t.mast_z)
	_stump = _make_stump(t)
	_stump.visible = false
	add_child(_stump)


func _process(delta: float) -> void:
	update_look(delta)


## Follows physics.dismasted: starts the fall, runs it for FALL_S, or restores the rig.
func update_look(delta: float) -> void:
	if physics == null:
		return
	if not physics.dismasted:
		if look != Look.INTACT:
			_restore()
		return
	match look:
		Look.INTACT:
			lee = -1.0 if physics.awa > 0.0 else 1.0  # wind from starboard: falls to port
			look = Look.FALLING
			fall_t = 0.0
			_stump.visible = true
			_tilt(0.0)
		Look.FALLING:
			fall_t += maxf(delta, 0.0)
			if fall_t >= FALL_S:
				_down()
			else:
				var k: float = fall_t / FALL_S
				_tilt(k * k)  # gravity: slow, then fast


## Straight to the end state (a loaded dismasted boat, a quality still).
func snap() -> void:
	if physics == null:
		return
	if physics.dismasted:
		_stump.visible = true
		_down()
	elif look != Look.INTACT:
		_restore()


func _tilt(k: float) -> void:
	var b := Basis(Vector3(0.0, 0.0, 1.0), -lee * deg_to_rad(FALL_DEG) * k)
	var about := Transform3D(b, _pivot) * Transform3D(Basis(), -_pivot)
	if mast != null:
		mast.transform = about * _mast_xf
	if rigging != null:
		rigging.transform = about * _rig_xf


func _down() -> void:
	look = Look.DOWN
	fall_t = FALL_S
	_tilt(0.0)
	for n: Node3D in [mast, rigging] + hide_on_down:
		if n != null:
			n.visible = false


func _restore() -> void:
	look = Look.INTACT
	fall_t = 0.0
	_tilt(0.0)
	_stump.visible = false
	for n: Node3D in [mast, rigging] + hide_on_down:
		if n != null:
			n.visible = true


## A 1.5 m spar stub with a splinter standing off its broken top.
func _make_stump(t: BoatType) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = SPAR
	mat.roughness = 0.6
	var cyl := CylinderMesh.new()
	cyl.top_radius = STUMP_R * 0.9
	cyl.bottom_radius = STUMP_R
	cyl.height = STUMP_M
	cyl.radial_segments = 6
	cyl.rings = 1
	cyl.material = mat
	var mi := MeshInstance3D.new()
	mi.name = "MastStump"
	mi.mesh = cyl
	mi.position = Vector3(0.0, t.deck_y + STUMP_M * 0.5, t.mast_z)
	var sp := BoxMesh.new()
	sp.size = SPLINTER
	sp.material = mat
	var splinter := MeshInstance3D.new()
	splinter.name = "Splinter"
	splinter.mesh = sp
	splinter.position = Vector3(0.03, STUMP_M * 0.5 + SPLINTER.y * 0.4, 0.0)
	splinter.rotation = Vector3(0.2, 0.0, -0.35)
	mi.add_child(splinter)
	return mi
