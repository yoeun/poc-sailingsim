extends GutTest
## Issue #107: the calm sea's ripple texture and the wind field the cat's-paws read.


func _cfg() -> WaterConfig:
	var c := WaterConfig.new()
	c.gust_samples_per_frame = 1000  # one tick fills a pass
	return c


func _fill(d: SeaDetail, w: Wind, center: Vector2) -> void:
	for i: int in 100:
		if d.tick(w, center, 0.0):
			return
	fail_test("the wind field never finished a pass")


func test_ripple_texture_is_mipmapped_slopes_centred_on_flat() -> void:
	var tex: ImageTexture = SeaDetail.ripple_texture()
	var img: Image = SeaDetail.ripple_image()
	assert_eq(img.get_width(), SeaDetail.RIPPLE_SIZE)
	assert_true(img.has_mipmaps(), "mipmaps flatten the ripples with distance")
	var sum := Vector2.ZERO
	var count: int = 0
	var lo: float = 1.0
	var hi: float = 0.0
	for y: int in range(0, img.get_height(), 4):
		for x: int in range(0, img.get_width(), 4):
			var c: Color = img.get_pixel(x, y)
			sum += Vector2(c.r, c.g)
			count += 1
			lo = minf(lo, c.r)
			hi = maxf(hi, c.r)
	sum /= float(count)
	assert_almost_eq(sum.x, 0.5, 0.03, "a tiling surface has no mean slope")
	assert_almost_eq(sum.y, 0.5, 0.03)
	assert_gt(hi - lo, 0.5, "the slopes use the range")
	assert_same(SeaDetail.ripple_texture(), tex, "built once")


func test_open_water_factor_is_one() -> void:
	var w := Wind.new(7, 0.0, 6.0, 0.0)  # no gustiness: no speed swell either
	var d := SeaDetail.new(_cfg(), 8)
	_fill(d, w, Vector2(100.0, -40.0))
	assert_true(d.ready)
	var img: Image = d.factor_img
	for y: int in 8:
		for x: int in 8:
			assert_almost_eq(img.get_pixel(x, y).r, 1.0, 0.01)
	assert_almost_eq(d.base_mps, 6.0, 1e-4)
	assert_almost_eq(d.wind_to.y, 1.0, 1e-4, "wind from the north goes south (+z)")


func test_lee_and_squall_fields_show_in_the_factor() -> void:
	var w := Wind.new(7, 0.0, 6.0, 0.0)
	# east half sheltered (x 0.5), west half accelerated (x 1.5)
	w.extra_fields.append(
		func(p: Vector2, _t: float, v: Vector2) -> Vector2: return v * (0.5 if p.x > 0.0 else 1.5)
	)
	var d := SeaDetail.new(_cfg(), 8)
	_fill(d, w, Vector2.ZERO)
	var img: Image = d.factor_img
	assert_almost_eq(img.get_pixel(7, 3).r, 0.5, 0.01, "lee")
	assert_almost_eq(img.get_pixel(0, 3).r, 1.5, 0.01, "acceleration")


func test_gust_profile_follows_wind_gust_at() -> void:
	var w := Wind.new(11, 1.0, 7.0, 1.0)
	w.step(30.0)
	var c := _cfg()
	var d := SeaDetail.new(c, 4)
	_fill(d, w, Vector2.ZERO)
	var img: Image = d.profile_img
	var n: int = c.gust_profile_n
	var length: float = d.profile_length()
	var any: bool = false
	for i: int in n:
		var s: float = (float(i) + 0.5) / float(n) * length - 0.5 * length
		var g: float = w.gust_at(d.origin + d.wind_to * s)
		assert_almost_eq(img.get_pixel(i, 0).r, g, 0.01)
		any = any or g > 0.02
	assert_true(any, "some gusts in the profile")


func test_no_wind_no_gusts() -> void:
	var w := Wind.new(11, 0.0, 0.0, 1.0)
	var d := SeaDetail.new(_cfg(), 4)
	_fill(d, w, Vector2.ZERO)
	var img: Image = d.profile_img
	for i: int in img.get_width():
		assert_eq(img.get_pixel(i, 0).r, 0.0)


func test_one_pass_spreads_over_frames() -> void:
	var c := WaterConfig.new()
	c.gust_samples_per_frame = 16
	var d := SeaDetail.new(c, 8)
	var w := Wind.new(7, 0.0, 6.0)
	var frames: int = 0
	while not d.tick(w, Vector2.ZERO, 0.0):
		frames += 1
		assert_lt(frames, 10)
	assert_eq(frames, 3, "64 samples at 16 a frame: done on the 4th tick")
