class_name BoatPhysics
extends RefCounted
## The boat simulation core: sails, keel, rudder, hull, windage and roll, integrated in the
## horizontal plane plus heel. Headless; the PlayerBoat scene steps it and draws it.
## Frames: forward f = (sin h, -cos h), starboard s = (cos h, sin h); + angles = starboard.

signal boom_crossed(angular_speed: float)  # #37 uses it for crash jibe

const _SAVE_FLOATS: Array[String] = [
	"heading",
	"u",
	"v",
	"yaw_rate",
	"heel",
	"heel_rate",
	"rudder",
	"boom",
	"boom_rate",
	"jib_angle",
	"jib_rate",
	"last_boom_hit_speed",
	"rudder_target",
	"main_sheet",
	"jib_sheet",
	"jib_furl",
	"main_hoist",
	"rudder_inflow_extra",
	"vis_height",
	"vis_pitch",
	"vis_wave_roll",
	"vis_height_rate",
	"vis_long",
	"vis_pitch_rate",
	"vis_wave_roll_rate",
	"sog",
	"cog",
	"stw",
	"leeway",
	"tws",
	"twa",
	"aws",
	"awa",
	"hull_damage",
	"cargo_mass_kg",
]

var cfg: BoatConfig
var boat_type: BoatType  # #110: the type PlayerBoat built (BoatTypes.of_physics)
# state (world)
var pos: Vector2 = Vector2.ZERO  # x, z metres
var heading: float = 0.0  # radians, compass
var u: float = 0.0  # surge speed over ground, m/s (boat frame, + forward)
var v: float = 0.0  # sway speed over ground, m/s (+ starboard)
var yaw_rate: float = 0.0  # rad/s, + turning to starboard
var heel: float = 0.0  # radians, + heeled to starboard
var heel_rate: float = 0.0
var rudder: float = 0.0  # radians, actual; + turns the bow to starboard
var boom: float = 0.0  # radians, + boom to starboard
var boom_rate: float = 0.0
var jib_angle: float = 0.0  # radians, + clew to starboard
var jib_rate: float = 0.0
var last_boom_hit_speed: float = 0.0  # rad/s of the boom when it last hit the sheet limit
# controls (targets set by #37/#38/#40, read here)
var rudder_target: float = 0.0
var main_sheet: float = 0.0  # 0 hard in .. 1 fully eased
var jib_sheet: float = 0.0
var jib_furl: float = 1.0  # 0 furled .. 1 fully out
var main_hoist: float = 1.0  # 0 down .. 1 up
var reef: int = 0  # 0, 1, 2
var main_lift_enabled: bool = true  # false during a reef change (#37)
var jib_side_mode: int = 0  # 0 = leeward (auto), +1 / -1 = held on that side
var jib_poled: bool = false
## Heave, pitch and wave roll filters (visual only, no forces). Headless test runs that only
## need the sailing outcome turn them off: they cost a third of a step.
var visuals: bool = true
## Each Callable(bp: BoatPhysics, water_vel_boat: Vector2) -> Vector4(F_u, F_w, N_yaw, M_roll).
## Called at the start of every sub-step, before the boat's own forces.
var external_forces: Array[Callable] = []
var rudder_inflow_extra: float = 0.0  # m/s of prop wash over the rudder (#38)
## #10: 1 while the engine runs (Motor sets it): a turning prop clears the flow at the transom, so the
## bluff astern drag is for an unpowered boat (drifting back in irons, at anchor), and a boat under
## power (backing out of a slip, coasting astern after casting off) is not held back by it.
var prop_engaged: float = 0.0
## Issue #85: multiplies the rudder's lift and drag (the emergency tiller: BoatSystems sets 0.6).
var rudder_authority: float = 1.0
## Issue #86: the rudder stays at rudder_jam_angle whatever rudder_target says (the helm still
## turns on screen). BoatSystems saves both; the rigged emergency tiller clears the jam.
var rudder_jammed: bool = false
var rudder_jam_angle: float = 0.0
## Issue #86: the mast is gone (rigging failure): no sail area at all.
var dismasted: bool = false
## Ground contact (#51). Each func(h: float) -> Vector2(F_max N, N_max N·m), called once
## per sub-step before integration: Coulomb friction against the ground that can only slow the
## boat, never push it.
var friction_limits: Array[Callable] = []
## Each func(vel: Vector2, h: float) -> Vector2: the velocity over ground in world (x, z), called
## once per sub-step after integration and before the position update (impacts, the land wall).
var velocity_filters: Array[Callable] = []
var hull_damage: float = 0.0  # 0..100 (#51, #81, #90)
## Issue #55: true while automatic docking drives the boat along its curve or holds it at a
## berth: step() integrates no forces (the visual heave, pitch and roll filters still follow
## the water) and the docking sequence sets pos, heading, u and yaw_rate itself.
var sleeping: bool = false
## Bilge water (#81, HullState): kg added to the surge and sway inertia, and a factor on
## hull friction and residuary resistance. 0 and 1.0 with a dry bilge.
var extra_mass_kg: float = 0.0
var resistance_factor: float = 1.0
## Cargo in the hold (#56, Economy): kg added to the surge and sway inertia (mass only).
var cargo_mass_kg: float = 0.0
## Issue #135 (GroundBoost): the position update covers this many times the ground; every force,
## u, v, sog and stw stay real. The shown_* values are what the screens show (speedo, chart).
var boost: float = 1.0
var shown_sog: float:
	get:
		return sog * boost
var shown_stw: float:
	get:
		return stw * boost
# outputs, updated every sub-step
var sog: float = 0.0
var cog: float = 0.0
var stw: float = 0.0
var leeway: float = 0.0
var tws: float = 0.0
var twa: float = 0.0  # signed, + = wind from starboard
var aws: float = 0.0
var awa: float = 0.0  # signed, + = wind from starboard
var main_aoa: float = 0.0
var jib_aoa: float = 0.0
var main_camber_deg: float = 0.0  # camber shift in use (#96; 0 = free sail)
var jib_camber_deg: float = 0.0
var main_luffing: bool = false
var jib_luffing: bool = false
var main_stalled: bool = false
var jib_stalled: bool = false
var main_force: Vector2 = Vector2.ZERO  # (drive F_u, side F_w) N
var jib_force: Vector2 = Vector2.ZERO
# visual-only
var vis_height: float = 0.0
var vis_pitch: float = 0.0
var vis_wave_roll: float = 0.0
var vis_height_rate: float = 0.0
var vis_pitch_rate: float = 0.0
var vis_wave_roll_rate: float = 0.0
var vis_long: float = 0.0  # the part of vis_height that is the long waves' (#118)
var vis_long_rate: float = 0.0  # its speed, m/s (vis_height_rate is the rest's)

# per sub-step force sums, boat frame
var _fu: float = 0.0
var _fw: float = 0.0
var _n: float = 0.0
var _m_heel: float = 0.0


func _init(config: BoatConfig) -> void:
	cfg = config


func forward() -> Vector2:
	return Vector2(sin(heading), -cos(heading))


func starboard() -> Vector2:
	return Vector2(cos(heading), sin(heading))


func world_velocity() -> Vector2:
	return u * forward() + v * starboard()


## The velocity over ground the boat really covers (world_velocity times the boost, #135).
func shown_world_velocity() -> Vector2:
	return world_velocity() * boost


## Velocity made good toward dest, m/s.
func vmg_to(dest: Vector2) -> float:
	var d: Vector2 = dest - pos
	if d.length_squared() < 1e-12:
		return 0.0
	return world_velocity().dot(d.normalized())


## Advances the boat by dt seconds in n = ceil(dt * substep_hz) equal sub-steps.
## Waves.time is taken as the time at the end of the step.
func step(dt: float) -> void:
	if dt <= 0.0:
		return
	var n: int = maxi(1, ceili(dt * cfg.substep_hz - 1e-9))
	var h: float = dt / float(n)
	if sleeping:
		if visuals:
			_step_visual(n, h)
		return
	var t_end: float = Waves.time
	for k in n:
		Waves.time = t_end - dt + float(k + 1) * h
		_substep(h)
	Waves.time = t_end
	if visuals:
		_step_visual(n, h)


func _substep(h: float) -> void:
	var f: Vector2 = forward()
	var s: Vector2 = starboard()
	var wv3: Vector3 = Waves.velocity(pos)
	var wv: Vector2 = Vector2(wv3.x, wv3.z) * cfg.orbital_factor + Waves.current(pos)
	var water_boat := Vector2(wv.dot(f), wv.dot(s))
	_fu = 0.0
	_fw = 0.0
	_n = 0.0
	_m_heel = 0.0
	for c: Callable in external_forces:
		if not c.is_valid():
			continue  # its owner was freed
		var e: Vector4 = c.call(self, water_boat)
		_fu += e.x
		_fw += e.y
		_n += e.z
		_m_heel += e.w
	var ground: Vector2 = Vector2.ZERO
	for c: Callable in friction_limits:
		if c.is_valid():
			ground += c.call(h)
	var max_r: float = deg_to_rad(cfg.rudder_max_deg)
	var want: float = clampf(rudder_target, -max_r, max_r)
	if rudder_jammed:
		rudder = rudder_jam_angle
	else:
		rudder += clampf(want - rudder, -cfg.rudder_rate * h, cfg.rudder_rate * h)

	var u_w: float = u - water_boat.x
	var v_w: float = v - water_boat.y
	stw = u_w
	leeway = atan2(v_w, absf(u_w))

	var vg: Vector2 = u * f + v * s
	var tw: Vector2 = Wind.main.velocity_at(pos) if Wind.main != null else Vector2.ZERO
	tws = tw.length()
	twa = atan2(-tw.dot(s), -tw.dot(f))
	var a: Vector2 = Wind.at_height(tw, cfg.sail_height_m) - vg
	var a_u: float = a.dot(f)
	var a_w: float = a.dot(s)
	awa = atan2(-a_w, -a_u)
	aws = a.length()
	_sails(h, awa, aws)
	_keel_rudder(u_w, v_w)
	_hull(u_w, v_w)
	var a10: Vector2 = Wind.at_height(tw, cfg.windage_ref_height_m) - vg
	_windage(Vector2(a10.dot(f), a10.dot(s)))
	var m_right: float = (
		cfg.mass_kg * cfg.gravity * cfg.gz_scale * _gz(absf(rad_to_deg(heel))) * signf(heel)
	)

	var m_u: float = (cfg.mass_kg + extra_mass_kg + cargo_mass_kg) * (1.0 + cfg.added_mass_surge)
	var m_w: float = (cfg.mass_kg + extra_mass_kg + cargo_mass_kg) * (1.0 + cfg.added_mass_sway)
	var du: float = (_fu + m_w * v * yaw_rate) / m_u
	var dv: float = (_fw - m_u * u * yaw_rate) / m_w
	u += h * du
	v += h * dv
	yaw_rate += h * _n / cfg.yaw_inertia
	if ground != Vector2.ZERO:
		_ground_friction(h, ground, m_u, m_w)
	if not velocity_filters.is_empty():
		var vel_0: Vector2 = u * f + v * s
		var vel_g: Vector2 = vel_0
		for c: Callable in velocity_filters:
			if c.is_valid():
				vel_g = c.call(vel_g, h)
		if vel_g != vel_0:  # untouched velocities keep their exact bits
			u = vel_g.dot(f)
			v = vel_g.dot(s)
	heading = wrapf(heading + h * yaw_rate, 0.0, TAU)
	heel_rate += h * (_m_heel - m_right - cfg.roll_damping * heel_rate) / cfg.roll_inertia
	heel += h * heel_rate
	# #71, knockdown: with the mast in the water the rig and sails stop the roll there.
	var knock: float = deg_to_rad(cfg.knockdown_heel_deg)
	if absf(heel) > knock:
		heel = signf(heel) * knock
		if heel * heel_rate > 0.0:
			heel_rate = 0.0
	pos += h * boost * (u * f + v * s)
	var vel: Vector2 = world_velocity()
	sog = vel.length()
	if sog > 1e-9:
		cog = wrapf(atan2(vel.x, -vel.y), 0.0, TAU)


## Coulomb friction against the ground on the trial velocities: it slows (u, v) along their
## direction and the yaw rate toward 0, and never reverses them (a stopped boat stays still
## while the other forces are below the limit).
func _ground_friction(h: float, limits: Vector2, m_u: float, m_w: float) -> void:
	var sp: float = sqrt(u * u + v * v)
	if sp > 0.0 and limits.x > 0.0:
		var du: float = h * limits.x * (u / sp) / m_u
		var dv: float = h * limits.x * (v / sp) / m_w
		u = 0.0 if absf(du) >= absf(u) else u - du
		v = 0.0 if absf(dv) >= absf(v) else v - dv
	if limits.y > 0.0:
		yaw_rate = move_toward(yaw_rate, 0.0, h * limits.y / cfg.yaw_inertia)


## Boom and jib dynamics, angle of attack and forces of both sails.
func _sails(h: float, beta: float, va: float) -> void:
	var b: float = absf(beta)
	var side: float = 1.0 if beta < 0.0 else -1.0
	var lim_m: float = deg_to_rad(cfg.main_sheet_min_deg + main_sheet * cfg.main_sheet_range_deg)
	var lim_j: float = deg_to_rad(cfg.jib_sheet_min_deg + jib_sheet * cfg.jib_sheet_range_deg)
	if jib_poled:
		lim_j = deg_to_rad(cfg.jib_poled_deg)

	# Main boom: damped spring toward the target, held by the sheet.
	var om: float = clampf(cfg.boom_omega_per_mps * va, cfg.boom_omega_min, cfg.boom_omega_max)
	var target_m: float = side * minf(lim_m, b)
	boom_rate += h * (om * om * (target_m - boom) - 2.0 * cfg.sail_swing_damping * om * boom_rate)
	var old: float = boom
	boom += h * boom_rate
	if (old > 0.0 and boom <= 0.0) or (old < 0.0 and boom >= 0.0):
		boom_crossed.emit(absf(boom_rate))
	if absf(boom) > lim_m:
		if boom * boom_rate > 0.0:
			last_boom_hit_speed = absf(boom_rate)
		boom = signf(boom) * lim_m
		boom_rate = 0.0

	# Jib: leeward unless held on a side.
	var jside: float = side if jib_side_mode == 0 else signf(float(jib_side_mode))
	var target_j: float = jside * lim_j
	if jside == side:
		target_j = jside * minf(lim_j, b)
	var oj: float = clampf(cfg.jib_omega_per_mps * va, cfg.jib_omega_min, cfg.jib_omega_max)
	jib_rate += (
		h * (oj * oj * (target_j - jib_angle) - 2.0 * cfg.sail_swing_damping * oj * jib_rate)
	)
	jib_angle += h * jib_rate
	if absf(jib_angle) > lim_j:
		jib_angle = signf(jib_angle) * lim_j
		jib_rate = 0.0

	# Angles of attack.
	main_aoa = b - absf(boom)
	if boom * side < 0.0:
		main_aoa = maxf(-(b + absf(boom)), -PI * 0.5)
	jib_aoa = b - absf(jib_angle)
	if jib_angle * side < 0.0 and not jib_poled:
		jib_aoa = maxf(-(b + absf(jib_angle)), -PI * 0.5)
	# Camber: a sail held by its sheet keeps its shape; a slack sheet lets it feather flat.
	main_camber_deg = SailCoeffs.camber_for_slack(
		cfg.sail_camber_deg, rad_to_deg(lim_m - b), cfg.sail_camber_fade_deg
	)
	jib_camber_deg = 0.0
	if jside == side:
		jib_camber_deg = SailCoeffs.camber_for_slack(
			cfg.sail_camber_deg, rad_to_deg(lim_j - b), cfg.sail_camber_fade_deg
		)
	main_luffing = SailCoeffs.is_luffing(main_aoa)
	jib_luffing = SailCoeffs.is_luffing(jib_aoa)
	main_stalled = SailCoeffs.is_stalled(main_aoa)
	jib_stalled = SailCoeffs.is_stalled(jib_aoa)

	# Areas.
	var reef_i: int = clampi(reef, 0, cfg.reef_area_factor.size() - 1)
	var main_area: float = (
		cfg.main_area_m2 * cfg.reef_area_factor[reef_i] * clampf(main_hoist, 0.0, 1.0)
	)
	var jib_area: float = cfg.jib_area_m2 * clampf(jib_furl, 0.0, 1.0)
	if dismasted:
		main_area = 0.0
		jib_area = 0.0
	var blanket_start: float = deg_to_rad(cfg.blanket_start_deg)
	if b > blanket_start and not jib_poled:
		var t: float = (b - blanket_start) / (PI - blanket_start)
		jib_area *= lerpf(1.0, cfg.blanket_min, clampf(t, 0.0, 1.0))

	var q: float = 0.5 * cfg.air_density * va * va
	var ar_t: float = inverse_lerp(
		deg_to_rad(cfg.sail_ar_close_deg), deg_to_rad(cfg.sail_ar_run_deg), b
	)
	var ar: float = lerpf(cfg.sail_ar_close, cfg.sail_ar_run, clampf(ar_t, 0.0, 1.0))
	var k_ind: float = 1.0 / (PI * ar) + cfg.sail_cd_extra
	var fh: float = cos(heel) * cos(heel)
	if absf(heel) > deg_to_rad(cfg.spill_heel_deg):
		fh *= cfg.spill_factor
	var heel_aft: float = cfg.ce_aft_per_heel_deg_m * absf(rad_to_deg(heel))

	var cm: Vector2 = SailCoeffs.cl_cd(main_aoa, cfg.main_cl_max, main_camber_deg)
	var cl_m: float = cm.x * cfg.sail_lift_scale
	var cd_m: float = cm.y + cl_m * cl_m * k_ind
	if not main_lift_enabled:
		cl_m = 0.0
		cd_m = cfg.flog_cd
	var z_m: float = cfg.main_ce_height_m - cfg.main_ce_drop_per_reef_m * float(reef_i)
	main_force = _sail_force(q * main_area, cl_m, cd_m, beta, fh, cfg.main_ce_x_m - heel_aft, z_m)

	var cj: Vector2 = SailCoeffs.cl_cd(jib_aoa, cfg.jib_cl_max, jib_camber_deg)
	if jib_angle * side < 0.0 and not jib_poled:  # held aback: pushed to leeward (#64)
		cj = SailCoeffs.held_backed_cl_cd(b + absf(jib_angle), cfg.jib_cl_max)
	var cl_j: float = cj.x * cfg.sail_lift_scale
	var cd_j: float = cj.y + cl_j * cl_j * k_ind
	jib_force = _sail_force(
		q * jib_area, cl_j, cd_j, beta, fh, cfg.jib_ce_x_m - heel_aft, cfg.jib_ce_height_m
	)


## Adds one sail's force and moments to the sums; returns (drive, side) in N.
func _sail_force(
	qa: float, cl: float, cd: float, beta: float, fh: float, x_ce: float, z_ce: float
) -> Vector2:
	var b: float = absf(beta)
	var lift: float = qa * cl * fh
	var drag: float = qa * cd * fh
	var fu: float = lift * sin(b) - drag * cos(b)
	var fw: float = -signf(beta) * (lift * cos(b) + drag * sin(b))
	_fu += fu
	_fw += fw
	_n += x_ce * fw - z_ce * sin(heel) * fu
	_m_heel += fw * (z_ce + cfg.heel_arm_below_wl_m) * cos(heel)
	return Vector2(fu, fw)


func _keel_rudder(u_w: float, v_w: float) -> void:
	var rho: float = cfg.water_density
	var vv: float = sqrt(u_w * u_w + v_w * v_w)
	var fade: float = smoothstep(cfg.foil_fade_lo_mps, cfg.foil_fade_hi_mps, vv)
	var dir_u: float = signf(u_w)

	# Keel.
	var ak: float = atan2(v_w + cfg.keel_x_m * yaw_rate, absf(u_w))
	var cl_k: float = _foil_cl(ak, cfg.keel_cl_alpha, cfg.keel_stall_deg)
	cl_k *= (1.0 - cfg.keel_heel_loss * absf(heel)) * fade
	var qk: float = 0.5 * rho * vv * vv * cfg.keel_area_m2
	var fw_k: float = -qk * cl_k
	_fw += fw_k
	_n += cfg.keel_x_m * fw_k
	_fu -= dir_u * qk * cl_k * cl_k / (PI * cfg.keel_ar_eff)

	# Rudder.
	var u_r: float = cfg.rudder_inflow_factor * u_w + rudder_inflow_extra
	var ar: float = (
		rudder + atan2((1.0 - cfg.keel_downwash) * v_w + cfg.rudder_x_m * yaw_rate, absf(u_r))
	)
	var cl_r: float = _foil_cl(ar, cfg.rudder_cl_alpha, cfg.rudder_stall_deg)
	cl_r *= cos(heel) * cos(heel)
	if absf(heel) > deg_to_rad(cfg.rudder_vent_heel_deg):
		cl_r *= cfg.rudder_vent_factor
	if u_r < 0.0:
		cl_r *= -cfg.rudder_astern_factor
	var qr: float = 0.5 * rho * u_r * u_r * cfg.rudder_area_m2 * rudder_authority
	var fw_r: float = -qr * cl_r
	_fw += fw_r
	_n += cfg.rudder_x_m * fw_r
	_fu -= dir_u * qr * cl_r * cl_r / (PI * cfg.rudder_ar_eff)


## Lift coefficient of a foil: linear to the stall angle, then stall value x stall_cl_factor.
func _foil_cl(alpha: float, cl_alpha: float, stall_deg: float) -> float:
	var stall: float = deg_to_rad(stall_deg)
	if absf(alpha) > stall:
		return signf(alpha) * cl_alpha * stall * cfg.stall_cl_factor
	return cl_alpha * alpha


func _hull(u_w: float, v_w: float) -> void:
	var rho: float = cfg.water_density
	var au: float = absf(u_w)
	var re: float = maxf(
		cfg.reynolds_min, au * cfg.reynolds_length_factor * cfg.lwl_m / cfg.kin_viscosity
	)
	var lg: float = log(re) / log(10.0) - 2.0
	var cf: float = 0.075 / (lg * lg)
	var rf: float = 0.5 * rho * u_w * u_w * cfg.wetted_area_m2 * cf
	var fn: float = au / sqrt(cfg.gravity * cfg.lwl_m)
	var sh: float = sin(heel)
	var rr: float = (
		cfg.residuary_scale
		* cfg.mass_kg
		* cfg.gravity
		* _residuary(fn)
		* (1.0 + cfg.heel_resistance_k * sh * sh)
	)
	_fu -= signf(u_w) * (rf + rr) * resistance_factor
	if u_w < 0.0:  # #10: bluff astern flow
		var ramp: float = minf(-u_w / maxf(cfg.astern_full_mps, 1e-3), 1.0)
		_fu += (
			0.5
			* rho
			* cfg.astern_cd
			* cfg.astern_area_m2
			* u_w
			* u_w
			* ramp
			* ramp
			* (1.0 - prop_engaged)
		)
	_fw -= 0.5 * rho * cfg.crossflow_cd * cfg.crossflow_area_m2 * v_w * absf(v_w)
	_n -= cfg.yaw_damp_lin * yaw_rate + cfg.yaw_damp_quad * yaw_rate * absf(yaw_rate)


## Air drag on hull, rig and stowed sails; a10 = apparent wind at 10 m in the boat frame.
func _windage(a10: Vector2) -> void:
	var va: float = a10.length()
	if va < 1e-6:
		return
	var beta: float = atan2(-a10.y, -a10.x)
	var area: float = cfg.windage_front_m2 * absf(cos(beta)) + cfg.windage_side_m2 * absf(sin(beta))
	var force: Vector2 = a10 / va * (0.5 * cfg.air_density * va * va * cfg.windage_cd * area)
	_fu += force.x
	_fw += force.y
	_n += cfg.windage_x_m * force.y
	# #71: heeled, the rig and topsides show less side area and the arm shortens, as the
	# sails' cos^2 (without it bare poles in hurricane gusts rolled the boat over and over).
	_m_heel += force.y * cfg.windage_z_m * cos(heel) * cos(heel)


func _residuary(fn: float) -> float:
	var t: PackedVector2Array = cfg.residuary_fn
	var last: int = t.size() - 1
	if fn <= t[0].x:
		return t[0].y
	for i in range(1, t.size()):
		if fn <= t[i].x:
			return lerpf(t[i - 1].y, t[i].y, (fn - t[i - 1].x) / (t[i].x - t[i - 1].x))
	var slope: float = (t[last].y - t[last - 1].y) / (t[last].x - t[last - 1].x)
	return t[last].y + slope * (fn - t[last].x)


## Righting arm (m, before gz_scale) at heel_deg >= 0.
func _gz(heel_deg: float) -> float:
	var d: PackedFloat32Array = cfg.gz_deg
	var g: PackedFloat32Array = cfg.gz_m
	for i in range(1, d.size()):
		if heel_deg <= d[i]:
			return lerpf(g[i - 1], g[i], (heel_deg - d[i - 1]) / (d[i] - d[i - 1]))
	return g[g.size() - 1]


## Heave, pitch and wave roll follow the water through second-order filters (no forces).
func _step_visual(n: int, h: float) -> void:
	var f: Vector2 = forward()
	var s: Vector2 = starboard()
	var hb: float = Waves.height(pos + f * cfg.vis_bow_x_m)
	var hs: float = Waves.height(pos - f * cfg.vis_bow_x_m)
	var hp: float = Waves.height(pos - s * cfg.vis_side_y_m)
	var hst: float = Waves.height(pos + s * cfg.vis_side_y_m)
	var t_height: float = Waves.height(pos)
	# #118: the hull goes up and down whole with a long wave; only the rest goes through the filter
	# (its lag would leave the hull metres off a 100 ft sea).
	var long_h: float = Waves.swell_height(pos) - Waves.tide_m if Waves.swell != null else 0.0
	vis_height -= vis_long
	t_height -= long_h
	vis_long_rate = (long_h - vis_long) / (float(n) * h)
	vis_long = long_h
	var t_pitch: float = atan2(hb - hs, 2.0 * cfg.vis_bow_x_m)
	var t_roll: float = atan2(hp - hst, 2.0 * cfg.vis_side_y_m)
	var om: float = TAU / maxf(cfg.heave_period_s, 0.01)
	var c: float = 2.0 * cfg.heave_damping * om
	var k: float = om * om
	for i in n:
		vis_height_rate += h * (k * (t_height - vis_height) - c * vis_height_rate)
		vis_height += h * vis_height_rate
		vis_pitch_rate += h * (k * (t_pitch - vis_pitch) - c * vis_pitch_rate)
		vis_pitch += h * vis_pitch_rate
		vis_wave_roll_rate += h * (k * (t_roll - vis_wave_roll) - c * vis_wave_roll_rate)
		vis_wave_roll += h * vis_wave_roll_rate
	vis_height += vis_long


func to_dict() -> Dictionary:
	var d: Dictionary = {
		"x": pos.x,
		"z": pos.y,
		"reef": reef,
		"main_lift_enabled": main_lift_enabled,
		"jib_side_mode": jib_side_mode,
		"jib_poled": jib_poled,
		"dismasted": dismasted,
	}
	for key: String in _SAVE_FLOATS:
		d[key] = get(key)
	return d


func from_dict(d: Dictionary) -> void:
	pos = Vector2(float(d.get("x", pos.x)), float(d.get("z", pos.y)))
	reef = int(d.get("reef", reef))
	main_lift_enabled = bool(d.get("main_lift_enabled", main_lift_enabled))
	jib_side_mode = int(d.get("jib_side_mode", jib_side_mode))
	jib_poled = bool(d.get("jib_poled", jib_poled))
	dismasted = bool(d.get("dismasted", dismasted))
	for key: String in _SAVE_FLOATS:
		if d.has(key):
			set(key, float(d[key]))
