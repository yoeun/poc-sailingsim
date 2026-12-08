extends GutTest
## Ticket 20: TrackRecorder keeps a point every 20 m and the last 5 nm.


func test_spacing() -> void:
	var t := TrackRecorder.new()
	for i: int in 10001:  # 1,000 m in 0.1 m steps
		t.update(Vector2(0.1 * i, 0.0))
	assert_almost_eq(t.points.size(), 50, 1)


func test_keeps_last_five_nm() -> void:
	var t := TrackRecorder.new()
	for i: int in 12001:  # 12 km in 1 m steps
		t.update(Vector2(0.0, -1.0 * i))
	var kept: float = 0.0
	for i: int in range(1, t.points.size()):
		kept += t.points[i - 1].distance_to(t.points[i])
	assert_almost_eq(kept, TrackRecorder.MAX_M, 20.0)
	assert_almost_eq(t.points[-1].y, -12000.0, 20.0)
	t.clear()
	assert_eq(t.points.size(), 0)
