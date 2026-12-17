class_name PerfPanel
extends PanelContainer
## Debug F3 (#92): performance and live boat state in small monospace text, top left
## under the HUD mode chip. stats() gives the performance numbers to scripts (quality loop).
## Debug tooling: its text is not translated (excluded from release builds).

const KN: float = 0.514444
## Inside a Control "Anchor" names Control.Anchor, so the boat's Anchor class goes by this.
const BoatAnchor := preload("res://boat/anchor.gd")
const FONT_PX: int = 12
const WINDOW_S: float = 1.0  # frame time average and max over this many real seconds
const FONT_NAMES: PackedStringArray = ["Menlo", "DejaVu Sans Mono", "Consolas", "monospace"]

var world: Node  # the World (sim_step_usec, physics_ticks, boat())
var label: Label

var _frames: Array[Vector2] = []  # (real time s, frame ms) inside the window
var _clock_s: float = 0.0
var _last_ticks: int = -1
var _ticks_per_frame: int = 0
var _sim_ms: Array[Vector2] = []


func _init() -> void:
	name = "PerfPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.7)
	sb.set_content_margin_all(6.0)
	add_theme_stylebox_override(&"panel", sb)
	label = Label.new()
	label.name = "Text"
	var font := SystemFont.new()
	font.font_names = FONT_NAMES
	label.add_theme_font_override(&"font", font)
	label.add_theme_font_size_override(&"font_size", FONT_PX)
	label.add_theme_color_override(&"font_color", Color(0.85, 1.0, 0.85))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)


func _process(delta: float) -> void:
	if not visible:
		return
	_sample(delta)
	label.text = text()


## fps, frame_ms_avg, frame_ms_max (last second), sim_step_ms (last), sim_step_ms_max (last
## second), ticks_per_frame (World physics ticks this frame), substeps_per_tick (BoatPhysics),
## draw_calls, memory_mb (static).
func stats() -> Dictionary:
	var fm: Vector2 = PerfPanel.frame_avg_max(_frames)
	var avg: float = fm.x
	var mx: float = fm.y
	var sim_ms: float = float(world.get("sim_step_usec")) / 1000.0 if world != null else 0.0
	var sim_max: float = 0.0
	for s: Vector2 in _sim_ms:
		sim_max = maxf(sim_max, s.y)
	return {
		"fps": Engine.get_frames_per_second(),
		"frame_ms_avg": avg,
		"frame_ms_max": mx,
		"sim_step_ms": sim_ms,
		"sim_step_ms_max": sim_max,
		"ticks_per_frame": _ticks_per_frame,
		"substeps_per_tick": _substeps_per_tick(),
		"draw_calls":
		RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
		),
		"memory_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
	}


## The whole overlay text: performance, boat state, clock.
func text() -> String:
	var s: Dictionary = stats()
	var lines: PackedStringArray = PackedStringArray()
	lines.append(
		"FPS %3d   frame %5.2f ms avg  %5.2f max" % [s["fps"], s["frame_ms_avg"], s["frame_ms_max"]]
	)
	lines.append("sim_step %5.2f ms  (max %5.2f)" % [s["sim_step_ms"], s["sim_step_ms_max"]])
	lines.append(
		"ticks/frame %d  sub-steps/tick %d" % [s["ticks_per_frame"], s["substeps_per_tick"]]
	)
	lines.append("draw calls %d   mem %.1f MB" % [s["draw_calls"], s["memory_mb"]])
	var ml: MarineLife = world.get("marine_life") as MarineLife if world != null else null
	if ml != null:
		lines.append(PerfPanel.wildlife_line(ml))
	var lp: LegPlanner = world.get("leg_planner") as LegPlanner if world != null else null
	if lp != null:
		lines.append(lp.status_line())  # #17
	var ice: IceField = world.get("ice_field") as IceField if world != null else null
	if ice != null:
		lines.append(IceDebug.status_line(ice))  # #18
	var boat: PlayerBoat = world.call("boat") as PlayerBoat if world != null else null
	if boat != null:
		lines.append("")
		lines.append_array(PerfPanel.boat_lines(boat))
	lines.append("")
	lines.append_array(PerfPanel.clock_lines())
	return "\n".join(lines)


## Issue #61: marine life cost (sim step and fish schools, ms), animals and drawn schools.
static func wildlife_line(ml: MarineLife) -> String:
	return (
		"wildlife %.2f ms (max %.2f)  fish %.2f ms  animals %d  schools %d/%d"
		% [
			ml.step_usec / 1000.0,
			ml.step_usec_max / 1000.0,
			ml.fish.update_usec / 1000.0,
			ml.active().size(),
			ml.fish.drawn_count(),
			ml.fish.count(),
		]
	)


static func boat_lines(boat: PlayerBoat) -> PackedStringArray:
	var p: BoatPhysics = boat.physics
	var out: PackedStringArray = PackedStringArray()
	out.append("SOG %5.2f kn  STW %5.2f kn" % [p.sog / KN, p.stw / KN])
	out.append("HDG %05.1f°  COG %05.1f°" % [_deg360(p.heading), _deg360(p.cog)])
	out.append("TWS %5.2f kn  TWA %+6.1f°" % [p.tws / KN, rad_to_deg(p.twa)])
	out.append("AWS %5.2f kn  AWA %+6.1f°" % [p.aws / KN, rad_to_deg(p.awa)])
	out.append(
		(
			"heel %+5.1f°  leeway %+5.1f°  rudder %+5.1f°"
			% [rad_to_deg(p.heel), rad_to_deg(p.leeway), rad_to_deg(p.rudder)]
		)
	)
	out.append("sheets main %.2f  jib %.2f" % [p.main_sheet, p.jib_sheet])
	(
		out
		. append(
			(
				"AoA main %+5.1f°%s  jib %+5.1f°%s"
				% [
					rad_to_deg(p.main_aoa),
					_flags(p.main_luffing, p.main_stalled),
					rad_to_deg(p.jib_aoa),
					_flags(p.jib_luffing, p.jib_stalled),
				]
			)
		)
	)
	var c: BoatControls = boat.controls
	out.append(
		(
			"reef %d  furl %.2f  main %s"
			% [p.reef, p.jib_furl, BoatControls.MainState.keys()[c.main_state]]
		)
	)
	var m: Motor = boat.motor
	out.append(
		(
			"engine %s  throttle %+.2f  fuel %.1f l"
			% [Motor.State.keys()[m.state], m.throttle, m.fuel_l]
		)
	)
	var a: BoatAnchor = boat.anchor
	out.append(
		(
			"anchor %s  rode %.1f m%s"
			% [BoatAnchor.State.keys()[a.state], a.rode_out, "  DRAGGING" if a.dragging else ""]
		)
	)
	var ap: Autopilot = boat.autopilot
	(
		out
		. append(
			(
				"auto %s  %s %s  %s"
				% [
					"ON" if ap.enabled else "off",
					Autopilot.Phase.keys()[ap.phase],
					Autopilot.Mode.keys()[ap.mode],
					ap.status_text,
				]
			)
		)
	)
	return out


static func clock_lines() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	out.append(
		(
			"day %d  %s  day_rate %.1f  warp ×%d"
			% [
				Clock.day(),
				TimePanel.hhmm(Clock.time_of_day()),
				Clock.day_rate,
				Clock.steps_per_frame()
			]
		)
	)
	out.append("sim_time %.1f s  game_time %.0f s" % [Clock.sim_time, Clock.game_time])
	return out


## (average, max) frame ms of a window of (real time s, frame ms) samples. The F3 panel and the
## always-on FpsCounter (#101) both read their numbers through this and push_frame.
static func frame_avg_max(frames: Array[Vector2]) -> Vector2:
	var sum: float = 0.0
	var mx: float = 0.0
	for f: Vector2 in frames:
		sum += f.y
		mx = maxf(mx, f.y)
	return Vector2(sum / float(frames.size()) if not frames.is_empty() else 0.0, mx)


## Adds this frame at real time clock_s to the window and drops samples older than WINDOW_S.
static func push_frame(frames: Array[Vector2], clock_s: float, delta: float) -> void:
	frames.append(Vector2(clock_s, delta * 1000.0))
	while not frames.is_empty() and frames[0].x < clock_s - WINDOW_S:
		frames.pop_front()


func _sample(delta: float) -> void:
	_clock_s += delta
	PerfPanel.push_frame(_frames, _clock_s, delta)
	if world == null:
		return
	var ticks: int = int(world.get("physics_ticks"))
	_ticks_per_frame = ticks - _last_ticks if _last_ticks >= 0 else 0
	_last_ticks = ticks
	_sim_ms.append(Vector2(_clock_s, float(world.get("sim_step_usec")) / 1000.0))
	while not _sim_ms.is_empty() and _sim_ms[0].x < _clock_s - WINDOW_S:
		_sim_ms.pop_front()


func _substeps_per_tick() -> int:
	var boat: PlayerBoat = world.call("boat") as PlayerBoat if world != null else null
	if boat == null:
		return 0
	var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	return maxi(1, ceili(dt * boat.physics.cfg.substep_hz - 1e-9))


static func _deg360(a: float) -> float:
	return fposmod(rad_to_deg(a), 360.0)


static func _flags(luffing: bool, stalled: bool) -> String:
	if luffing:
		return " luff"
	return " stall" if stalled else ""
