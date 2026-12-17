class_name FirstPersonRig
extends Node3D
## First-person helm view (#63). The eye is fixed behind the wheel, seated (#6: the boat type's
## helm_eye_height_m above the cockpit well's sole, below the boom), on the windward side; it
## crosses over 0.8 s after a tack or jibe (once the heel has been past 5 deg on the new side for
## 0.8 s). The right stick (or right mouse drag) turns the head only. R3 tap eases back to ahead.
## The telltale view (#6; toggled by T, or by an R3 / C hold, through CameraRig): the eye leaves
## the helm for a point out to windward and aft of the jib's 25% telltale pair, looking across the
## jib's face, the field of view narrows and CameraRig fades the mainsail, mast, boom and stays
## (telltale_blend); leaving it eases back to the helm and the look from before. The camera
## follows the boat's heave and pitch fully and rolls with the configured share of the heel.
## CameraRig owns the Camera3D and delegates to this node in
## ViewMode.FIRST_PERSON.

const YAW_LIMIT := deg_to_rad(160)
const PITCH_MIN := deg_to_rad(-45)
const PITCH_MAX := deg_to_rad(70)
const YAW_RATE := deg_to_rad(180)  # rad/s at full deflection
const PITCH_RATE := deg_to_rad(120)
const EXPO := 1.6
const DEAD_ZONE := 0.12
const AHEAD_PITCH := deg_to_rad(-6)
## #6: "ahead" is turned this far to the windward side (negative: to leeward). The helmsman sits
## out to windward, so looking a little to leeward brings the bow, the jib's luff beside the mast
## and the windward wheel toward the middle; added to the head look, it follows the eye across.
const AHEAD_YAW := deg_to_rad(-8)
const EASE_S := 0.25  # R3 tap ease time
const SIDE_HEEL := deg_to_rad(5)
const SIDE_HOLD_S := 0.8  # heel past SIDE_HEEL on the new side this long before switching
const SIDE_MOVE_S := 0.8  # eye crossing time
## The helm: the boat type's helm_eye_behind_m aft of its wheel pedestal or rudder head (boat
## local, aft is +Z; issue #7: forward of it beside a tiller) and helm_x off the centreline toward
## the windward side (#110: per boat type): beside the windward half of the wheel, far enough
## out that the line of sight to the jib luff telltales clears the mast.
const BOOM_CLEAR := 0.4  # nudge the eye down when the boom passes closer than this
const BOOM_NUDGE := 0.2
const NUDGE_RATE := 8.0  # 1/s, nudge easing
const MOUSE_RAD_PER_PX := 0.004
const ROLL_DEFAULT := 0.5
const LOOK_SHOW_S := 2.0  # look indicator shows this long after any look input
const FOV := 60.0
const NEAR := 0.05
## Telltale view (#6). The eye sits the boat type's telltale_eye_out_m to windward and
## telltale_eye_aft_m aft of the jib's 25% telltale pair, at its height (boat space), and at least
## TELLTALE_WATER_M above the water. Crossing to the other side after a tack it swings round in
## front of the jib, TELLTALE_CROSS_FWD_M ahead of the pair half way. It looks at the luff TELLTALE_LOOK_UP of
## the way from the 25% pair to the 50% pair, so both pairs are in frame.
const TELLTALE_PAIR := 0
const TELLTALE_CROSS_FWD_M := 2.0
const TELLTALE_WATER_M := 1.0
const TELLTALE_LOOK_UP := 0.5
const TELLTALE_FOV := 50.0
const TELLTALE_MOVE_S := 0.4  # eased move there and back (a cut with reduced shake)
## Opacity of the mainsail, mast, boom, pole and stays in the full telltale view.
const RIG_OPACITY := 0.15

var boat: Node3D  # PlayerBoat (or anything with `physics` and an optional SailRig child)
var look_yaw: float = 0.0  # relative to the bow, + to port (Godot yaw, counter-clockwise)
var look_pitch: float = AHEAD_PITCH
var side: int = 1  # +1 starboard helm position, -1 port
var look_input_age: float = INF  # s since the last look input
var ahead_yaw: float = AHEAD_YAW

var _side_pos: float = 1.0  # eye lateral position in -1..1 (crosses between the sides)
var _side_from: float = 1.0
var _side_left: float = 0.0  # s of the crossing still to go
var _side_wait: float = 0.0  # s the heel has been past SIDE_HEEL on the other side
var _side_init: bool = false
var _nudge: float = 0.0
var _ease_left: float = 0.0
var _ease_from := Vector2.ZERO  # yaw, pitch
var _ease_to := Vector2.ZERO
var _telltales: bool = false  # the telltale view is on
var _tt: float = 0.0  # telltale view progress 0-1 (linear; telltale_blend eases it)


## Eye position in boat space (starboard +X, up +Y, forward -Z).
func eye_local() -> Vector3:
	return _eye(_nudge)


## The boat type the rig sits in (the default with no boat).
func boat_type_of() -> BoatType:
	return BoatTypes.of(boat) if boat != null else BoatTypes.default_type()


func _eye(nudge: float) -> Vector3:
	var t: BoatType = boat_type_of()
	return Vector3(
		_side_pos * t.helm_x,
		Wheel.sole_y(t) + t.helm_eye_height_m - nudge,
		t.pedestal_z + t.helm_eye_behind_m
	)


## Shows the telltale view (eased) until release_telltales. The head look is kept.
func look_at_telltales() -> void:
	_telltales = true


## Leaves the telltale view: back to the helm and the look from before. at_once: no easing
## (leaving first person).
func release_telltales(at_once: bool = false) -> void:
	_telltales = false
	if at_once:
		_tt = 0.0


## Vertical field of view: FOV at the helm, TELLTALE_FOV in the telltale view.
func fov() -> float:
	return lerpf(FOV, TELLTALE_FOV, telltale_blend())


## 0 = the helm view, 1 = the telltale view (eased).
func telltale_blend() -> float:
	return smoothstep(0.0, 1.0, _tt)


## R3 tap: eases back to ahead (yaw 0, pitch +6 deg).
func reset_look() -> void:
	_telltales = false
	_start_ease(Vector2(0.0, AHEAD_PITCH))
	look_input_age = 0.0


func telltale_view_on() -> bool:
	return _telltales


## Share of the heel the camera rolls with (Settings camera first_person_roll, 0-1 or 0-100%).
func roll_share() -> float:
	var v: float = float(Settings.get_value("camera", "first_person_roll", ROLL_DEFAULT))
	if v > 1.0:
		v /= 100.0
	return clampf(v, 0.0, 1.0)


## One frame: side switching, the boom nudge and head look. `stick` is the raw right stick
## (shape_stick applies the dead zone and expo).
func step(delta: float, stick: Vector2) -> void:
	look_input_age += delta
	_step_side(delta)
	_step_nudge(delta)
	var want: float = 1.0 if _telltales else 0.0
	if bool(Settings.get_value("accessibility", "reduced_shake", false)):
		_tt = want
	else:
		_tt = move_toward(_tt, want, delta / TELLTALE_MOVE_S)
	if _ease_left > 0.0:
		_ease_left = maxf(_ease_left - delta, 0.0)
		var k: float = smoothstep(0.0, 1.0, 1.0 - _ease_left / EASE_S)
		look_yaw = lerpf(_ease_from.x, _ease_to.x, k)
		look_pitch = lerpf(_ease_from.y, _ease_to.y, k)
	if not _telltales:
		var s: Vector2 = shape_stick(stick)
		if s != Vector2.ZERO:
			_ease_left = 0.0
			_turn(-s.x * YAW_RATE * delta, -s.y * PITCH_RATE * delta)


## Mouse look (right button held): pixels of mouse motion.
func mouse_look(relative: Vector2) -> void:
	if _telltales:
		return
	_ease_left = 0.0
	_turn(-relative.x * MOUSE_RAD_PER_PX, -relative.y * MOUSE_RAD_PER_PX)


## Dead zone 0.12 (rescaled) and expo 1.6 on the stick magnitude.
static func shape_stick(stick: Vector2) -> Vector2:
	var m: float = minf(stick.length(), 1.0)
	if m <= DEAD_ZONE:
		return Vector2.ZERO
	var t: float = (m - DEAD_ZONE) / (1.0 - DEAD_ZONE)
	return stick.normalized() * pow(t, EXPO)


## Camera orientation before the head turn: the boat's yaw and pitch, a share of its roll.
func base_basis() -> Basis:
	if boat == null:
		return Basis.IDENTITY
	var e: Vector3 = boat.global_transform.basis.get_euler()
	return Basis.from_euler(Vector3(e.x, e.y, e.z * roll_share()))


func head_basis() -> Basis:
	var yaw: float = look_yaw - _side_pos * ahead_yaw  # starboard (side +1) is - yaw
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, look_pitch)


func eye_global() -> Vector3:
	if boat == null:
		return eye_local()
	return boat.global_transform * eye_local()


## The camera: the helm view, blended into the telltale view while it is on.
func camera_transform() -> Transform3D:
	var helm := Transform3D(base_basis() * head_basis(), eye_global())
	var b: float = telltale_blend()
	if b <= 0.0:
		return helm
	var tv: Transform3D = telltale_transform()
	if b >= 1.0:
		return tv
	return Transform3D(helm.basis.slerp(tv.basis, b), helm.origin.lerp(tv.origin, b))


## Telltale view eye in boat space: out to windward and aft of the 25% pair (on the jib sheeted
## to the centreline), swinging round in front of the jib while it crosses after a tack.
func telltale_eye_local() -> Vector3:
	var t: BoatType = boat_type_of()
	var pair: Vector3 = SailRig.jib_telltale_default(TELLTALE_PAIR, t)
	var s: float = _side_pos
	var aft: float = (
		t.telltale_eye_aft_m - (1.0 - s * s) * (t.telltale_eye_aft_m + TELLTALE_CROSS_FWD_M)
	)
	return pair + Vector3(s * t.telltale_eye_out_m, 0.0, aft)


## Telltale view eye in world space, kept TELLTALE_WATER_M above the water.
func telltale_eye_global() -> Vector3:
	if boat == null:
		return telltale_eye_local()
	var e: Vector3 = boat.global_transform * telltale_eye_local()
	e.y = maxf(e.y, Waves.height(Vector2(e.x, e.z)) + TELLTALE_WATER_M)
	return e


## The telltale view: from telltale_eye_global at the luff between the 25% and 50% pairs,
## rolled with the same share of the heel as the helm view.
func telltale_transform() -> Transform3D:
	var eye: Vector3 = telltale_eye_global()
	var a: Vector3 = SailRig.jib_telltale_default(0, boat_type_of())
	var b: Vector3 = SailRig.jib_telltale_default(1, boat_type_of())
	var target: Vector3 = a.lerp(b, TELLTALE_LOOK_UP)
	if boat != null:
		target = boat.global_transform * target
	return Transform3D(Basis.looking_at(target - eye, base_basis().y), eye)


## World position of a jib telltale pair (0 = 25%, 1 = 50%, 2 = 75% up the luff), from the
## SailRig when it has drawn the jib, else from the rig geometry.
func telltale_global(i: int) -> Vector3:
	var local: Vector3 = SailRig.jib_telltale_default(i, boat_type_of())
	if boat == null:
		return local
	var rig := boat.get_node_or_null(^"SailRig") as SailRig
	if rig != null and rig.jib_telltales.size() > i:
		return rig.global_transform * rig.jib_telltales[i]
	return boat.global_transform * local


func _turn(d_yaw: float, d_pitch: float) -> void:
	var sens: float = clampf(float(Settings.get_value("camera", "sensitivity", 1.0)), 0.5, 2.0)
	if bool(Settings.get_value("camera", "invert_x", false)):
		d_yaw = -d_yaw
	if bool(Settings.get_value("camera", "invert_y", false)):
		d_pitch = -d_pitch
	look_yaw = clampf(look_yaw + d_yaw * sens, -YAW_LIMIT, YAW_LIMIT)
	look_pitch = clampf(look_pitch + d_pitch * sens, PITCH_MIN, PITCH_MAX)
	look_input_age = 0.0


func _start_ease(to: Vector2) -> void:
	_ease_from = Vector2(look_yaw, look_pitch)
	_ease_to = to
	_ease_left = EASE_S


func _physics() -> BoatPhysics:
	if boat == null:
		return null
	return boat.get(&"physics") as BoatPhysics


## The windward side for a heel: heeled to starboard puts the helm on port. 0 = upright.
static func windward_side(heel: float) -> int:
	if absf(heel) <= SIDE_HEEL:
		return 0
	return -1 if heel > 0.0 else 1


func _step_side(delta: float) -> void:
	var p: BoatPhysics = _physics()
	var want: int = windward_side(p.heel) if p != null else 0
	if not _side_init:
		_side_init = true
		if want != 0:
			side = want
		_side_pos = float(side)
		_side_from = _side_pos
	if want != 0 and want != side:
		_side_wait += delta
		if _side_wait >= SIDE_HOLD_S - 1e-6:
			_side_wait = 0.0
			side = want
			_side_from = _side_pos
			_side_left = SIDE_MOVE_S
	else:
		_side_wait = 0.0
	if _side_left > 0.0:
		_side_left = maxf(_side_left - delta, 0.0)
		var k: float = smoothstep(0.0, 1.0, 1.0 - _side_left / SIDE_MOVE_S)
		_side_pos = lerpf(_side_from, float(side), k)
	else:
		_side_pos = float(side)


## Eye nudged 0.2 m down while the boom passes within 0.4 m of it.
func _step_nudge(delta: float) -> void:
	var p: BoatPhysics = _physics()
	var want: float = 0.0
	if p != null:
		if boom_distance(_eye(0.0), p.boom, boat_type_of()) < BOOM_CLEAR:
			want = BOOM_NUDGE
	_nudge = move_toward(_nudge, want, BOOM_NUDGE * NUDGE_RATE * delta)


## Distance from a boat-space point to the boom (gooseneck to boom end) at a boom angle.
## bt: the boat type (null = the default).
static func boom_distance(pt: Vector3, boom: float, bt: BoatType = null) -> float:
	if bt == null:
		bt = BoatTypes.default_type()
	var goose := Vector3(0.0, bt.deck_y + bt.boom_above_deck, bt.mast_z)
	var end: Vector3 = goose + Vector3(sin(boom), 0.0, cos(boom)) * bt.boom_length
	var ab: Vector3 = end - goose
	var t: float = clampf((pt - goose).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return pt.distance_to(goose + ab * t)
