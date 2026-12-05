## A 32 ft sloop: sail aerodynamics, keel and hull hydrodynamics, rudder,
## heel and the controls a sailor works (helm, main sheet, jib sheet, jib
## furler, reefing). Physics runs in the horizontal plane plus a roll degree
## of freedom; waves add heave, pitch and roll to the visuals.
##
## Conventions: heading is a compass bearing in radians (0 = north = -Z,
## clockwise positive). In the boat frame u is forward and w is to starboard.
## Positive angles (rudder, boom, heel, wind angles) mean starboard.
extends Node3D

signal event_message(text: String)

const Waves = preload("res://scripts/waves.gd")
const MeshUtil = preload("res://scripts/mesh_util.gd")
const Autopilot = preload("res://scripts/autopilot.gd")

# --- Boat particulars (roughly a 32 ft cruising sloop) ---
const RHO_W := 1025.0
const RHO_A := 1.225
const G := 9.81
const MASS := 5000.0
const M_SURGE := 5300.0  # mass plus added mass, forward
const M_SWAY := 8500.0  # mass plus added mass, sideways
const I_YAW := 42000.0
const I_ROLL := 21000.0
const C_ROLL := 26000.0  # roll damping
const GM := 1.05  # metacentric height, m
const LWL := 8.2  # waterline length, m
const S_WET := 25.0  # wetted surface, m2
const A_KEEL := 2.2  # keel + rudder lateral plane, m2
const A_LAT := 6.0  # hull side area for crossflow drag, m2
const A_RUDDER := 0.55
const RUDDER_ARM := 4.2
const RUDDER_MAX := 0.61  # 35 deg

const MAIN_FOOT := 4.2
const MAIN_HOISTS: Array[float] = [10.5, 8.2, 6.2]  # full, reef 1, reef 2
const JIB_FOOT := 5.0
const JIB_AREA := 26.0  # 130% genoa
const DECK_Y := 0.8
const BOOM_Y := 1.7
const MAST_Z := -0.6
const JIB_TACK := Vector3(0.0, 1.1, -4.75)
const MASTHEAD := Vector3(0.0, 12.8, -0.6)

# Motor: a small inboard diesel turning a fixed propeller under the stern.
const THROTTLE_STEPS: Array[float] = [-1.0, -0.5, 0.0, 0.33, 0.66, 1.0]  # full astern .. full ahead
const THROTTLE_NAMES: Array[String] = ["Full astern", "Half astern", "Neutral", "Ahead slow", "Ahead half", "Ahead full"]
const NEUTRAL_STEP := 2
const THRUST_AHEAD := 2400.0  # N, about 6 kn flat out
const THRUST_ASTERN := 1300.0
const PROP_WALK := 0.15  # stern kicks to port going astern
# Anchor
const BOW_U := 4.6
const RODE_MAX := 55.0  # m of chain and rope
const ANCHOR_HOLD := 6500.0  # N it can hold when well set at 5:1 scope
const SHALLOW_DEPTH := 7.0
const DEEP_DEPTH := 45.0
enum Anchor { UP, DROPPING, SET, RAISING }

var wind  # wind.gd
var autopilot  # autopilot.gd, auto mode
var islands: Array = []  # [{pos: Vector2, r: float}]

# --- State ---
var pos := Vector2.ZERO  # world x, z
var vel := Vector2.ZERO
var heading := 0.0
var yaw_rate := 0.0
var heel := 0.0
var heel_rate := 0.0
var rudder := 0.0
var main_sheet := 0.35  # 0 = sheeted hard in, 1 = fully eased
var jib_sheet := 0.35
var jib_furl := 1.0  # 1 = fully unfurled
var jib_target := 1.0
var reef_level := 0
var main_hoist := 10.5
var boom := 0.3
var boom_rate := 0.0
var jib_angle := 0.3
var engine_on := false
var throttle_step := NEUTRAL_STEP
var throttle := 0.0  # -1 .. 1, follows the lever with a little lag
var anchor_state := Anchor.UP
var anchor_pos := Vector2.ZERO
var rode := 0.0  # m paid out
var depth := DEEP_DEPTH
var anchor_tension := 0.0
var anchor_dragging := false
var _anchor_timer := 0.0

# --- Telemetry for the HUD ---
var sog_kn := 0.0
var stw := 0.0
var leeway := 0.0
var tws := 0.0
var twa := 0.0
var aws := 0.0
var awa := 0.0
var vmg_kn := 0.0
var main_alpha := 0.0  # angle of attack, rad
var jib_alpha := 0.0
var main_cl := 0.0
var jib_cl := 0.0
var main_lift_dir := Vector2.ZERO  # boat frame, for sail belly
var jib_lift_dir := Vector2.ZERO
var main_free := 0.0  # where the boom would point with the sheet loose

var _clock := 0.0
var _msg_times := {}
var _vis_y := 0.0
var _vis_pitch := 0.0
var _vis_list := 0.0

# Visual nodes
var _boom_pivot: Node3D
var _rudder_pivot: Node3D
var _main_im := ImmediateMesh.new()
var _jib_im := ImmediateMesh.new()
var _jib_mi: MeshInstance3D
var _rode_im := ImmediateMesh.new()
var _sheets_im := ImmediateMesh.new()
var jib_crossing := false
var boom_crossing := false
var _rode_mi: MeshInstance3D
var _buoy: MeshInstance3D


func _ready() -> void:
	vel = _fwd() * 2.0
	main_hoist = MAIN_HOISTS[reef_level]
	autopilot = Autopilot.new(self)
	_build_visuals()


func _fwd() -> Vector2:
	return Vector2(sin(heading), -cos(heading))


func _stb() -> Vector2:
	return Vector2(cos(heading), sin(heading))


# ---------------------------------------------------------------- controls

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("auto_toggle"):
		autopilot.toggle()
		return
	if autopilot.active and (event.is_action_pressed("jib_toggle") or event.is_action_pressed("reef_in")
			or event.is_action_pressed("reef_out")):
		event_message.emit("Auto mode is handling the sails. Press P / L3 to take over.")
		return
	if event.is_action_pressed("jib_toggle"):
		jib_target = 0.0 if jib_target > 0.5 else 1.0
		event_message.emit("Furling the jib" if jib_target == 0.0 else "Unfurling the jib")
	elif event.is_action_pressed("reef_in"):
		if reef_level < MAIN_HOISTS.size() - 1:
			reef_level += 1
			event_message.emit("Tying in reef %d" % reef_level)
	elif event.is_action_pressed("engine_toggle"):
		engine_on = not engine_on
		if not engine_on:
			throttle_step = NEUTRAL_STEP
		event_message.emit("Engine started" if engine_on else "Engine stopped")
	elif event.is_action_pressed("throttle_up") or event.is_action_pressed("throttle_down"):
		if not engine_on:
			event_message.emit("Start the engine first (A / M)")
		else:
			var d := 1 if event.is_action_pressed("throttle_up") else -1
			throttle_step = clampi(throttle_step + d, 0, THROTTLE_STEPS.size() - 1)
			event_message.emit(THROTTLE_NAMES[throttle_step])
	elif event.is_action_pressed("anchor_toggle"):
		_toggle_anchor()
	elif event.is_action_pressed("reef_out"):
		if reef_level > 0:
			reef_level -= 1
			event_message.emit("Shaking out a reef" if reef_level > 0 else "Full main")


func _read_controls(delta: float) -> void:
	if autopilot.active:
		autopilot.drive(delta)
	else:
		var steer := Input.get_axis("steer_left", "steer_right")
		rudder = move_toward(rudder, steer * RUDDER_MAX, 1.0 * delta)
		main_sheet = clampf(main_sheet + (Input.get_action_strength("main_ease")
				- Input.get_action_strength("main_trim")) * 0.3 * delta, 0.0, 1.0)
		jib_sheet = clampf(jib_sheet + (Input.get_action_strength("jib_ease")
				- Input.get_action_strength("jib_trim")) * 0.35 * delta, 0.0, 1.0)
	jib_furl = move_toward(jib_furl, jib_target, 0.3 * delta)
	main_hoist = move_toward(main_hoist, MAIN_HOISTS[reef_level], 0.5 * delta)
	var lever := THROTTLE_STEPS[throttle_step] if engine_on else 0.0
	throttle = move_toward(throttle, lever, 0.8 * delta)


func throttle_name() -> String:
	return THROTTLE_NAMES[throttle_step]


func _bow() -> Vector2:
	return pos + _fwd() * BOW_U


func _depth_here() -> float:
	for isl: Dictionary in islands:
		var c: Vector2 = isl["pos"]
		var r: float = isl["r"]
		if pos.distance_to(c) < r + 220.0:
			return SHALLOW_DEPTH
	return DEEP_DEPTH


func _toggle_anchor() -> void:
	match anchor_state:
		Anchor.UP:
			if vel.length() > 1.0:
				event_message.emit("Too fast to anchor. Slow below 2 kn first.")
				return
			depth = _depth_here()
			anchor_pos = _bow()
			rode = 0.0
			_anchor_timer = 0.0
			anchor_state = Anchor.DROPPING
			if depth > RODE_MAX / 3.0:
				event_message.emit("Dropping anchor in %d m. Too deep: it won't hold well." % int(depth))
			else:
				event_message.emit("Dropping anchor in %d m of water" % int(depth))
		Anchor.DROPPING, Anchor.SET:
			if vel.length() > 0.8:
				event_message.emit("Slow down before raising the anchor")
				return
			anchor_state = Anchor.RAISING
			event_message.emit("Raising anchor")
		Anchor.RAISING:
			anchor_state = Anchor.SET if rode > depth * 1.2 else Anchor.DROPPING
			event_message.emit("Stopped raising the anchor")


## Anchor force at the bow (world), updating the rode as it pays out or comes in.
func _anchor_force(dt: float) -> Vector2:
	anchor_tension = 0.0
	anchor_dragging = false
	if anchor_state == Anchor.UP:
		return Vector2.ZERO
	var bow := _bow()
	var to_anchor := anchor_pos - bow
	var horiz := to_anchor.length()
	var reach := sqrt(depth * depth + horiz * horiz)
	match anchor_state:
		Anchor.DROPPING:
			# Rode pays out as the boat drifts back; the anchor digs in after a while.
			var target_rode := minf(depth * 5.0, RODE_MAX)  # aim for 5:1 scope
			rode = clampf(maxf(rode, reach + 0.5), 0.0, target_rode)
			_anchor_timer += dt
			if _anchor_timer > 8.0 and rode > depth * 1.5:
				anchor_state = Anchor.SET
				_msg("anchor", "Anchor set. Scope %.1f:1" % (rode / depth), 1.0)
		Anchor.RAISING:
			rode = maxf(rode - 1.2 * dt, 0.0)  # windlass, about 1.2 m/s
			if rode <= depth * 1.05:
				anchor_state = Anchor.UP
				rode = 0.0
				event_message.emit("Anchor's up")
				return Vector2.ZERO
	if reach <= rode or horiz < 0.01:
		return Vector2.ZERO
	# Chain catenary approximated as a stiff spring once the rode comes taut.
	var stretch := reach - rode
	var dir := to_anchor / horiz
	var closing := -vel.dot(dir)
	anchor_tension = maxf(0.0, stretch * 4000.0 + closing * 2500.0)
	var scope := rode / depth
	var hold := ANCHOR_HOLD * clampf((scope - 1.0) / 4.0, 0.15, 1.0)
	if anchor_state == Anchor.DROPPING:
		hold *= 0.3
	if anchor_tension > hold:
		# The anchor drags: it slides towards the boat and the pull is capped.
		anchor_dragging = true
		anchor_pos -= dir * minf((anchor_tension - hold) / 4000.0, 0.6) * dt
		anchor_tension = hold
		if anchor_state == Anchor.SET:
			_msg("drag", "Anchor dragging! Let out more rode or motor up to it.", 6.0)
	return dir * anchor_tension


# ---------------------------------------------------------------- physics

func _physics_process(delta: float) -> void:
	_read_controls(delta)
	var sub := 2
	for i in sub:
		_step(delta / sub)
	_clock += delta


## Where a sail would sit: on the leeward side, aligned with the flow, but no
## further out than its sheet allows. flip_limit is how far past dead
## downwind the wind may go before the sail crosses (sailing by the lee).
static func _sail_target(current: float, free: float, max_angle: float, flip_limit: float) -> float:
	var side := 1.0 if current >= 0.0 else -1.0
	var free_side := 1.0 if free >= 0.0 else -1.0
	if free_side != side and absf(free) > flip_limit:
		return side * max_angle
	return free_side * minf(absf(free), max_angle)


## Lift and drag on a sail. f is the unit flow direction and chord the unit
## direction from luff to leech, both in the boat frame (u, w).
func _sail_force(f: Vector2, chord: Vector2, q: float, area: float) -> Dictionary:
	var alpha := acos(clampf(f.dot(chord), -1.0, 1.0))
	var a := minf(alpha, PI - alpha)
	var a_deg := rad_to_deg(a)
	var cl := 0.0
	if a_deg < 3.0:
		cl = 0.0  # luffing
	elif a_deg < 20.0:
		cl = 1.5 * (a_deg - 3.0) / 17.0
	elif a_deg < 90.0:
		cl = 1.5 * (1.0 - (a_deg - 20.0) / 70.0)  # stalled, towards a flat plate
	var cd := 0.05 + 1.25 * pow(sin(a), 2.0)
	var p := f - chord * f.dot(chord)
	var n := Vector2(-f.y, f.x)
	if n.dot(p) < 0.0:
		n = -n
	return {
		"force": (n * cl + f * cd) * q * area,
		"alpha": a,
		"cl": cl,
		"lift_dir": n,
	}


func _step(dt: float) -> void:
	var fwd := _fwd()
	var stb := _stb()
	var u := vel.dot(fwd)
	var w := vel.dot(stb)

	# --- Wind ---
	var tw: Vector2 = wind.velocity_2d()
	var aw := tw - vel
	var aw_speed := aw.length()
	var f := Vector2(aw.dot(fwd), aw.dot(stb)) / maxf(aw_speed, 0.001)
	var q := 0.5 * RHO_A * aw_speed * aw_speed * pow(cos(heel), 2.0)

	# --- Main: boom swings to leeward up to the sheet's limit ---
	main_free = atan2(f.y, -f.x)
	var main_max := lerpf(deg_to_rad(4.0), deg_to_rad(85.0), main_sheet)
	var boom_target := _sail_target(boom, main_free, main_max, deg_to_rad(170.0))
	var max_rate := 0.8 + 0.25 * aw_speed
	var prev_boom := boom
	boom_rate = clampf((boom_target - boom) * (2.0 + 0.6 * aw_speed), -max_rate, max_rate)
	boom += boom_rate * dt
	if prev_boom != 0.0 and signf(prev_boom) != signf(boom):
		_on_boom_crossed(main_max)

	# --- Jib: same idea, no boom, flips more freely ---
	var jib_free := main_free
	var jib_max := lerpf(deg_to_rad(8.0), deg_to_rad(75.0), jib_sheet)
	var jib_target_angle := _sail_target(jib_angle, jib_free, jib_max, deg_to_rad(175.0))
	# Crossing over in a tack the jib flogs round the front of the mast, so it goes slower.
	jib_crossing = jib_angle != 0.0 and signf(jib_target_angle) != signf(jib_angle)
	var jib_rate := 1.0 if jib_crossing else 1.5 + 0.3 * aw_speed
	jib_angle = move_toward(jib_angle, jib_target_angle, jib_rate * dt)
	boom_crossing = absf(boom_target - boom) > 0.3 and signf(boom_target) != signf(boom)

	# --- Sail forces ---
	var main_chord := Vector2(-cos(boom), sin(boom))
	var jib_chord := Vector2(-cos(jib_angle), sin(jib_angle))
	var main_area := 0.5 * main_hoist * MAIN_FOOT
	var jib_area := JIB_AREA * jib_furl
	# Downwind the main blankets the jib unless it is goose winged.
	var jib_factor := 1.0
	if absf(main_free) > deg_to_rad(150.0) and signf(jib_angle) == signf(boom):
		jib_factor = 0.35
	var mf := _sail_force(f, main_chord, q, main_area)
	var jf := _sail_force(f, jib_chord, q * jib_factor, jib_area)
	var F_main: Vector2 = mf["force"]
	var F_jib: Vector2 = jf["force"]
	main_alpha = mf["alpha"]
	main_cl = mf["cl"]
	main_lift_dir = mf["lift_dir"]
	jib_alpha = jf["alpha"]
	jib_cl = jf["cl"] * jib_factor
	jib_lift_dir = jf["lift_dir"]

	# Centres of effort relative to the centre of lateral resistance (u, w),
	# with heel moving them out to leeward (that is what gives weather helm).
	var h_main := DECK_Y + 0.9 + main_hoist * 0.38 + 1.2
	var h_jib := 1.1 + 3.6 + 1.2
	var r_main := Vector2(0.3, 0.0) + main_chord * MAIN_FOOT * 0.35 + Vector2(0.0, h_main * sin(heel))
	var r_jib := Vector2(2.9, 0.0) + jib_chord * JIB_FOOT * 0.35 * jib_furl + Vector2(0.0, h_jib * sin(heel))

	var Fu := F_main.x + F_jib.x
	var Fw := F_main.y + F_jib.y
	var N := (r_main.x * F_main.y - r_main.y * F_main.x) + (r_jib.x * F_jib.y - r_jib.y * F_jib.x)
	var M_heel := (F_main.y * h_main + F_jib.y * h_jib) * cos(heel)

	# --- Hull resistance: friction plus wave making that walls off near hull speed ---
	var U2 := u * u + w * w
	var Uh := sqrt(U2)
	var fr := absf(u) / sqrt(G * LWL)
	var r_fric := 0.5 * RHO_W * S_WET * 0.0045 * u * u
	var r_wave := r_fric * 7.0 * pow(fr / 0.42, 6.0)
	var r_total := (r_fric + r_wave) * (1.0 + 1.5 * pow(sin(heel), 2.0))
	if u < 0.0:
		r_total *= 2.0  # sternway is draggy
	Fu -= signf(u) * r_total + 60.0 * u

	# --- Keel: lift against leeway, with induced drag; crossflow when slow ---
	var beta := atan2(w, maxf(absf(u), 0.3))
	var ab := absf(beta)
	var clk := 5.2 * ab if ab < 0.2 else maxf(1.04 - (ab - 0.2) * 1.5, 0.5)
	var lk := 0.5 * RHO_W * A_KEEL * U2 * clk * cos(heel)
	Fw -= signf(w) * lk
	Fu -= signf(u) * lk * clk / (PI * 2.0 * 0.9)
	Fw -= 0.5 * RHO_W * A_LAT * w * absf(w)
	leeway = beta

	# --- Rudder: only works with water flowing past it (reverses going astern) ---
	var ar := absf(rudder)
	var clr := 4.5 * ar if ar < 0.3 else maxf(1.35 - (ar - 0.3) * 1.5, 0.6)
	clr *= signf(rudder)
	var N_r := 0.5 * RHO_W * A_RUDDER * u * absf(u) * clr * RUDDER_ARM
	N += N_r
	Fw -= N_r / RUDDER_ARM
	Fu -= signf(u) * 0.5 * RHO_W * A_RUDDER * u * u * 0.9 * pow(sin(rudder), 2.0)
	N -= (16000.0 * Uh + 5000.0) * yaw_rate + 30000.0 * yaw_rate * absf(yaw_rate)

	# --- Motor: thrust at the stern, propeller wash over the rudder, prop walk ---
	var thrust := throttle * (THRUST_AHEAD if throttle > 0.0 else THRUST_ASTERN)
	Fu += thrust
	if thrust > 0.0:
		# Wash from the propeller lets the rudder bite even when the boat is slow.
		var wash2 := thrust / (RHO_W * 0.15)
		var N_wash := 0.5 * RHO_W * A_RUDDER * 0.6 * wash2 * clr * RUDDER_ARM
		N += N_wash
		Fw -= N_wash / RUDDER_ARM
	else:
		N += -thrust * PROP_WALK * RUDDER_ARM

	# --- Anchor rode pulls the bow ---
	var Fa := _anchor_force(dt)
	if Fa != Vector2.ZERO:
		var fa_u := Fa.dot(fwd)
		var fa_w := Fa.dot(stb)
		Fu += fa_u
		Fw += fa_w
		N += BOW_U * fa_w

	# --- Integrate ---
	vel += (fwd * (Fu / M_SURGE) + stb * (Fw / M_SWAY)) * dt
	pos += vel * dt
	yaw_rate += N / I_YAW * dt
	heading = wrapf(heading + yaw_rate * dt, 0.0, TAU)

	var gz := GM * sin(heel) * (1.0 - pow(heel / 2.2, 2.0))
	var M_right := MASS * G * gz
	heel_rate += (M_heel - M_right - C_ROLL * heel_rate) / I_ROLL * dt
	heel = clampf(heel + heel_rate * dt, -1.45, 1.45)
	if absf(heel) >= 1.45:
		heel_rate = 0.0

	_check_islands()

	# --- Telemetry ---
	sog_kn = vel.length() * 1.94384
	stw = u
	tws = tw.length() * 1.94384
	aws = aw_speed * 1.94384
	var from_t := -tw
	twa = atan2(from_t.dot(stb), from_t.dot(fwd))
	var from_a := -aw
	awa = atan2(from_a.dot(stb), from_a.dot(fwd))
	vmg_kn = vel.dot(from_t.normalized()) * 1.94384 if tw.length() > 0.01 else 0.0

	_check_warnings(u)


func _on_boom_crossed(main_max: float) -> void:
	if absf(main_free) > deg_to_rad(110.0):
		if main_max > deg_to_rad(35.0) and absf(boom_rate) > 1.0:
			# Uncontrolled jibe: the boom slams across, the boat lurches and rounds up.
			heel_rate += signf(boom) * 0.45
			yaw_rate -= signf(boom) * 0.12
			_msg("jibe", "CRASH JIBE! Sheet the main in before you jibe.", 2.0)
		else:
			_msg("jibe", "Jibe ho! Ease the main out on the new side.", 2.0)
	else:
		_msg("tack", "Ready about... helm's a-lee! Tacked.", 2.0)


func _check_warnings(u: float) -> void:
	if absf(twa) < deg_to_rad(38.0) and absf(u) < 0.4:
		_msg("irons", "In irons. Let her drift back and steer to fall off.", 6.0)
	if absf(heel) > 1.0:
		_msg("knock", "KNOCKDOWN! Ease the sheets and reef.", 4.0)
	elif absf(heel) > deg_to_rad(28.0):
		_msg("heel", "Heeling hard. Ease the main or tie in a reef.", 12.0)


func _check_islands() -> void:
	for isl: Dictionary in islands:
		var c: Vector2 = isl["pos"]
		var r: float = isl["r"]
		var d := pos - c
		var dist := d.length()
		if dist < r and dist > 0.001:
			var n := d / dist
			pos = c + n * r
			var into := vel.dot(n)
			if into < 0.0:
				vel -= n * into
			vel *= 0.6
			yaw_rate *= 0.5
			_msg("aground", "Aground! Steer away from the reef.", 4.0)


func _msg(key: String, text: String, cooldown: float) -> void:
	var last: float = _msg_times.get(key, -1000.0)
	if _clock - last >= cooldown:
		_msg_times[key] = _clock
		event_message.emit(text)


# ---------------------------------------------------------------- visuals

func _process(delta: float) -> void:
	var fwd := _fwd()
	var stb := _stb()
	var hb := Waves.height(pos + fwd * 4.0)
	var hs := Waves.height(pos - fwd * 4.0)
	var hp := Waves.height(pos - stb * 1.5)
	var hst := Waves.height(pos + stb * 1.5)
	var k := 1.0 - exp(-5.0 * delta)
	_vis_y = lerpf(_vis_y, (hb + hs + hp + hst) * 0.25 - 0.05, k)
	_vis_pitch = lerpf(_vis_pitch, atan2(hb - hs, 8.0), k)
	_vis_list = lerpf(_vis_list, atan2(hp - hst, 3.0) * 0.6, k)
	position = Vector3(pos.x, _vis_y, pos.y)
	rotation = Vector3(_vis_pitch, -heading, -(heel + _vis_list))

	_boom_pivot.rotation.y = boom
	_rudder_pivot.rotation.y = -rudder
	_draw_main()
	_draw_jib()
	_draw_rode()


func _draw_rode() -> void:
	var down := anchor_state != Anchor.UP
	_rode_mi.visible = down
	_buoy.visible = down
	if not down:
		return
	var bow_world := global_transform * Vector3(0.0, 1.0, -BOW_U)
	var end := Vector3(anchor_pos.x, Waves.height(anchor_pos) + 0.1, anchor_pos.y)
	_buoy.global_position = end
	_rode_im.clear_surfaces()
	_rode_im.surface_begin(Mesh.PRIMITIVE_LINES)
	_rode_im.surface_add_vertex(bow_world)
	_rode_im.surface_add_vertex(end)
	_rode_im.surface_end()


func _belly(lift: Vector2) -> Vector3:
	return Vector3(lift.y, 0.0, -lift.x)


func _draw_main() -> void:
	var tack := Vector3(0.0, BOOM_Y, MAST_Z)
	var head := tack + Vector3(0.0, main_hoist, 0.0)
	var clew := tack + Vector3(sin(boom), 0.05, cos(boom)) * MAIN_FOOT
	var luffing := rad_to_deg(main_alpha) < 3.0 or boom_crossing
	var depth := MAIN_FOOT * 0.09 * clampf(main_cl / 1.2, 0.2, 1.0)
	_draw_sail(_main_im, tack, head, clew, _belly(main_lift_dir) * depth, luffing)


func _draw_jib() -> void:
	_jib_mi.visible = jib_furl > 0.03
	if not _jib_mi.visible:
		return
	var tack := JIB_TACK
	var head := JIB_TACK.lerp(MASTHEAD, 0.92)
	var foot := JIB_FOOT * jib_furl
	var clew := tack + Vector3(sin(jib_angle) * foot, 0.6, cos(jib_angle) * foot)
	var luffing := rad_to_deg(jib_alpha) < 3.0 or jib_crossing
	var depth := foot * 0.1 * clampf(jib_cl / 1.2, 0.2, 1.0)
	_draw_sail(_jib_im, tack, head, clew, _belly(jib_lift_dir) * depth, luffing, 0.5 if jib_crossing else 0.25)
	_draw_sheets(clew)


## Main sheet to the traveller, and both jib sheets: the working one taut to
## the leeward winch, the lazy one sagging to the windward winch.
func _draw_sheets(jib_clew: Vector3) -> void:
	_sheets_im.clear_surfaces()
	_sheets_im.surface_begin(Mesh.PRIMITIVE_LINES)
	var boom_end := Vector3(sin(boom) * MAIN_FOOT, BOOM_Y, MAST_Z + cos(boom) * MAIN_FOOT)
	_sheets_im.surface_add_vertex(boom_end)
	_sheets_im.surface_add_vertex(Vector3(0.0, DECK_Y + 0.2, 3.4))
	if jib_furl > 0.03:
		var side := 1.0 if jib_angle >= 0.0 else -1.0
		var working := Vector3(1.25 * side, DECK_Y + 0.35, 2.4)
		var lazy := Vector3(-1.25 * side, DECK_Y + 0.35, 2.4)
		var slack := 0.0 if jib_crossing else 0.9
		_sheets_im.surface_add_vertex(jib_clew)
		_sheets_im.surface_add_vertex(working)
		var mid := jib_clew.lerp(lazy, 0.5) + Vector3(0.0, -slack, 0.0)
		_sheets_im.surface_add_vertex(jib_clew)
		_sheets_im.surface_add_vertex(mid)
		_sheets_im.surface_add_vertex(mid)
		_sheets_im.surface_add_vertex(lazy)
	_sheets_im.surface_end()


func _draw_sail(im: ImmediateMesh, tack: Vector3, head: Vector3, clew: Vector3, belly: Vector3, luffing: bool, flog := 0.25) -> void:
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 4
	var prev: Array[Vector3] = []
	for r in rows + 1:
		var s := float(r) / rows
		var lu := tack.lerp(head, s)
		var le := clew.lerp(head, s)
		var mid := lu.lerp(le, 0.45) + belly * (1.0 - s)
		if luffing:
			var side := (le - lu).cross(Vector3.UP).normalized()
			mid += side * sin(_clock * 18.0 + s * 6.0) * flog * (1.0 - s)
		var row: Array[Vector3] = [lu, mid, le]
		if r > 0:
			for c in 2:
				MeshUtil.im_tri(im, prev[c], prev[c + 1], row[c + 1])
				MeshUtil.im_tri(im, prev[c], row[c + 1], row[c])
		prev = row
	# Make sure the surface is never empty.
	MeshUtil.im_tri(im, tack, tack + Vector3(0.0, 0.01, 0.0), tack + Vector3(0.0, 0.0, 0.01))
	im.surface_end()


func _build_visuals() -> void:
	var white := Color(0.93, 0.93, 0.9)
	var bottom := Color(0.12, 0.2, 0.38)
	var deck := Color(0.72, 0.58, 0.4)

	# Hull from stations: [z, half beam, deck height, keel line height]
	var stations := [
		[-4.9, 0.05, 1.05, 0.2],
		[-3.6, 0.95, 0.95, -0.35],
		[-1.8, 1.45, 0.85, -0.55],
		[0.2, 1.6, 0.8, -0.6],
		[2.4, 1.5, 0.8, -0.5],
		[4.85, 1.2, 0.85, -0.25],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prof := func(s: Array, side: float) -> Array:
		var z: float = s[0]
		var b: float = s[1]
		var dk: float = s[2]
		var kl: float = s[3]
		return [Vector3(b * side, dk, z), Vector3(b * 0.85 * side, -0.12, z), Vector3(0.0, kl, z)]
	for i in stations.size() - 1:
		for side: float in [1.0, -1.0]:
			var a: Array = prof.call(stations[i], side)
			var b: Array = prof.call(stations[i + 1], side)
			MeshUtil.quad(st, a[0], a[1], b[1], b[0], white)
			MeshUtil.quad(st, a[1], a[2], b[2], b[1], bottom)
		var pa: Array = prof.call(stations[i], -1.0)
		var sa: Array = prof.call(stations[i], 1.0)
		var pb: Array = prof.call(stations[i + 1], -1.0)
		var sb: Array = prof.call(stations[i + 1], 1.0)
		MeshUtil.quad(st, pa[0], sa[0], sb[0], pb[0], deck)
	var sp: Array = prof.call(stations[-1], -1.0)
	var ss: Array = prof.call(stations[-1], 1.0)
	MeshUtil.quad(st, sp[0], ss[0], ss[1], sp[1], white)
	MeshUtil.tri(st, sp[1], ss[1], ss[2], bottom)
	var hull_mesh := st.commit()
	hull_mesh.surface_set_material(0, MeshUtil.material())
	var hull := MeshInstance3D.new()
	hull.mesh = hull_mesh
	add_child(hull)

	# Cabin, keel and bulb
	var cabin := BoxMesh.new()
	cabin.size = Vector3(2.1, 0.5, 3.0)
	add_child(MeshUtil.instance(cabin, Color(0.85, 0.86, 0.84), Vector3(0.0, DECK_Y + 0.25, 0.2)))
	var keel := BoxMesh.new()
	keel.size = Vector3(0.18, 1.3, 1.3)
	add_child(MeshUtil.instance(keel, bottom, Vector3(0.0, -1.15, 0.0)))
	var bulb := BoxMesh.new()
	bulb.size = Vector3(0.4, 0.3, 1.8)
	add_child(MeshUtil.instance(bulb, Color(0.2, 0.2, 0.22), Vector3(0.0, -1.85, 0.1)))

	# Rudder and tiller turn together
	_rudder_pivot = Node3D.new()
	_rudder_pivot.position = Vector3(0.0, 0.0, 4.2)
	add_child(_rudder_pivot)
	var blade := BoxMesh.new()
	blade.size = Vector3(0.08, 1.3, 0.6)
	_rudder_pivot.add_child(MeshUtil.instance(blade, bottom, Vector3(0.0, -0.6, 0.3)))
	var tiller := BoxMesh.new()
	tiller.size = Vector3(0.06, 0.06, 1.4)
	_rudder_pivot.add_child(MeshUtil.instance(tiller, deck, Vector3(0.0, 1.0, -0.7)))

	# Mast and boom
	var mast := CylinderMesh.new()
	mast.top_radius = 0.06
	mast.bottom_radius = 0.09
	mast.height = MASTHEAD.y - DECK_Y
	mast.radial_segments = 6
	mast.rings = 1
	add_child(MeshUtil.instance(mast, Color(0.75, 0.76, 0.78), Vector3(0.0, DECK_Y + mast.height * 0.5, MAST_Z)))
	_boom_pivot = Node3D.new()
	_boom_pivot.position = Vector3(0.0, BOOM_Y, MAST_Z)
	add_child(_boom_pivot)
	var boom_mesh := BoxMesh.new()
	boom_mesh.size = Vector3(0.1, 0.14, MAIN_FOOT + 0.15)
	_boom_pivot.add_child(MeshUtil.instance(boom_mesh, Color(0.75, 0.76, 0.78), Vector3(0.0, 0.0, MAIN_FOOT * 0.5)))

	# Standing rigging as lines
	var rig := ImmediateMesh.new()
	rig.surface_begin(Mesh.PRIMITIVE_LINES)
	var pts: Array[Vector3] = [
		JIB_TACK, MASTHEAD,
		MASTHEAD, Vector3(0.0, 0.95, 4.8),
		Vector3(0.0, 10.0, MAST_Z), Vector3(1.45, 0.85, -0.4),
		Vector3(0.0, 10.0, MAST_Z), Vector3(-1.45, 0.85, -0.4),
	]
	for p in pts:
		rig.surface_add_vertex(p)
	rig.surface_end()
	var rig_mi := MeshInstance3D.new()
	rig_mi.mesh = rig
	var rig_mat := StandardMaterial3D.new()
	rig_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rig_mat.albedo_color = Color(0.15, 0.15, 0.15)
	rig_mi.material_override = rig_mat
	add_child(rig_mi)

	# Running rigging (sheets), redrawn every frame
	var sheets_mi := MeshInstance3D.new()
	sheets_mi.mesh = _sheets_im
	var sheet_mat := StandardMaterial3D.new()
	sheet_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sheet_mat.albedo_color = Color(0.85, 0.3, 0.2)
	sheets_mi.material_override = sheet_mat
	add_child(sheets_mi)

	# Anchor rode and buoy, drawn in world space
	_rode_mi = MeshInstance3D.new()
	_rode_mi.top_level = true
	_rode_mi.mesh = _rode_im
	_rode_mi.material_override = rig_mat
	_rode_mi.visible = false
	add_child(_rode_mi)
	var buoy_mesh := SphereMesh.new()
	buoy_mesh.radius = 0.35
	buoy_mesh.height = 0.7
	buoy_mesh.radial_segments = 6
	buoy_mesh.rings = 3
	_buoy = MeshUtil.instance(buoy_mesh, Color(1.0, 0.45, 0.1))
	_buoy.top_level = true
	_buoy.visible = false
	add_child(_buoy)

	# Sails, rebuilt every frame
	var sail_mat := MeshUtil.solid(Color(0.97, 0.95, 0.88), 0.95)
	var main_mi := MeshInstance3D.new()
	main_mi.mesh = _main_im
	main_mi.material_override = sail_mat
	add_child(main_mi)
	_jib_mi = MeshInstance3D.new()
	_jib_mi.mesh = _jib_im
	_jib_mi.material_override = sail_mat
	add_child(_jib_mi)
