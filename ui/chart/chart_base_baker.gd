class_name ChartBaseBaker
extends RefCounted
## Renders the chart's static base layer (depth bands, land, coastline, contours, coral and rock
## crosses: shaders/chart_base.gdshader) once per region load into one texture atlas covering
## the whole region at ATLAS_M_PER_PX (ticket 20). Every chart view (the round depth chart, the
## full chart, the anchoring zoom) draws this one texture, so a shoal is in the same place in all.
## Without a rendering device (headless runs) there is no atlas: views draw the live layers only.

const ATLAS_M_PER_PX := 4.0  # spec M10: 8 km -> 2,000 x 2,000
const SHADER := preload("res://shaders/chart_base.gdshader")

static var last_bake_ms: float = 0.0
static var _cache: ImageTexture
static var _cache_region: RegionData


## The atlas for the loaded region (Seabed.region), baked on first use; null without a region or
## a rendering device.
static func atlas_for(region: RegionData, host: Node) -> ImageTexture:
	if region == null or not Seabed.has_region():
		return null
	if _cache_region != region:
		_cache_region = region
		_cache = bake(region, host)
	return _cache


## Forgets the cached atlas (region unload, tests).
static func clear_cache() -> void:
	_cache = null
	_cache_region = null


## True when this process can render (not the headless display server).
static func can_render() -> bool:
	return DisplayServer.get_name() != "headless"


## Saves the loaded region's atlas as a full-resolution PNG (debug menu, quality scenario);
## returns the path, or "" when there is no atlas.
static func save_png(path: String, host: Node) -> String:
	var tex: ImageTexture = atlas_for(Seabed.region, host)
	if tex == null:
		return ""
	var img: Image = tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	return path if img.save_png(path) == OK else ""


## Renders region's base layer from the Seabed maps (region must be the loaded one) into an
## ImageTexture with mipmaps (BC1 where supported). host: a node in the tree to hang the
## SubViewport on for the one frame it renders.
static func bake(region: RegionData, host: Node) -> ImageTexture:
	if not can_render() or host == null or not host.is_inside_tree() or not Seabed.has_region():
		return null
	var t0: int = Time.get_ticks_usec()  # bake time report only
	var size := Vector2i(
		roundi(region.size_m.x / ATLAS_M_PER_PX), roundi(region.size_m.y / ATLAS_M_PER_PX)
	)
	var vp := SubViewport.new()
	vp.size = size
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var rect := ColorRect.new()
	rect.size = Vector2(size)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	_set_uniforms(mat, Vector2(size))
	rect.material = mat
	vp.add_child(rect)
	host.add_child(vp)
	# The ColorRect's own draw is deferred to the end of the frame: put its quad in now.
	RenderingServer.canvas_item_add_rect(
		rect.get_canvas_item(), Rect2(Vector2.ZERO, rect.size), Color.WHITE
	)
	RenderingServer.force_draw(false)
	var img: Image = vp.get_texture().get_image()
	host.remove_child(vp)
	vp.queue_free()
	if img == null or img.is_empty():
		push_warning("ChartBaseBaker: the base layer did not render")
		return null
	img.convert(Image.FORMAT_RGB8)
	img.generate_mipmaps()
	if RenderingServer.get_rendering_device() != null and OS.has_feature("pc"):
		img.compress(Image.COMPRESS_S3TC)
	var tex := ImageTexture.create_from_image(img)
	last_bake_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	print("Chart base baked: %d x %d px in %.0f ms" % [size.x, size.y, last_bake_ms])
	return tex


static func _set_uniforms(mat: ShaderMaterial, size: Vector2) -> void:
	var g: Vector2i = Seabed.grid_size()
	var codes: PackedByteArray = Seabed.bottom_grid()
	mat.set_shader_parameter(&"depth_tex", Seabed.depth_texture())
	mat.set_shader_parameter(&"grid_size", Vector2(g))
	mat.set_shader_parameter(
		&"code_tex",
		ImageTexture.create_from_image(
			Image.create_from_data(g.x, g.y, false, Image.FORMAT_L8, codes)
		)
	)
	mat.set_shader_parameter(&"atlas_px", size)
	mat.set_shader_parameter(&"datum_m", Seabed.datum_m())
	mat.set_shader_parameter(&"sand_max_m", ChartStyle.SAND_MAX_M)
	mat.set_shader_parameter(&"grid_px", ChartStyle.HAZARD_GRID_PX)
	for i: int in ChartStyle.BANDS.size():
		mat.set_shader_parameter(StringName("band%d" % i), ChartStyle.BANDS[i])
	mat.set_shader_parameter(&"sand_color", ChartStyle.LAND_SAND)
	mat.set_shader_parameter(&"veg_color", ChartStyle.LAND_VEG)
	mat.set_shader_parameter(&"coast_color", ChartStyle.COAST)
	mat.set_shader_parameter(&"contour_color", ChartStyle.CONTOUR)
	mat.set_shader_parameter(&"hazard_color", ChartStyle.HAZARD)
