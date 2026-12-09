class_name BoatProps
extends Node3D
## Fenders and dock lines (ticket 23), shown while docked: three white fenders hanging on the
## berth side and a bow and a stern line from the boat's cleats to the nearest points of the dock,
## simple stretched boxes, no animation. On a mooring: the pendant from the bow to the ball, kept
## on it every frame as the boat swings. Child of PlayerBoat (boat-local: −Z bow, +X starboard).

const FENDER_X: Array[float] = [-2.4, 0.0, 2.2]  # along the hull (+Z aft), metres from the CoG
const FENDER_R: float = 0.16
const FENDER_LEN: float = 0.75
const FENDER_Y: float = 0.35  # centre above the waterline
## Fender centre off the hull side (ticket 58: they hug the topsides; the hull narrows forward).
const HULL_SIDE_GAP_M: float = 0.02
const BOW_CLEAT := Vector3(0.0, 1.05, -4.5)
const STERN_CLEAT_X: float = 1.2  # stern cleats on the quarters
const STERN_CLEAT := Vector3(0.0, 0.95, 4.2)
const LINE_W: float = 0.05
const WHITE := Color(0.95, 0.95, 0.93)
const LINE := Color(0.88, 0.85, 0.74)

var shown: bool = false

var _parts: Array[MeshInstance3D] = []
var _pendant: MeshInstance3D
var _pendant_to: Vector3 = Vector3.INF


## Shows the props: fenders on `side` (+1 starboard, −1 port) and lines to the dock points
## bow_end and stern_end (world; INF = no line). The boat must already sit at its berth.
func show_docked(side: float, bow_end: Vector3, stern_end: Vector3) -> void:
	hide_props()
	shown = true
	var white := _mat(WHITE)
	for x: float in FENDER_X:
		var m := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = FENDER_R
		cyl.bottom_radius = FENDER_R
		cyl.height = FENDER_LEN
		cyl.radial_segments = 8
		cyl.rings = 1
		cyl.material = white
		m.mesh = cyl
		m.position = Vector3(side * (half_beam(x) + FENDER_R + HULL_SIDE_GAP_M), FENDER_Y, x)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add(m)
	var inv: Transform3D = global_transform.affine_inverse() if is_inside_tree() else Transform3D()
	var stern := Vector3(side * STERN_CLEAT_X, STERN_CLEAT.y, STERN_CLEAT.z)
	if bow_end != Vector3.INF:
		_line(BOW_CLEAT, inv * bow_end)
	if stern_end != Vector3.INF:
		_line(stern, inv * stern_end)


## The mooring pendant from the bow to ball (world, at the water).
func show_pendant(ball: Vector3) -> void:
	hide_props()
	shown = true
	_pendant_to = ball
	_pendant = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(LINE_W, LINE_W, 1.0)
	box.material = _mat(LINE)
	_pendant.mesh = box
	_pendant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(_pendant)
	_place_pendant()


## The hull's half beam at boat-local z (+ aft), from HullMesh's stations.
static func half_beam(z: float) -> float:
	var st: Array[Vector4] = HullMesh.STATIONS
	if z <= st[0].x:
		return st[0].y
	for i: int in range(1, st.size()):
		if z <= st[i].x:
			return lerpf(st[i - 1].y, st[i].y, (z - st[i - 1].x) / (st[i].x - st[i - 1].x))
	return st[st.size() - 1].y


func hide_props() -> void:
	for m: MeshInstance3D in _parts:
		if is_instance_valid(m):
			m.queue_free()
	_parts.clear()
	_pendant = null
	_pendant_to = Vector3.INF
	shown = false


func _process(_delta: float) -> void:
	if _pendant != null:
		_place_pendant()


func _place_pendant() -> void:
	if not is_inside_tree():
		return
	var to: Vector3 = (
		global_transform.affine_inverse()
		* (
			_pendant_to
			+ Vector3(0.0, Waves.height(Vector2(_pendant_to.x, _pendant_to.z)) + 0.2, 0.0)
		)
	)
	var d: Vector3 = to - BOW_CLEAT
	var length: float = maxf(d.length(), 0.05)
	var up: Vector3 = Vector3.UP if absf(d.normalized().dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	_pendant.transform = Transform3D(
		Basis.looking_at(d, up).scaled_local(Vector3(1.0, 1.0, length)), (BOW_CLEAT + to) * 0.5
	)


func part_count() -> int:
	return _parts.size()


func _line(a: Vector3, b: Vector3) -> void:
	var d: Vector3 = b - a
	var length: float = d.length()
	if length < 0.05:
		return
	var m := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(LINE_W, LINE_W, length)
	box.material = _mat(LINE)
	m.mesh = box
	var up: Vector3 = Vector3.UP if absf(d.normalized().dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	m.transform = Transform3D(Basis.looking_at(d, up), (a + b) * 0.5)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(m)


func _add(m: MeshInstance3D) -> void:
	add_child(m)
	_parts.append(m)


static func _mat(c: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.roughness = 0.8
	return mat
