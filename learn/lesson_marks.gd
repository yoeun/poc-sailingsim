class_name LessonMarks
extends RefCounted
## Temporary lesson objects (ticket 64): yellow practice marks to round (ticket 66's practice mark
## look, a MarkData of kind PRACTICE in the world's MarksLayer so it bobs and lights like the
## region's own) and white numbered spot floats (C8's anchoring spots). Both live under the
## World, so they go with the lesson's World.

const FLOAT_R: float = 0.6
const FLOAT_H: float = 0.6
const BOARD_PX: int = 160
const WHITE := Color(0.95, 0.95, 0.92)


## A yellow practice mark at pos (world x, z), named id.
static func spawn_practice(world: Node, id: StringName, pos: Vector2) -> Node3D:
	var d := MarkData.new()
	d.id = id
	d.kind = MarkData.Kind.PRACTICE
	d.position = pos
	d.label = ""
	var layer: MarksLayer = world.get(&"marks_layer") as MarksLayer if world != null else null
	var cfg: MarksConfig = layer.cfg if layer != null and layer.cfg != null else MarksConfig.new()
	var m: Mark = Mark.new().setup(d, cfg, 0.0)
	if layer != null:
		layer.add_child(m)
		layer.marks.append(m)
	elif world != null:
		world.add_child(m)
	return m


## A white float with a big number board ("1", "2", "3") at pos.
static func spawn_spot_float(world: Node, label: String, pos: Vector2) -> Node3D:
	var root := Node3D.new()
	root.name = "SpotFloat" + label
	root.position = Vector3(pos.x, 0.0, pos.y)
	var body := CylinderMesh.new()
	body.top_radius = FLOAT_R
	body.bottom_radius = FLOAT_R
	body.height = FLOAT_H
	body.radial_segments = 10
	root.add_child(HullMesh.flat(body, WHITE, Vector3(0.0, FLOAT_H * 0.3, 0.0)))
	var pole := CylinderMesh.new()
	pole.top_radius = 0.04
	pole.bottom_radius = 0.04
	pole.height = 2.4
	root.add_child(HullMesh.flat(pole, Color(0.2, 0.2, 0.22), Vector3(0.0, 1.6, 0.0)))
	var board := Label3D.new()
	board.name = "Number"
	board.text = label
	board.font_size = BOARD_PX
	board.pixel_size = 0.014
	board.outline_size = 24
	board.modulate = Color(0.08, 0.08, 0.1)
	board.outline_modulate = WHITE
	board.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	board.position = Vector3(0.0, 3.2, 0.0)
	root.add_child(board)
	if world != null:
		world.add_child(root)
	return root
