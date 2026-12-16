extends GutTest
## Issue #66: Colregs.cpa and each collision rule with one case and its mirror.

const KN: float = 0.514444


## A vessel at p (x, z) heading hdg_deg at kn knots.
static func _v(
	p: Vector2, hdg_deg: float, kn: float, kind: Colregs.Kind, tack: int = 0, length: float = 10.0
) -> Dictionary:
	var h: float = deg_to_rad(hdg_deg)
	return {
		"pos": p,
		"vel": Vector2(sin(h), -cos(h)) * kn * KN,
		"heading": h,
		"kind": kind,
		"tack": tack,
		"in_channel": kind == Colregs.Kind.SHIP_IN_CHANNEL,
		"length": length,
	}


func test_cpa_crossing_known_answer() -> void:
	# A goes north at 5 m/s from (0, 1000); B goes west at 5 m/s from (1000, 0): they meet at
	# the origin at t = 200 s.
	var c: Vector2 = Colregs.cpa(Vector2(0, 1000), Vector2(0, -5), Vector2(1000, 0), Vector2(-5, 0))
	assert_almost_eq(c.x, 0.0, 1e-3)
	assert_almost_eq(c.y, 200.0, 1e-3)
	# B 100 m further east: the CPA is 100 / sqrt(2) at t = 210 s.
	c = Colregs.cpa(Vector2(0, 1000), Vector2(0, -5), Vector2(1100, 0), Vector2(-5, 0))
	assert_almost_eq(c.x, 100.0 / sqrt(2.0), 1e-3)
	assert_almost_eq(c.y, 210.0, 1e-3)
	# Already past: negative time.
	c = Colregs.cpa(Vector2(0, -100), Vector2(0, -5), Vector2(0, 100), Vector2(0, 5))
	assert_lt(c.y, 0.0)
	# Same velocity: the distance now.
	c = Colregs.cpa(Vector2.ZERO, Vector2(1, 0), Vector2(30, 40), Vector2(1, 0))
	assert_almost_eq(c.x, 50.0, 1e-4)


func test_overtaking_from_135_gives_way() -> void:
	# Other heads north at 4 kn at the origin; own comes from its 135 deg relative bearing
	# (starboard quarter) at 8 kn on a converging course: own gives way, whatever the types.
	var other: Dictionary = _v(Vector2.ZERO, 0.0, 4.0, Colregs.Kind.SAIL, 1)
	var p := Vector2(sin(deg_to_rad(135.0)), -cos(deg_to_rad(135.0))) * 200.0
	var own: Dictionary = _v(p, 330.0, 8.0, Colregs.Kind.POWER)
	assert_eq(Colregs.rule_role(own, other), Colregs.Role.GIVE_WAY, "overtaker gives way")
	assert_eq(Colregs.rule_role(other, own), Colregs.Role.STAND_ON, "overtaken stands on")
	# A sailboat overtaking a power boat still gives way.
	var own_s: Dictionary = _v(p, 330.0, 8.0, Colregs.Kind.SAIL, 1)
	var other_p: Dictionary = _v(Vector2.ZERO, 0.0, 4.0, Colregs.Kind.POWER)
	assert_eq(Colregs.rule_role(own_s, other_p), Colregs.Role.GIVE_WAY)
	assert_eq(Colregs.rule_role(other_p, own_s), Colregs.Role.STAND_ON)


func test_port_tack_gives_way_to_starboard_tack() -> void:
	# Wind from the north. Own on port tack heading 045 (wind over the port side); other on
	# starboard tack heading 315, crossing ahead.
	var own: Dictionary = _v(Vector2(-300, 300), 45.0, 6.0, Colregs.Kind.SAIL, -1)
	var other: Dictionary = _v(Vector2(300, 300), 315.0, 6.0, Colregs.Kind.SAIL, 1)
	own["wind_from"] = 0.0
	other["wind_from"] = 0.0
	assert_eq(Colregs.role(own, other), Colregs.Role.GIVE_WAY)
	assert_eq(Colregs.role(other, own), Colregs.Role.STAND_ON)


func test_windward_gives_way_same_tack() -> void:
	# Wind from the north, both on starboard tack heading about 270 (a beam reach, the wind
	# over the starboard side). Own 100 m to windward (north) of other: own gives way.
	var own: Dictionary = _v(Vector2(0, -100), 260.0, 6.0, Colregs.Kind.SAIL, 1)
	var other: Dictionary = _v(Vector2(0, 0), 280.0, 6.0, Colregs.Kind.SAIL, 1)
	own["wind_from"] = 0.0
	other["wind_from"] = 0.0
	assert_eq(Colregs.rule_role(own, other), Colregs.Role.GIVE_WAY, "windward gives way")
	assert_eq(Colregs.rule_role(other, own), Colregs.Role.STAND_ON, "leeward stands on")
	# Without a wind in the dicts: the windward side is the side the tack names.
	own.erase("wind_from")
	other.erase("wind_from")
	assert_eq(Colregs.rule_role(own, other), Colregs.Role.GIVE_WAY)
	assert_eq(Colregs.rule_role(other, own), Colregs.Role.STAND_ON)


func test_power_gives_way_to_sail() -> void:
	var own: Dictionary = _v(Vector2(-500, 0), 90.0, 8.0, Colregs.Kind.POWER)
	var other: Dictionary = _v(Vector2(0, 500), 0.0, 8.0, Colregs.Kind.SAIL, 1)
	assert_eq(Colregs.role(own, other), Colregs.Role.GIVE_WAY)
	assert_eq(Colregs.role(other, own), Colregs.Role.STAND_ON)


func test_head_on_power_both_give_way() -> void:
	var own: Dictionary = _v(Vector2(0, 500), 0.0, 8.0, Colregs.Kind.POWER)
	var other: Dictionary = _v(Vector2(3, -500), 180.0, 8.0, Colregs.Kind.POWER)
	assert_eq(Colregs.role(own, other), Colregs.Role.BOTH_GIVE_WAY)
	assert_eq(Colregs.role(other, own), Colregs.Role.BOTH_GIVE_WAY)


func test_crossing_power_from_starboard() -> void:
	# Other on own's starboard bow, crossing from right to left: own gives way.
	var own: Dictionary = _v(Vector2(0, 500), 0.0, 8.0, Colregs.Kind.POWER)
	var other: Dictionary = _v(Vector2(500, 0), 270.0, 8.0, Colregs.Kind.POWER)
	assert_eq(Colregs.role(own, other), Colregs.Role.GIVE_WAY)
	assert_eq(Colregs.role(other, own), Colregs.Role.STAND_ON)


func test_small_sail_gives_way_to_ship_in_channel() -> void:
	var ship: Dictionary = _v(Vector2(0, 500), 0.0, 8.0, Colregs.Kind.SHIP_IN_CHANNEL, 0, 34.0)
	var own: Dictionary = _v(Vector2(-500, 0), 90.0, 8.0, Colregs.Kind.SAIL, 1)
	assert_eq(Colregs.role(own, ship), Colregs.Role.GIVE_WAY, "sail must not impede")
	assert_eq(Colregs.role(ship, own), Colregs.Role.STAND_ON)
	# Outside its channel the ship is a power-driven vessel: power gives way to sail.
	ship["in_channel"] = false
	assert_eq(Colregs.role(own, ship), Colregs.Role.STAND_ON)
	assert_eq(Colregs.role(ship, own), Colregs.Role.GIVE_WAY)


func test_no_role_when_clear_or_far() -> void:
	var own: Dictionary = _v(Vector2(0, 500), 0.0, 8.0, Colregs.Kind.POWER)
	var other: Dictionary = _v(Vector2(500, -300), 270.0, 8.0, Colregs.Kind.POWER)
	assert_eq(Colregs.role(own, other), Colregs.Role.NONE, "CPA over 150 m")
	var far: Dictionary = _v(Vector2(5000, 0), 270.0, 8.0, Colregs.Kind.POWER)
	var own_far: Dictionary = _v(Vector2(0, 5000), 0.0, 8.0, Colregs.Kind.POWER)
	assert_eq(Colregs.role(own_far, far), Colregs.Role.NONE, "TCPA over 6 min")


func test_describe() -> void:
	var own: Dictionary = _v(Vector2(0, 500), 0.0, 8.0, Colregs.Kind.SAIL, 1)
	var other: Dictionary = _v(Vector2(500, 0), 270.0, 8.0, Colregs.Kind.POWER)
	assert_eq(
		Colregs.describe(own, other, Colregs.Role.GIVE_WAY),
		"Give way: power-driven vessel on your starboard bow"
	)
	assert_eq(
		Colregs.describe(own, other, Colregs.Role.STAND_ON), "Stand on: hold your course and speed"
	)
	assert_eq(Colregs.side_text(0.0), "ahead")
	assert_eq(Colregs.side_text(90.0), "starboard beam")
	assert_eq(Colregs.side_text(200.0), "port quarter")
	assert_eq(Colregs.side_text(300.0), "port bow")
	assert_eq(Colregs.side_text(180.0), "astern")


# --- #11: vessels engaged in fishing (Rule 18) ---


func test_sail_gives_way_to_a_vessel_engaged_in_fishing() -> void:
	var fish: Dictionary = _v(Vector2(0, 500), 0.0, 8.0, Colregs.Kind.FISHING, 0, 10.0)
	var own: Dictionary = _v(Vector2(-500, 0), 90.0, 8.0, Colregs.Kind.SAIL, 1)
	assert_eq(Colregs.role(own, fish), Colregs.Role.GIVE_WAY, "sail keeps clear of fishing")
	assert_eq(Colregs.role(fish, own), Colregs.Role.STAND_ON)
	# The tack and the sides do not matter: the sailboat is on the fisher's port side here.
	own["pos"] = Vector2(500, 0)
	own["vel"] = Vector2(-1, 0) * 8.0 * KN
	own["heading"] = deg_to_rad(270.0)
	assert_eq(Colregs.role(own, fish), Colregs.Role.GIVE_WAY)
	assert_eq(Colregs.role(fish, own), Colregs.Role.STAND_ON)


func test_power_gives_way_to_a_vessel_engaged_in_fishing() -> void:
	var fish: Dictionary = _v(Vector2(0, 500), 0.0, 8.0, Colregs.Kind.FISHING, 0, 10.0)
	# Power-driven, and the fishing boat would have been the give-way one by Rule 15.
	var own: Dictionary = _v(Vector2(500, 0), 270.0, 8.0, Colregs.Kind.POWER)
	assert_eq(Colregs.role(own, fish), Colregs.Role.GIVE_WAY)
	assert_eq(Colregs.role(fish, own), Colregs.Role.STAND_ON)


func test_two_fishing_boats_follow_the_crossing_rule() -> void:
	var a: Dictionary = _v(Vector2(0, 500), 0.0, 8.0, Colregs.Kind.FISHING)
	var b: Dictionary = _v(Vector2(500, 0), 270.0, 8.0, Colregs.Kind.FISHING)
	assert_eq(Colregs.role(a, b), Colregs.Role.GIVE_WAY, "the other is on a's starboard side")
	assert_eq(Colregs.role(b, a), Colregs.Role.STAND_ON)


func test_the_warning_names_a_vessel_engaged_in_fishing_and_the_rule() -> void:
	var own: Dictionary = _v(Vector2(0, 500), 0.0, 6.0, Colregs.Kind.SAIL, 1)
	var fish: Dictionary = _v(Vector2(500, 0), 270.0, 3.0, Colregs.Kind.FISHING)
	assert_eq(Colregs.kind_text(fish), "vessel engaged in fishing")
	assert_eq(
		Colregs.describe(own, fish, Colregs.Role.GIVE_WAY),
		(
			"Give way: vessel engaged in fishing on your starboard bow. "
			+ "Rule 18: keep clear of a vessel engaged in fishing"
		)
	)
	fish["name"] = "Kittiwake"
	assert_eq(Colregs.kind_text(fish), "Kittiwake (vessel engaged in fishing)")
	var text: String = CollisionWarning.course_text(own, fish, 90.0)
	assert_string_contains(text, "vessel engaged in fishing")
	# A power-driven boat, not fishing, still reads as before.
	fish["kind"] = Colregs.Kind.POWER
	fish.erase("name")
	assert_eq(
		Colregs.describe(own, fish, Colregs.Role.GIVE_WAY),
		"Give way: power-driven vessel on your starboard bow"
	)
