extends QualityScript
## islands_tour (ticket 66): the boat is placed at rest at four stops in the Calder Islands:
## 200 m outside Blue Lagoon's pass heading in (pass_out), in the lagoon just inside the
## lighthouse motu (lagoon),
## 150 m outside Port Calder's entrance heading in (marina_out), inside its basin facing the
## slips and the town (marina_in), then back outside the pass for the night stills and the clip
## (pass_night). The stills set their own clock. pass_night is marked when NIGHT_STILL_S later
## the most of the pass's flashing lights are on together (their seeded phases are fixed), so
## the night still shows the lights rather than the dark between flashes; lighthouse_night
## likewise for the lighthouse.

const STOP_S: float = 40.0
const PASS_OUT_M: float = 200.0
const NIGHT_STILL_S: float = 4.0  # the pass_night still's offset in the scenario
const NIGHT_SEARCH_S: float = 120.0
const NIGHT_STEP_S: float = 0.05
const LIGHTHOUSE_AFTER_S: float = 32.0  # after the clip

var _stops: Array[Array] = []  # [name, position, heading]
var _i: int = -1
var _night_at: float = 0.0  # sim time to mark pass_night
var _light_at: float = 0.0  # ... and lighthouse_night (the lighthouse on in its still)


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.controls.main_state = BoatControls.MainState.DOWN
	boat.controls.main_hoist = 0.0
	boat.controls.cmd_furl_tap()  # the jib rolled away: the boat lies quietly
	var r: RegionData = world.get("region")
	var bl := IslandShapes.shape(r.island(&"blue_lagoon")) as IslandShapes.AtollShape
	var o3: Vector3 = bl.world.basis * Vector3(bl.pass_dir.x, 0.0, bl.pass_dir.y)
	var o := Vector2(o3.x, o3.z).normalized()
	var ring: float = bl.radius_at(bl.pass_phi) + bl.REEF_OUT
	var pass_out: Vector2 = r.island(&"blue_lagoon").position + o * (ring + PASS_OUT_M)
	var inner: Vector2 = bl.ring_point(bl.north_phi, -bl.REEF_IN - 20.0)  # off the lighthouse motu
	var lagoon: Vector3 = bl.world * Vector3(inner.x, 0.0, inner.y)
	var pc := IslandShapes.shape(r.island(&"port_calder")) as IslandShapes.MarinaShape
	var m_out: Vector2 = pc.world_ab(pc.ENTRANCE.x + 150.0, pc.ENTRANCE.y)
	var m_in: Vector2 = pc.world_ab(125.0, pc.ENTRANCE.y)
	var m_town: Vector2 = pc.world_ab(0.0, 0.0)
	_stops = [
		["pass_out", pass_out, bearing(pass_out, r.island(&"blue_lagoon").position)],
		["lagoon", lagoon_xz(lagoon), bearing(pass_out, lagoon_xz(lagoon))],
		["marina_out", m_out, bearing(m_out, m_in)],
		["marina_in", m_in, bearing(m_in, m_town)],
		["pass_night", pass_out, bearing(pass_out, r.island(&"blue_lagoon").position)],
	]
	_night_at = _best_night_time(r, STOP_S * (_stops.size() - 1), "blue_lagoon_")
	_light_at = _best_night_time(r, _night_at + LIGHTHOUSE_AFTER_S, "blue_lagoon_lighthouse")


## The time from t0 on when the most of Blue Lagoon's lit marks are on NIGHT_STILL_S later.
static func _best_night_time(r: RegionData, t0: float, prefix: String) -> float:
	var lit: Array[MarkData] = []
	for m: MarkData in r.marks:
		if m.light != "" and String(m.id).begins_with(prefix):
			lit.append(m)
	var best_t: float = t0
	var best_n: int = -1
	var t: float = t0
	while t < t0 + NIGHT_SEARCH_S:
		var n: int = 0
		for m: MarkData in lit:
			if LightChar.is_on(m.light, t + NIGHT_STILL_S + Mark.phase_for(m)):
				n += 1
		if n > best_n:
			best_n = n
			best_t = t
		t += NIGHT_STEP_S
	return best_t


static func lagoon_xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func tick(t: float) -> void:
	var k: int = mini(int(t / STOP_S), _stops.size() - 1)
	if k == _stops.size() - 1 and t < _night_at:
		k = _stops.size() - 2  # wait at the marina for the night still's moment
	if k != _i:
		_i = k
		var s: Array = _stops[k]
		teleport(s[1], s[2])
		mark(s[0])
	elif t >= _light_at and not has_mark("lighthouse_night"):
		mark("lighthouse_night")
	elif k == _stops.size() - 1 and t >= _light_at + 20.0:
		finish()
		return
	# Hold the boat where it was placed (no sails, no engine): only the waves move it.
	boat.physics.u *= 0.9
	boat.physics.v *= 0.9
