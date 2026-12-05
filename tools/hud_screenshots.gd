extends Node
## Renders the play scene at 1280 x 800 and saves the HUD reference stills for the quality loop:
## tests/reference/hud_v3_sailing.png and hud_v3_motoring.png (ticket 11). Needs a window:
## godot --path . res://tools/hud_screenshots.tscn

const OUT_DIR := "res://tests/reference/"
const SIZE := Vector2i(1280, 800)
const WARMUP_S: float = 25.0
const KN: float = 0.514444

var _world: Node
var _boat: PlayerBoat


func _ready() -> void:
	DisplayServer.window_set_size(SIZE)
	_run.call_deferred()


func _run() -> void:
	_world = (load("res://world/world.tscn") as PackedScene).instantiate()
	add_child(_world)
	_boat = _world.get_node("PlayerBoat") as PlayerBoat
	await get_tree().process_frame
	InputRouter.set(&"_last_device", Glyphs.DEVICE_DECK)  # chips as in the mockups
	var ap: Autopilot = _boat.autopilot
	# sailing: close hauled on starboard tack toward a destination upwind, sheets trimmed by
	# auto-sail during the warm-up, then hand sailing for the still
	_boat.physics.heading = deg_to_rad(30.0)
	ap.set_destination(_boat.physics.pos + Vector2(1200.0, -2600.0), &"point")
	ap.toggle()
	await _wait(WARMUP_S)
	ap.enabled = false
	ap.status_text = ""
	(_world.get_node("Hud") as Hud).event_bar.clear()
	await _wait(1.0)
	await _shot("hud_v3_sailing.png")
	# motoring: main down, jib furled, engine ahead
	var c: BoatControls = _boat.controls
	c.reef = 2  # skip the two reef changes: the main drops from reef 2
	_boat.physics.reef = 2
	c.cmd_hoist_or_drop()
	c.cmd_furl_hold(true)
	_boat.motor.cmd_toggle()
	await _wait(3.0)
	_boat.motor.cmd_set_step(3)
	await _wait(30.0)
	c.cmd_furl_hold(false)
	(_world.get_node("Hud") as Hud).event_bar.clear()
	await _wait(1.0)
	await _shot("hud_v3_motoring.png")
	get_tree().quit(0)


func _wait(s: float) -> void:
	var t: float = 0.0
	while t < s:
		await get_tree().process_frame
		t += get_process_delta_time()


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img.get_size() != SIZE:
		img.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	img.save_png(OUT_DIR + file)
	print("saved ", OUT_DIR + file)
