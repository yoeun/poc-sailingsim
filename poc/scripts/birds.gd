## Seabirds: low poly gulls and boobies that circle the islands and a few that
## follow the boat. They roost at night and stay ashore in storms.
extends Node3D

const MeshUtil = preload("res://scripts/mesh_util.gd")

const PER_ISLAND := 5
const FOLLOWERS := 3
const SCALE := 1.6  # a touch larger than life so they read from the chase camera
const STORMY := 4   # weather.gd Kind.STORMY

var islands: Array = []  # [{pos: Vector2, r: float}] from main.gd
var boat  # boat.gd
var weather  # weather.gd

var _birds: Array[Dictionary] = []
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 5
	var gull := [Color(0.95, 0.95, 0.93), Color(0.62, 0.65, 0.7), Color(0.95, 0.75, 0.2)]
	var booby := [Color(0.98, 0.98, 0.96), Color(0.18, 0.17, 0.16), Color(0.55, 0.7, 0.85)]
	for isl: Dictionary in islands:
		for i in PER_ISLAND:
			var b := _make_bird(gull if _rng.randf() < 0.6 else booby)
			b["mode"] = 0
			b["center"] = isl["pos"]
			b["radius"] = float(isl["r"]) * _rng.randf_range(0.7, 1.6)
			b["alt"] = _rng.randf_range(14.0, 38.0)
			b["ang"] = _rng.randf() * TAU
			b["dir"] = 1.0 if _rng.randf() < 0.5 else -1.0
			b["speed"] = _rng.randf_range(8.0, 12.0)
			_birds.append(b)
	for i in FOLLOWERS:
		var b := _make_bird(gull)
		b["mode"] = 1
		b["phase"] = _rng.randf() * TAU
		b["vel"] = Vector3.ZERO
		_birds.append(b)
		b["node"].position = Vector3(0, 30, 0)


func _process(delta: float) -> void:
	_t += delta
	var out := _birds_out()
	for b: Dictionary in _birds:
		var node: Node3D = b["node"]
		node.visible = out
		if not out:
			continue
		var prev := node.position
		if int(b["mode"]) == 0:
			_circle(b, delta)
		else:
			_follow(b, delta)
		var v := (node.position - prev) / maxf(delta, 0.0001)
		_orient(b, v, delta)
		_flap(b, v, delta)


## Birds fly by day in anything up to rain.
func _birds_out() -> bool:
	if weather == null:
		return true
	return weather.sun_direction().y > -0.06 and int(weather.kind) < STORMY


func _circle(b: Dictionary, delta: float) -> void:
	var r: float = b["radius"]
	b["ang"] = float(b["ang"]) + float(b["dir"]) * float(b["speed"]) / r * delta
	var a: float = b["ang"]
	var c: Vector2 = b["center"]
	var wob := sin(_t * 0.23 + a * 2.0) * r * 0.15
	var y: float = float(b["alt"]) + sin(_t * 0.4 + a) * 4.0
	var node: Node3D = b["node"]
	node.position = Vector3(c.x + cos(a) * (r + wob), y, c.y + sin(a) * (r + wob))


## Gulls hang about over the boat's stern, drifting in loose loops.
func _follow(b: Dictionary, delta: float) -> void:
	var node: Node3D = b["node"]
	if boat == null:
		return
	var ph: float = b["phase"]
	var h: float = boat.heading
	var back := Vector3(-sin(h), 0.0, cos(h))  # towards the stern
	var side := Vector3(cos(h), 0.0, sin(h))
	var target: Vector3 = boat.position + back * (10.0 + sin(_t * 0.31 + ph) * 8.0) \
		+ side * sin(_t * 0.43 + ph * 2.0) * 14.0 + Vector3(0.0, 13.0 + sin(_t * 0.7 + ph) * 3.0, 0.0)
	var vel: Vector3 = b["vel"]
	var want := (target - node.position) * 0.7
	var bv: Vector2 = boat.vel
	want += Vector3(bv.x, 0.0, bv.y)
	if want.length() > 16.0:
		want = want.normalized() * 16.0
	vel = vel.lerp(want, 1.0 - exp(-delta * 1.2))
	b["vel"] = vel
	node.position += vel * delta
	if node.position.distance_to(target) > 400.0:
		node.position = target + Vector3(0.0, 20.0, 0.0)  # catch up after a teleport


func _orient(b: Dictionary, v: Vector3, delta: float) -> void:
	var node: Node3D = b["node"]
	var flat := Vector3(v.x, 0.0, v.z)
	if flat.length() < 0.5:
		return
	var yaw := atan2(-flat.x, -flat.z)
	var prev_yaw: float = b.get("yaw", yaw)
	var turn := wrapf(yaw - prev_yaw, -PI, PI) / maxf(delta, 0.0001)
	b["yaw"] = yaw
	var bank: float = lerpf(b.get("bank", 0.0), clampf(turn * 0.5, -0.7, 0.7), 1.0 - exp(-delta * 3.0))
	b["bank"] = bank
	var pitch := clampf(atan2(v.y, flat.length()), -0.5, 0.5)
	node.rotation = Vector3(pitch, yaw, bank)


## Flap in bursts, faster when climbing; glide with wings slightly up otherwise.
func _flap(b: Dictionary, v: Vector3, delta: float) -> void:
	var ph: float = float(b.get("flap", 0.0))
	var burst := sin(_t * 0.5 + float(b["seed"])) > 0.2 or v.y > 1.0
	var target := 0.0
	if burst:
		ph += delta * 9.0
		target = sin(ph) * 0.65
	else:
		target = -0.12  # slight dihedral while gliding
	b["flap"] = ph
	var lw: Node3D = b["lw"]
	var rw: Node3D = b["rw"]
	var a: float = lerpf(lw.rotation.z, target, 1.0 - exp(-delta * 20.0))
	lw.rotation.z = a
	rw.rotation.z = -a


func _make_bird(cols: Array) -> Dictionary:
	var body_c: Color = cols[0]
	var wing_c: Color = cols[1]
	var beak_c: Color = cols[2]
	var root := Node3D.new()
	root.scale = Vector3.ONE * SCALE
	add_child(root)
	# Body: a stretched diamond, nose to -Z.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nose := Vector3(0, 0, -0.32)
	var tail := Vector3(0, 0.02, 0.3)
	var top := Vector3(0, 0.08, -0.05)
	var bot := Vector3(0, -0.07, -0.05)
	var l := Vector3(-0.08, 0, -0.05)
	var r := Vector3(0.08, 0, -0.05)
	for pair: Array in [[top, r], [r, bot], [bot, l], [l, top]]:
		MeshUtil.tri(st, nose, pair[0], pair[1], body_c)
		MeshUtil.tri(st, tail, pair[1], pair[0], body_c)
	# Beak
	var tip := Vector3(0, -0.01, -0.42)
	MeshUtil.tri(st, tip, Vector3(0.02, 0.0, -0.3), Vector3(-0.02, 0.0, -0.3), beak_c)
	MeshUtil.tri(st, tip, Vector3(0.0, -0.03, -0.3), Vector3(0.02, 0.0, -0.3), beak_c)
	# Tail fan
	MeshUtil.tri(st, Vector3(0, 0.02, 0.2), Vector3(0.09, 0.02, 0.42), Vector3(-0.09, 0.02, 0.42), wing_c)
	var body_mesh := st.commit()
	body_mesh.surface_set_material(0, MeshUtil.material())
	var body := MeshInstance3D.new()
	body.mesh = body_mesh
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(body)
	var lw := _wing(-1.0, body_c, wing_c)
	var rw := _wing(1.0, body_c, wing_c)
	root.add_child(lw)
	root.add_child(rw)
	return {"node": root, "lw": lw, "rw": rw, "seed": _rng.randf() * 10.0}


## One wing pivoting at the shoulder: inner part body colour, dark tip.
func _wing(s: float, inner_c: Color, tip_c: Color) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = Vector3(0.06 * s, 0.03, -0.06)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := Vector3(0, 0, -0.08)
	var b := Vector3(0, 0, 0.1)
	var c := Vector3(0.38 * s, 0.03, 0.06)
	var d := Vector3(0.38 * s, 0.03, -0.1)
	var e := Vector3(0.72 * s, 0.0, 0.12)
	MeshUtil.quad(st, a, d, c, b, inner_c)
	MeshUtil.tri(st, d, e, c, tip_c)
	var wing_mesh := st.commit()
	wing_mesh.surface_set_material(0, MeshUtil.material())
	var mi := MeshInstance3D.new()
	mi.mesh = wing_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(mi)
	return pivot
