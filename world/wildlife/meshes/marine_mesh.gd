class_name MarineMesh
extends RefCounted
## The sea animals' low-poly meshes (#115): models made in Blender (sources and build scripts in
## tools/wildlife/), loaded from assets/wildlife/, each with a near and a far version. Metres,
## nose toward −Z, Y up. Markings (white bellies, eye patches, fin tips, shell plates) are a
## pattern texture that the near and the far mesh share; the manta and the reef fish carry vertex
## colours instead (stored linear). shaders/swim.gdshader multiplies the two, shades the faces
## flat and bends the body. swim_uniforms() gives the matching shader uniforms per species.

enum Kind {FUSILIER, YELLOW_TANG, DOLPHIN, TURTLE, MANTA, SHARK, HUMPBACK, SEAL, ORCA, SEAL_HAULED}

## Orca variants (#27): the adult male's tall fin, the females' and young's shorter curved one.
const VARIANT_MALE: int = 0
const VARIANT_FEMALE: int = 1

const DIR: String = "res://assets/wildlife/"
## Model file per kind (one per variant); the far version adds "_far".
const FILES: Dictionary = {
	Kind.FUSILIER: ["fusilier"],
	Kind.YELLOW_TANG: ["yellow_tang"],
	Kind.DOLPHIN: ["dolphin"],
	Kind.TURTLE: ["turtle"],
	Kind.MANTA: ["manta"],
	Kind.SHARK: ["reef_shark"],
	Kind.HUMPBACK: ["humpback"],
	Kind.SEAL: ["seal"],
	Kind.ORCA: ["orca_male", "orca_female"],
	Kind.SEAL_HAULED: ["seal_hauled"],
}
## Pattern texture per kind (one per variant); kinds not listed use their vertex colours only.
const PATTERNS: Dictionary = {
	Kind.DOLPHIN: ["dolphin_pattern"],
	Kind.TURTLE: ["turtle_pattern"],
	Kind.SHARK: ["reef_shark_pattern"],
	Kind.HUMPBACK: ["humpback_pattern"],
	Kind.SEAL: ["seal_pattern"],
	Kind.ORCA: ["orca_male_pattern", "orca_female_pattern"],
	Kind.SEAL_HAULED: ["seal_pattern"],
}
## Body length (m) per kind at scale 1 (the manta: its wingspan).
const LENGTH_M: Dictionary = {
	Kind.FUSILIER: 0.12,
	Kind.YELLOW_TANG: 0.12,
	Kind.DOLPHIN: 2.5,
	Kind.TURTLE: 1.0,
	Kind.MANTA: 4.0,
	Kind.SHARK: 1.6,
	Kind.HUMPBACK: 13.0,
	Kind.SEAL: 1.6,
	Kind.ORCA: 7.0,
	Kind.SEAL_HAULED: 1.6,
}
## Camera distance (m) where an animal switches from its near mesh to its far one (beyond the
## telephoto stills' distances). The reef fish switch per school: FishSchools.FAR_M.
const LOD_SWITCH_M: Dictionary = {
	Kind.DOLPHIN: 120.0,
	Kind.TURTLE: 60.0,
	Kind.MANTA: 150.0,
	Kind.SHARK: 60.0,
	Kind.SEAL: 150.0,
	Kind.SEAL_HAULED: 400.0,
	Kind.ORCA: 450.0,
	Kind.HUMPBACK: 600.0,
}
## The LOD switch's fade margin, as a share of the switch distance.
const LOD_MARGIN: float = 0.05
## Triangle budgets per kind: [near max, far max].
const TRIANGLES: Dictionary = {
	Kind.FUSILIER: [90, 12],
	Kind.YELLOW_TANG: [90, 12],
	Kind.DOLPHIN: [300, 140],
	Kind.TURTLE: [350, 80],
	Kind.MANTA: [360, 100],
	Kind.SHARK: [330, 150],
	Kind.SEAL: [250, 100],
	Kind.SEAL_HAULED: [250, 100],
	Kind.ORCA: [300, 140],
	Kind.HUMPBACK: [350, 150],
}

## Swim modes of shaders/swim.gdshader.
const MODE_LATERAL: int = 0
const MODE_VERTICAL: int = 1
const MODE_FLAP: int = 2

static var _arrays: Dictionary = {}  # file name -> the model's surface arrays at scale 1


## shaders/swim.gdshader uniforms matching the mesh: mode, body_len, amp, waves, half_span,
## flap_start.
static func swim_uniforms(kind: Kind, scale: float = 1.0) -> Dictionary:
	var length: float = float(LENGTH_M[kind]) * scale
	match kind:
		Kind.FUSILIER, Kind.YELLOW_TANG:
			return _u(MODE_LATERAL, length, 0.12, 0.9, 0.0, 0.0)
		Kind.DOLPHIN:
			return _u(MODE_VERTICAL, length, 0.06, 0.6, 0.0, 0.0)
		Kind.TURTLE:
			return _u(MODE_FLAP, length, 0.5, 0.6, length * 0.572, length * 0.2)
		Kind.MANTA:
			return _u(MODE_FLAP, length, 0.22, 0.8, length * 0.5, length * 0.07)
		Kind.SHARK:
			return _u(MODE_LATERAL, length, 0.09, 0.8, 0.0, 0.0)
		Kind.SEAL, Kind.SEAL_HAULED:
			return _u(MODE_LATERAL, length, 0.07, 0.6, 0.0, 0.0)
		Kind.ORCA:
			return _u(MODE_VERTICAL, length, 0.05, 0.6, 0.0, 0.0)
	return _u(MODE_VERTICAL, length, 0.05, 0.5, 0.0, 0.0)


static func _u(
	mode: int, length: float, amp: float, waves: float, span: float, start: float
) -> Dictionary:
	return {
		"mode": mode,
		"body_len": length,
		"amp": amp,
		"waves": waves,
		"half_span": maxf(span, 0.001),
		"flap_start": start,
	}


## The near mesh. variant: VARIANT_MALE or VARIANT_FEMALE (orcas only).
static func build(kind: Kind, scale: float = 1.0, variant: int = VARIANT_MALE) -> ArrayMesh:
	return _load(String(FILES[kind][variant]), scale)


## The far version: the same size and pattern, fewer triangles.
static func build_far(kind: Kind, scale: float = 1.0, variant: int = VARIANT_MALE) -> ArrayMesh:
	return _load(String(FILES[kind][variant]) + "_far", scale)


## The markings, for the swim shader's `pattern` (null: vertex colours only).
static func pattern(kind: Kind, variant: int = VARIANT_MALE) -> Texture2D:
	if not PATTERNS.has(kind):
		return null
	return load(DIR + String(PATTERNS[kind][variant]) + ".png") as Texture2D


## The matte coat of the hauled-out seals (Shaw Rocks, the weather buoy), near and far.
static func seal_coat() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = pattern(Kind.SEAL_HAULED)
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9  # #27: no sun sheen washing it out on the rock
	mat.metallic_specular = 0.1
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


## A new mesh from the model file, its vertices times `scale`.
static func _load(file: String, scale: float) -> ArrayMesh:
	if not _arrays.has(file):
		var root: Node = (load(DIR + file + ".glb") as PackedScene).instantiate()
		var found: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
		_arrays[file] = (found[0] as MeshInstance3D).mesh.surface_get_arrays(0)
		root.free()
	var arr: Array = (_arrays[file] as Array).duplicate()
	if scale != 1.0:
		var verts: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
		for i: int in verts.size():
			verts[i] *= scale
		arr[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


## Draws `near` up to switch_m (camera distance) and `far` beyond it (to far_end_m, 0 = no end),
## fading over a short margin (#27).
static func set_lod(
	near: GeometryInstance3D, far: GeometryInstance3D, switch_m: float, far_end_m: float = 0.0
) -> void:
	var margin: float = switch_m * LOD_MARGIN
	near.visibility_range_end = switch_m
	near.visibility_range_end_margin = margin
	near.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	far.visibility_range_begin = switch_m
	far.visibility_range_begin_margin = margin
	far.visibility_range_end = far_end_m
	far.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


static func triangle_count(mesh: ArrayMesh) -> int:
	return mesh.surface_get_array_index_len(0) / 3
