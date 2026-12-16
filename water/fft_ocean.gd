class_name FftOcean
extends Node3D
## The FFT backend's visible sea (#5): GodotOceanWaves' compute pipeline (vendored in
## addons/ocean_waves/) run every frame at Waves.time for each cascade of FftBackend, a near
## grid that follows the camera, and the Gerstner far ring for the horizon. The compute
## dispatch follows GodotOceanWaves' wave_generator.gd. Without a RenderingDevice (headless,
## Compatibility renderer) it draws only the far ring.

const SHADER: Shader = preload("res://water/fft_ocean.gdshader")
const FAR_SHADER: Shader = preload("res://shaders/ocean.gdshader")
const COMPUTE_DIR := "res://addons/ocean_waves/shaders/compute/"
const FAR_HOLE_RADIUS_M: float = 290.0
const FAR_SEGMENTS: int = 64
const FAR_Y: float = -0.05
const MAX_CASCADES: int = 8

var grid_cells: int = 200  # per side
var size_m: float = 600.0
var far_radius_m: float = 20000.0
var follow_target: Node3D

var _backend: FftBackend
var _near: MeshInstance3D
var _far: MeshInstance3D
var _mat: ShaderMaterial
var _far_mat: ShaderMaterial
var _ctx: RenderingContext
var _pipe: Dictionary = {}
var _desc: Dictionary = {}
var _map_size: int = 0
var _layers: int = 0
var _disp_tex := Texture2DArrayRD.new()
var _norm_tex := Texture2DArrayRD.new()
var _spec_version: int = -1
var _spec_norm: float = 0.0


func _init(backend: FftBackend = null) -> void:
	_backend = backend


func _ready() -> void:
	process_priority = -100
	if _backend == null:
		_backend = Waves.backend() as FftBackend
	_far_mat = ShaderMaterial.new()
	_far_mat.shader = FAR_SHADER
	_far_mat.set_shader_parameter("far", true)
	_far_mat.render_priority = -1  # see-through water: drawn before the wake and spray
	_far = MeshInstance3D.new()
	_far.name = "Far"
	_far.mesh = GerstnerOcean.build_ring(FAR_HOLE_RADIUS_M, far_radius_m, FAR_SEGMENTS)
	_far.material_override = _far_mat
	_far.position.y = FAR_Y
	_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_far)
	if _backend == null or RenderingServer.get_rendering_device() == null:
		return
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.render_priority = -1
	var plane := PlaneMesh.new()
	plane.size = Vector2(size_m, size_m)
	plane.subdivide_width = grid_cells - 1
	plane.subdivide_depth = grid_cells - 1
	_near = MeshInstance3D.new()
	_near.name = "Near"
	_near.mesh = plane
	_near.material_override = _mat
	_near.extra_cull_margin = 40.0
	_near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_near)


## Rebuilds the near grid with n cells per side (graphics setting, #77).
func set_grid_cells(n: int) -> void:
	grid_cells = maxi(n, 2)
	if _near == null:
		return
	var plane := PlaneMesh.new()
	plane.size = Vector2(size_m, size_m)
	plane.subdivide_width = grid_cells - 1
	plane.subdivide_depth = grid_cells - 1
	_near.mesh = plane


## Region maps for the shaders (RegionLoader.ocean_params()).
func set_region_maps(params: Dictionary) -> void:
	for m: ShaderMaterial in [_mat, _far_mat]:
		if m == null:
			continue
		for k: String in params:
			m.set_shader_parameter(k, params[k])


func _process(delta: float) -> void:
	var step: float = size_m / float(grid_cells)
	if follow_target != null:
		var t: Vector3 = follow_target.global_position
		var x: float = roundf(t.x / step) * step
		var z: float = roundf(t.z / step) * step
		if _near != null:
			_near.global_position = Vector3(x, Waves.tide_m, z)  # #69: the tide lifts the sea
		_far.global_position = Vector3(x, FAR_Y + Waves.tide_m, z)
	if _backend == null:
		return
	_update_far()
	if _near != null:
		update_gpu(delta)


## Runs the compute pipeline for every cascade at Waves.time and updates the material.
func update_gpu(delta: float) -> void:
	var c: WaterConfig = Waves.cfg()
	var n: float = _backend.norm()
	var cascades: Array[FftSpectrum.Params] = _backend.cascades
	if cascades.is_empty():
		return
	if _ctx == null or _map_size != c.fft_map_size or _layers < cascades.size():
		_init_gpu(c.fft_map_size, cascades.size())
	var regen: bool = (
		_spec_version != _backend.spectrum_version or absf(n / maxf(_spec_norm, 1e-9) - 1.0) > 0.002
	)
	_spec_version = _backend.spectrum_version
	_spec_norm = n
	var grow: float = delta * c.fft_foam_amount * 7.5
	var decay: float = delta * maxf(0.5, 10.0 - c.fft_foam_amount) * 1.15
	var list: int = _ctx.compute_list_begin()
	for i in cascades.size():
		var p: FftSpectrum.Params = cascades[i]
		if regen:
			# alpha scales the spectrum's energy: n^2 makes heights, slopes and foam follow Hs
			(
				_pipe
				. spectrum_compute
				. call(
					_ctx,
					list,
					_pc(
						[
							p.seed.x,
							p.seed.y,
							p.tile_m,
							p.tile_m,
							p.alpha * n * n,
							p.omega_p,
							p.wind_mps,
							p.angle,
							p.depth_m,
							p.swell,
							p.detail,
							p.spread,
							i,
						]
					)
				)
			)
		_pipe.spectrum_modulate.call(
			_ctx, list, _pc([p.tile_m, p.tile_m, p.depth_m, Waves.time, i])
		)
		var fft_pc: PackedByteArray = _pc([i])
		_pipe.fft_compute.call(_ctx, list, fft_pc)
		_pipe.transpose.call(_ctx, list, fft_pc)
		_ctx.compute_list_add_barrier(list)
		_pipe.fft_compute.call(_ctx, list, fft_pc)
		_pipe.fft_unpack.call(_ctx, list, _pc([i, c.fft_whitecap, grow, decay]))
		_ctx.compute_list_add_barrier(list)
	_ctx.compute_list_end()
	_update_material(c, cascades.size())


func _update_material(c: WaterConfig, count: int) -> void:
	var scales := PackedVector4Array()
	scales.resize(MAX_CASCADES)
	for i in count:
		var ds: float = c.fft_displacement_scale[i] if i < c.fft_displacement_scale.size() else 1.0
		var ns: float = c.fft_normal_scale[i] if i < c.fft_normal_scale.size() else 1.0
		var inv: float = 1.0 / _backend.cascades[i].tile_m
		scales[i] = Vector4(inv, inv, ds, ns)
	var beta: float = FftBackend.tile_angle(Waves.sea_dir)
	_mat.set_shader_parameter("num_cascades", count)
	_mat.set_shader_parameter("map_scales", scales)
	_mat.set_shader_parameter("tile_rot", Vector2(cos(beta), sin(beta)))
	_mat.set_shader_parameter("displacements", _disp_tex)
	_mat.set_shader_parameter("normals", _norm_tex)
	var comps: Array[Vector4] = _backend.components()
	if not comps.is_empty():
		_mat.set_shader_parameter("peak_wavelength_m", comps[0].w)


## The far ring uses the Gerstner shader's flat far mode with the four largest FFT waves.
func _update_far() -> void:
	var dirs := PackedVector2Array()
	var amps := PackedFloat32Array()
	var lens := PackedFloat32Array()
	var comps: Array[Vector4] = _backend.components()
	for i in 4:
		if i < comps.size():
			dirs.append(Vector2(comps[i].x, comps[i].y))
			amps.append(comps[i].z)
			lens.append(comps[i].w)
		else:
			dirs.append(Vector2(0, 1))
			amps.append(0.0)
			lens.append(1.0)
	_far_mat.set_shader_parameter("wave_dirs", dirs)
	_far_mat.set_shader_parameter("wave_amp", amps)
	_far_mat.set_shader_parameter("wave_len", lens)
	var rates: Array[PackedFloat32Array] = GerstnerOcean.wave_rates(lens)
	_far_mat.set_shader_parameter("wave_k", rates[0])
	_far_mat.set_shader_parameter("wave_omega", rates[1])
	_far_mat.set_shader_parameter("time", Waves.time)


func _init_gpu(map_size: int, count: int) -> void:
	_free_gpu()
	_map_size = map_size
	_layers = maxi(2, count)  # a one-layer texture array would not be an array
	_ctx = RenderingContext.create(RenderingServer.get_rendering_device())
	var sh_spec: RID = _ctx.load_shader(COMPUTE_DIR + "spectrum_compute.glsl")
	var sh_bfly: RID = _ctx.load_shader(COMPUTE_DIR + "fft_butterfly.glsl")
	var sh_mod: RID = _ctx.load_shader(COMPUTE_DIR + "spectrum_modulate.glsl")
	var sh_fft: RID = _ctx.load_shader(COMPUTE_DIR + "fft_compute.glsl")
	var sh_tr: RID = _ctx.load_shader(COMPUTE_DIR + "transpose.glsl")
	var sh_unp: RID = _ctx.load_shader(COMPUTE_DIR + "fft_unpack.glsl")
	var dims := Vector2i(map_size, map_size)
	var stages: int = int(round(log(map_size) / log(2.0)))
	var rgba16: int = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	var use_out: int = (
		RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		| RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	)
	_desc.spectrum = _ctx.create_texture(
		dims,
		rgba16,
		RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT,
		_layers
	)
	_desc.butterfly = _ctx.create_storage_buffer(stages * map_size * 16)
	_desc.fft = _ctx.create_storage_buffer(_layers * map_size * map_size * 4 * 2 * 2 * 4)
	_desc.disp = _ctx.create_texture(dims, rgba16, use_out, _layers)
	_desc.normal = _ctx.create_texture(dims, rgba16, use_out, _layers)
	# One uniform set per pipeline: Godot 4.7 checks each set against its own shader's access
	# flags (readonly/writeonly), so the GodotOceanWaves sharing of sets fails there.
	var spec: RenderingContext.Descriptor = _desc.spectrum
	var bfly: RenderingContext.Descriptor = _desc.butterfly
	var fft: RenderingContext.Descriptor = _desc.fft
	var g16: int = map_size / 16
	_pipe.spectrum_compute = _ctx.create_pipeline(
		[g16, g16, 1], [_ctx.create_descriptor_set([spec], sh_spec, 0)], sh_spec
	)
	_pipe.spectrum_modulate = _ctx.create_pipeline(
		[g16, g16, 1],
		[
			_ctx.create_descriptor_set([spec], sh_mod, 0),
			_ctx.create_descriptor_set([fft], sh_mod, 1)
		],
		sh_mod
	)
	_pipe.fft_butterfly = _ctx.create_pipeline(
		[map_size / 2 / 64, stages, 1], [_ctx.create_descriptor_set([bfly], sh_bfly, 0)], sh_bfly
	)
	_pipe.fft_compute = _ctx.create_pipeline(
		[1, map_size, 4], [_ctx.create_descriptor_set([bfly, fft], sh_fft, 0)], sh_fft
	)
	_pipe.transpose = _ctx.create_pipeline(
		[map_size / 32, map_size / 32, 4],
		[_ctx.create_descriptor_set([bfly, fft], sh_tr, 0)],
		sh_tr
	)
	_pipe.fft_unpack = (
		_ctx
		. create_pipeline(
			[g16, g16, 1],
			[
				_ctx.create_descriptor_set([_desc.disp, _desc.normal], sh_unp, 0),
				_ctx.create_descriptor_set([fft], sh_unp, 1),
			],
			sh_unp
		)
	)
	var list: int = _ctx.compute_list_begin()
	_pipe.fft_butterfly.call(_ctx, list)
	_ctx.compute_list_end()
	_disp_tex.texture_rd_rid = _desc.disp.rid
	_norm_tex.texture_rd_rid = _desc.normal.rid
	_spec_version = -1


## Layer l of the displacement map read back to the CPU (tests and the readback check only).
func read_displacement_layer(layer: int) -> Image:
	if _ctx == null:
		return null
	var data: PackedByteArray = _ctx.device.texture_get_data(_desc.disp.rid, layer)
	return Image.create_from_data(_map_size, _map_size, false, Image.FORMAT_RGBAH, data)


## Push constant bytes, exactly 4 per value (Godot 4.7 rejects the padded size
## RenderingContext.create_push_constant makes).
static func _pc(data: Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(data.size() * 4)
	for i in data.size():
		if typeof(data[i]) == TYPE_INT:
			out.encode_s32(i * 4, data[i])
		else:
			out.encode_float(i * 4, data[i])
	return out


func _free_gpu() -> void:
	_disp_tex.texture_rd_rid = RID()
	_norm_tex.texture_rd_rid = RID()
	if _ctx != null:
		_ctx.free()
		_ctx = null
	_pipe.clear()
	_desc.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_free_gpu()
