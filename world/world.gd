extends Node3D
## Play scene. Owns the simulation step (sim_step: clock, waves, wind, boat systems, physics in
## a fixed order), holds the player boat and its grounding contact, the chase camera rig, the
## HUD, the birds, the pause menu, the weather (#45) and the sun and moon (#46), loads
## the region (#79): islands, sea floor, depth and shelter maps, and runs skip time (ticket
## #46: pause menu > Skip time while anchored), the full chart (#53), the sound (ticket
## #58: AudioDirector), the marine life (#61: MarineLife, stepped in sim_step) and the hull
## leak and towing (#81: HullState and Tow, ticked in sim_step after the physics; #71's
## HeavyWeather after them) and the
## hull contact with docks, pilings and boats (#90: HullContact, inside the physics) and
## the region's navigation marks and lights (#91: MarksLayer) and reef surf, and automatic
## docking (#55: DockingSequence with its dock zones, marina gates and mooring pickup,
## ticked after the boat; the trade screen shell) and the economy (#56: Economy, ticked
## after every clock change; its Market, Contracts and Services tabs on the trade screen) and
## saving and loading (#57: every system registers with SaveGame; Game.pending_load is
## restored before the first sim_step; the pause menu's quick Save and Load) and the new game
## setup and first-time hints (#76: Game.new_game_options, Hints; the main menu's
## background runs a World in attract mode) and the save slots, autosave and staged loading
## (#78: SaveItems in the pause menu, Autosave, build_steps for WorldLoader's loading
## screen) and passage mode (#80: Passage; sim_step repeats its inner step) and Learn
## (#82: in Learn mode with Game.pending_lesson, LearnSetup sets the lesson's start state
## and adds a LessonRunner, ticked at the end of every step; InputRouter.sim_tick first, for
## input recordings and their playback) and the crew-overboard practice (#65: MobPractice,
## ticked after HeavyWeather; its MOB pill and chart symbols) and the AI traffic (#66:
## Traffic, stepped before the boat; its fleet in Cruise, the attract scene and Learn lessons
## with ai_traffic) and the Cruise skills logbook (#72: Logbook, ticked after HeavyWeather).
## Issue #83: Learn's manual docking (ManualDocking, ticked after DockingSequence; Learn only).
## Issue #85: the boat's systems (boat_systems, the PlayerBoat's BoatSystems, saved after the
## hull) and their Systems overlay over the HUD (Cruise and Learn).
## Issue #86: emergencies and breakdowns (emergencies, the PlayerBoat's Emergencies, ticked after
## the docking and before the hull; saved after the systems).
## Issue #87: Learn's thick fog (fog, a FogOverlay in every Learn World; stepped before the
## weather) and the AI boats' fog signals.

const KN: float = 0.514444
const START_WIND_FROM_DEG: float = 75.0  # open water (no region): trade wind from 075°
const START_WIND_KN: float = 11.0
const START_GUSTINESS: float = 0.6  # sunny
const DEBUG_SPEED_STEP_MPS: float = 1.0
const DEBUG_DIR_STEP_DEG: float = 10.0
const DEBUG_SEABED_DEPTH_M: float = 6.0  # F9: test anchorage, 6 m of sand everywhere
const MAX_DELTA: float = 0.1  # a long frame never advances the simulation more than this
## Debug panels (#92), loaded by path so release builds can leave ui/debug/ out.
const DEBUG_ROOT_SCENE := "res://ui/debug/debug_root.tscn"
const FPS_LAYER: int = 11  # above the HUD (10), below the pause menu and debug panels
const SKIP_STEP_S: float = 600.0  # skip time runs in 10 game-minute steps
const SKIP_FADE_S: float = 0.3
const SWAP_FADE_S: float = 0.6  # #9: the boatyard's boat swap fades out before the reload
const ORDER_SKIP: int = 50  # pause menu order
const TIDE_KEEL_M: float = 0.3  # skip time stops when the tide leaves less water under the keel
const ALARM_EVERY: int = 15  # sim steps between shallow alarm checks (4 a second)
const FULL_CHART_SCENE := preload("res://ui/chart/full_chart.tscn")
const TOW_PROMPT_SCENE := preload("res://ui/tow_prompt.tscn")
const TRADE_SCREEN_SCENE := preload("res://ui/trade/trade_screen.tscn")
const HINT_CARD_SCENE := preload("res://ui/hud/hint_card.tscn")
const COMMAND_WHEEL_SCENE := preload("res://ui/hud/command_wheel.tscn")
const COMMAND_CAPTION_SCENE := preload("res://ui/hud/command_caption.tscn")
const SYSTEMS_OVERLAY_SCENE := preload("res://ui/systems/systems_overlay.tscn")

## The region to sail in (RegionIndex.path_for(id); #76's new game sets it); default the
## index's first region, or the one the F2 menu or a --region=<id> argument chose
## (RegionIndex.play_path, #74); empty = open water with no islands (headless course tests).
@export_file("*.tres") var region_path: String = RegionIndex.play_path()
## Treat this World as the game start even when it is not the tree's current scene (tests).
var force_game_start: bool = false
## Issue #76: the main menu's background (set before it enters the tree): no FPS counter, debug
## panels, quick save or hints; the menu hides the HUD and disables the pause menu itself.
var attract: bool = false

var region: RegionData  # null in open water
var islands: Array[Island] = []
var marks_layer: MarksLayer  # #91: buoys, beacons, lighthouses and their lights
var seabed_mesh: SeabedMesh
var grounding: Grounding  # the boat's ground contact; runs inside physics.step (#51)
var hull_contact: HullContact  # docks, pilings and boats (#90); inside physics.step
var weather: Weather  # #45; also Weather.main
var celestial: Celestial  # #46: sun and moon; also Celestial.main
var sky: SkyController  # #47: sky shader and clouds; also SkyController.main
var rain: Rain  # #48: streaks and rings, follows Weather.main.rain
var lightning: Lightning  # #48: strikes at Weather.main.lightning_per_min
var squalls: Squalls  # #49: dark cells with a wind jump; also Squalls.main
## Skip time stop checks (#46), each () -> String: a non-empty message stops the skip
## after the step it fires in. Tide (#69), contract deadline (#56) and squall (#49) checks append.
var skip_checks: Array[Callable] = []
## Called with the step's game seconds on each skip step (tides, #69).
var skip_hook: Callable = Callable()
var skipping: bool = false  # a skip (with its fades) is running
var fps_counter: FpsCounter  # #101: always on, every build; null in clean renders
var debug_root: CanvasLayer  # F2-F5 panels (#92); null unless Game.debug_build
var sim_step_usec: int = 0  # wall-clock time of the last sim_step in play (F3 overlay only)
var physics_ticks: int = 0  # sim_step calls from _physics_process so far (F3 overlay)
var track := TrackRecorder.new()  # #52: the boat's track for the charts
var plot := PlotLayer.new()  # #68: chart plotting (saved after the track)
var shallow_alarm := ShallowAlarm.new()  # #52: ticked every ALARM_EVERY sim steps
var full_chart: FullChart  # #53: View hold / G
var audio: AudioDirector  # #58: continuous layers, mix rules, one-shots on events
var marine_life: MarineLife  # #61: fish schools, dolphins, turtles, mantas, sharks, whales
var hull_state: HullState  # #81: leak, bilge water, pumps
var boat_systems: BoatSystems  # #85: the boat's BoatSystems (the command wheel calls it)
var emergencies: Emergencies  # #86: the boat's Emergencies (lesson C13 starts them)
var systems_overlay: SystemsOverlay  # #85: null in the attract scene
var tow: Tow  # #81: tow offers, the tow, the hurricane rescue
var heavy_weather: HeavyWeather  # #71: heel warnings, squall reef, shelter run
var mob: MobPractice  # #65: pause menu > Boat > Man overboard drill
var traffic: Traffic  # #66: AI boats, the rules of the road, the collision warning
var ice_field: IceField  # #18: null when the region has no calving glacier
var fog: FogOverlay  # #87: Learn only (off until the lesson or a checker turns it on)
## Issue #72: the Cruise skills logbook and its checkers (#67's channels, #68's fixes and
## the other rules); null in Learn, the attract scene and other modes.
var logbook: Logbook
## Issue #66: put the region's fleet on the water even when this is not the player's game
## (tests, quality scenarios); set before the World enters the tree.
var ai_traffic: bool = false
## Issue #18: contact ice (bergy bits and growlers that can hole the boat, the chart zone, the
## stops) even when this is not the player's Cruise game (tests, quality scenarios); set before
## the World enters the tree. Without it the field shows brash only.
var ice: bool = false
## Issue #17: run the leg planner (encounters on harbour legs) even when this is not the player's
## Cruise game (quality scenarios); set before the World enters the tree.
var leg_encounters: bool = false
## Issue #118: big seas (the weather sets the wave height) even when this is not the player's Cruise
## game (quality scenarios, the frame-time probe); set before the World enters the tree.
var big_seas: bool = false
var leg_planner: LegPlanner  # #17; off (held) unless Cruise or leg_encounters
var docking: DockingSequence  # #55: docking, the docked state, moorings
var manual_docking: ManualDocking  # #83: Learn only (secure by hand, moorings); else null
var command_wheel: CommandWheel  # #84: Learn only (crew calls and the horn); else null
var trade_screen: TradeScreen  # #55: opens when docked
var economy: Economy  # #56: money, hold, markets, contracts; also Economy.main
## Issue #80: passage mode (SaveRules reads `active`); null in the attract scene.
var passage: Passage = null
var time_warp: TimeWarp = null  # #16: null in the attract scene
var save_items: SaveItems  # #78: pause menu Save / Load (the slot screen)
var autosave: Autosave  # #78: null in the attract scene and in Learn
## Issue #78: WorldLoader sets this before adding the World: _ready only reads the game to load
## and the loader runs build_steps() one per frame (else _ready runs them all at once).
var staged: bool = false
var graphics: GraphicsApplier  # #77: graphics and display settings, applied live
var hints: Hints  # #76: first-time hints (a game start in Cruise only); null otherwise
var lesson: LessonData  # #82: the Learn lesson this World runs, or null
var lesson_runner: LessonRunner  # #82: null outside a lesson
## Issue #82: LessonHarness builds a lesson World without its brief, cards and results.
var lesson_ui: bool = true
var _alarm_ticks: int = 0

var _skip_start_kind: WeatherKind
var _load_d: Dictionary = {}  # the save to apply (Game.pending_load at _ready)
var _new_game: Dictionary = {}  # the New game options (Game.new_game_options at _ready)
var _islands_root: Node3D
var _stage: int = 0  # build_next
var _island_i: int = 0
var _region_t0: int = 0
var _fade: ColorRect

@onready var _ocean: Node3D = $Ocean
@onready var _rig: CameraRig = $CameraRig
@onready var _boat: PlayerBoat = $PlayerBoat
@onready var _hud: Hud = $Hud
@onready var _birds: Birds = $Birds
@onready var _pause_menu: PauseMenu = $PauseMenu


## Issue #104: a World launched as the game (a direct child of the root: the main scene, or
## later a scene change from the main menu; current_scene is not set yet in _enter_tree) opens
## at TimeConfig.start_time_game_h on day 1, unless a caller already chose the time
## (Clock.start_set: menu, lesson, loaded save). Runs in _enter_tree, before any child's _ready
## reads the clock. Scenario, triangle and headless runners, tools and tests add the World under
## their own scene, so it never applies to them and they keep the time they set.
## Issue #76: a new game from the main menu (Game.new_game_options) starts at its chosen hour.
func _enter_tree() -> void:
	var load_d: Dictionary = Game.pending_load
	if not load_d.is_empty():  # #57: a loaded game keeps its saved time
		Clock.from_dict((load_d.get("systems", {}) as Dictionary).get("clock", {}))
	elif is_new_game():
		var h: float = float(Game.new_game_options.get("start_hour", 0.0))
		Clock.set_start(1, h if h > 0.0 else Clock.config.start_time_game_h)
	elif is_game_start():
		Clock.set_start(1, Clock.config.start_time_game_h)


func is_game_start() -> bool:
	if Clock.start_set:
		return false
	return _launched_as_game()


## A new game from the main menu's New game screen (its options wait in Game.new_game_options).
func is_new_game() -> bool:
	return not attract and not Game.new_game_options.is_empty() and _launched_as_game()


## Issue #78: the player's game (the scene tree's World, or a test's force_game_start), not a
## test, tool or quality World: only this one autosaves.
func is_game_world() -> bool:
	return not attract and _launched_as_game()


func _launched_as_game() -> bool:
	return force_game_start or (is_inside_tree() and get_parent() == get_tree().root)


func _ready() -> void:
	_load_d = Game.pending_load
	Game.pending_load = {}
	_new_game = {}
	lesson = LearnSetup.pending() if _load_d.is_empty() and not attract else null
	if _load_d.is_empty() and is_new_game() and lesson == null:
		_new_game = Game.new_game_options
	Game.new_game_options = {}
	if lesson != null:  # #82: the lesson's clock, seed and region
		region_path = LearnSetup.before_build(lesson)
	elif not _load_d.is_empty():  # #57: the save's region, seed and mode, then a new game
		region_path = SaveGame.region_path(_load_d)
		Game.set_seed(str(_load_d.get("seed_text", Game.seed_text)))
		Game.mode = StringName(str(_load_d.get("game_mode", "cruise")))
	elif not _new_game.is_empty():  # #76: the New game screen's region and seed
		var rid := StringName(str(_new_game.get("region", RegionIndex.default_id())))
		region_path = RegionIndex.path_for(rid)
		Game.set_seed(str(_new_game.get("seed_text", Game.seed_text)))
		Game.mode = &"cruise"
	Waves.reset_phase()
	ClayLook.prepare_build()  # art style test: bevelled builders before the islands build
	if staged:  # nothing but the sea floor worker runs until the last step
		process_mode = Node.PROCESS_MODE_DISABLED
		_pause_menu.disabled = true
		return
	while not bool(build_next()["done"]):
		pass


## Issue #78: runs the next build step and returns { "fraction": float (progress once it is
## done), "label": String (tr key), "wait": Callable (-> bool: the step's background work is
## finished; WorldLoader waits frames until then; invalid = nothing to wait for), "done": bool
## (the World is complete) }. Steps: region data and Seabed, the islands one by one, marks and
## the sea floor mesh, the chart bake (staged only), every system with the docks, the save or
## new game, then live (physics on). _ready runs them all at once unless staged.
func build_next() -> Dictionary:
	var out: Dictionary = {"fraction": 1.0, "label": "", "wait": Callable(), "done": true}
	match _stage:
		0:
			_load_region_data()
			_stage = 1
			out = _st(0.10, "LOADING_REGION")
		1:
			var n: int = region.islands.size() if region != null else 0
			if _island_i < n:
				_build_island(region.islands[_island_i])
				_island_i += 1
				out = _st(0.10 + 0.50 * float(_island_i) / float(n), "LOADING_ISLANDS")
			else:
				_stage = 2
				out = build_next()
		2:
			_finish_region()
			_stage = 3
			out = _st(0.75, "LOADING_SEABED", _seabed_ready)
		3:
			if staged and region != null:
				ChartBaseBaker.atlas_for(region, self)  # warm the chart's cache behind the screen
			_stage = 4
			out = _st(0.85, "LOADING_CHART")
		4:
			_build_systems()
			_stage = 5
			out = _st(0.90, "LOADING_MARKS")
		5:
			_apply_start()
			_stage = 6
			out = _st(0.95, "LOADING_SAVE")
		6:
			if staged:
				_pause_menu.disabled = attract
				process_mode = Node.PROCESS_MODE_INHERIT
				if seabed_mesh != null:
					seabed_mesh.process_mode = Node.PROCESS_MODE_INHERIT
			_stage = 7
			out = _st(1.0, "LOADING_WARMUP")
			out["done"] = true
	return out


static func _st(f: float, label: String, wait: Callable = Callable()) -> Dictionary:
	return {"fraction": f, "label": label, "wait": wait, "done": false}


func _seabed_ready() -> bool:
	return seabed_mesh == null or not seabed_mesh.is_busy()


## Everything after the region: wind, weather, HUD wiring, chart, birds, wildlife, skip time,
## docking, tow, economy, audio, debug, the save registry, autosave.
func _build_systems() -> void:
	var from_deg: float = START_WIND_FROM_DEG
	grounding = Grounding.new(_boat.physics, _boat.boat_type.grounding)  # #110
	hull_contact = HullContact.new(_boat.physics)
	Events.towed.connect(_on_towed)
	if region != null:
		from_deg = region.prevailing_from_deg
	Wind.main = Wind.new(
		Game.rng_seed(Game.RNG_WIND), deg_to_rad(from_deg), START_WIND_KN * KN, START_GUSTINESS
	)
	if region != null:
		RegionLoader.attach_wind(Wind.main)  # #54: island shadows, before squalls
	_add_weather()
	_rig.target = _boat
	_ocean.set("follow_target", _rig.look_target)
	_hud.boat = _boat
	_hud.rig = _rig
	shallow_alarm.anchor = _boat.anchor
	_hud.shallow_alarm = shallow_alarm
	_hud.track = track
	_pause_menu.autopilot = _boat.autopilot
	_add_full_chart()
	_birds.boat = _boat
	_birds.stormy_source = func() -> bool: return weather.is_stormy()
	_birds.sun_elevation_source = func() -> float:
		return deg_to_rad(SunCalc.elevation_deg(Clock.game_time))
	_birds.setup(islands)
	_add_marine_life()
	skip_checks.append(_check_stormy)
	skip_checks.append(squalls.skip_check)
	skip_checks.append(_check_tide_keel)
	if not skip_hook.is_valid():
		skip_hook = func(_step: float) -> void: Waves.tide_m = Seabed.tide_m()
	PauseMenu.register_item(
		&"skip_time",
		"PAUSE_SKIP_TIME",
		ORDER_SKIP,
		open_skip_page,
		can_skip,
		func() -> bool: return Game.mode != &"learn",
		func() -> String: return tr("SKIP_ONLY_ANCHORED"),
		PauseMenu.PAGE_BOAT
	)
	_add_fade()
	_add_docking()
	if Game.mode == &"learn" and not attract:
		_add_manual_docking()
		_add_command_wheel()
	_add_tow()
	if not attract:
		_add_systems_overlay()
	_add_economy()
	_add_audio()
	if not attract:
		_add_passage()
	_add_emergencies()
	_add_mob()
	_add_traffic()
	_add_ice_field()
	_add_leg_planner()
	_add_big_seas()
	if Game.mode == &"learn" and not attract:
		_add_fog()
	_add_logbook()
	if not attract:
		time_warp = TimeWarp.attach(self)
	if not FpsCounter.clean_render and not attract:
		_add_fps_counter()
	if Game.debug_build and not attract:
		_add_debug_root()
	_register_saves()


## The save (#57) or the new game (#76), then the hints.
func _apply_start() -> void:
	if time_warp != null:
		time_warp.reset()  # #16: a load or a new game starts at ×1
	if not _load_d.is_empty():
		SaveGame.apply(self, _load_d)
	if not _new_game.is_empty():
		_start_new_game(_new_game)
	if not attract and Game.mode == &"cruise" and _launched_as_game():
		_add_hints()
	if ice_field != null:
		ice_field.start()  # a new game, or a save with no ice: the warm start, behind the screen
	_load_d = {}
	if lesson != null:
		lesson_runner = LearnSetup.apply(self, lesson, lesson_ui)
	Waves.update_swell(0.0, weather)  # #118: the first picture has its sea


func _exit_tree() -> void:
	Waves.stop_swell()
	PauseMenu.unregister_item(&"skip_time")
	if SaveGame.owner == self:
		SaveGame.clear_registry()
	if Events.towed.is_connected(_on_towed):
		Events.towed.disconnect(_on_towed)
	if region != null:
		RegionLoader.clear()  # the next World (or test) starts from a clean Seabed


## The weather starts sunny (the wind above) and plans the next game day from the seed. The
## World's Environment is copied first: the scene's sub-resource is shared by every instance.
func _add_weather() -> void:
	weather = Weather.new()
	add_child(weather)
	weather.setup(Game.rng_seed(Game.RNG_WEATHER), region)
	celestial = Celestial.new()
	add_child(celestial)
	celestial.update(Clock.game_time)
	var we: WorldEnvironment = $WorldEnvironment
	we.environment = we.environment.duplicate() as Environment
	sky = SkyController.new()  # #47: the background and the fog colour
	if region != null:
		sky.grey = clampf(float(region.sky_palette.get("grey", 0.0)), 0.0, 1.0)  # #74
	add_child(sky)
	weather.sky = sky
	sky.attach(we.environment)
	weather.attach(we.environment)
	graphics = GraphicsApplier.new()
	graphics.name = "GraphicsApplier"
	graphics.environment = we.environment
	graphics.celestial = celestial
	add_child(graphics)
	var clay := ClayLook.new()  # art style test (F10, SAILING_LOOK=clay)
	clay.name = "ClayLook"
	clay.environment = we.environment
	clay.world_environment = we
	clay.celestial = celestial
	add_child(clay)
	rain = preload("res://world/weather/rain.tscn").instantiate() as Rain
	rain.boat = _boat
	rain.physics = _boat.physics
	rain.look = _rig.look_target
	add_child(rain)
	lightning = Lightning.new()
	lightning.boat = _boat
	add_child(lightning)
	squalls = Squalls.new()
	add_child(squalls)
	squalls.setup(Wind.main)


## Region maps and Seabed (open water when region_path is "").
func _load_region_data() -> void:
	if region_path == "":
		RegionLoader.clear()
		return
	_region_t0 = Time.get_ticks_msec()  # load time print only
	region = RegionLoader.load_region(region_path)
	if region == null:
		return
	_islands_root = Node3D.new()
	_islands_root.name = "Islands"
	add_child(_islands_root)


func _build_island(d: IslandData) -> void:
	var one: Array[Island] = RegionLoader.build_island(_islands_root, region, d)
	islands.append_array(one)


## Marks, the ocean's region maps, the sea floor mesh (built on a worker) and the boat's start.
func _finish_region() -> void:
	if region == null:
		return
	marks_layer = MarksLayer.new()
	marks_layer.name = "Marks"
	add_child(marks_layer)
	marks_layer.setup(region, ground_height)
	_ocean.call("set_region_maps", RegionLoader.ocean_params_for(region))
	seabed_mesh = SeabedMesh.new()
	seabed_mesh.name = "SeabedMesh"
	if staged:
		seabed_mesh.process_mode = Node.PROCESS_MODE_ALWAYS  # polls its worker while World waits
	add_child(seabed_mesh)
	seabed_mesh.build_async()
	_boat.physics.pos = region.start_position
	_boat.physics.heading = deg_to_rad(region.start_heading_deg)
	_boat.snap_visual()
	print(
		(
			"Region %s (%s) loaded in %d ms"
			% [region.display_name, region.id, Time.get_ticks_msec() - _region_t0]
		)
	)


func _physics_process(delta: float) -> void:
	var t0: int = Time.get_ticks_usec()  # timing for the F3 overlay and the passage print only
	sim_step(minf(delta, MAX_DELTA))
	sim_step_usec = Time.get_ticks_usec() - t0
	physics_ticks += 1
	if passage != null:
		passage.frame_done(sim_step_usec)
	if time_warp != null:
		time_warp.frame_done(sim_step_usec)


## One simulation tick (1/60 s in play). The only place the simulation advances, so a headless
## run (tests/helpers/sim_runner.gd) is the same simulation as play. Passage mode (#80)
## (and time warp, #16) run the inner step Clock.steps_per_frame() times: the same simulation;
## its stop rules are checked after each inner step, and a stop ends the frame's loop. Ticket
## #17's leg planner runs once per frame after them, on the frame's real dt.
func sim_step(dt: float) -> void:
	_sim_steps(dt)
	if autosave != null and not Clock.paused:
		autosave.tick(dt)  # #16: real play time, once a frame whatever the warp
	if leg_planner != null:
		leg_planner.frame(dt)


func _sim_steps(dt: float) -> void:
	for i: int in Clock.steps_per_frame():
		if Clock.paused:
			return
		_inner_step(dt)
		if passage != null and passage.active:
			passage.check_step()
			if not passage.active:
				return
		elif time_warp != null and Clock.warp_factor > 1:
			time_warp.check_step()
			if Clock.warp_factor <= 1:
				return


## The ×1 step: clock, weather, wind, waves, the boat and every system after it.
func _inner_step(dt: float) -> void:
	InputRouter.sim_tick()  # #82: input playback and recording
	Clock.advance(dt)
	economy.tick()
	celestial.update(Clock.game_time)
	squalls.boat_pos = _boat.physics.pos
	squalls.boat_heading = _boat.physics.heading
	squalls.tick(dt)
	if fog != null:
		fog.tick(dt)
	weather.tick(dt)
	lightning.tick(dt)
	Waves.time = Clock.sim_time
	Waves.tide_m = Seabed.tide_m()  # #69: 0 in open water
	Wind.main.step(dt)
	var sf: Vector2 = Wind.main.speed_from_at(_boat.physics.pos)
	Waves.phase_anchor = _boat.physics.pos
	Waves.update_sea_state(dt, sf.x, sf.y)
	Waves.update_swell(dt * Clock.day_rate, weather)  # #118: its changes run on game time
	traffic.tick(dt)
	if ice_field != null:
		ice_field.step(dt)  # #18
	_boat.sim_step(dt)
	docking.tick(dt)
	if manual_docking != null:
		manual_docking.tick(dt)
	if hints != null:
		hints.tick(dt)
	emergencies.tick(dt)
	hull_state.tick(dt, docking.state == DockingSequence.State.DOCKED)
	tow.tick(dt)
	heavy_weather.tick(dt)
	if logbook != null:
		logbook.tick(dt)
	mob.tick(dt)
	marine_life.step(dt)
	track.update(_boat.physics.pos)
	_alarm_ticks += 1
	if _alarm_ticks >= ALARM_EVERY:
		_alarm_ticks = 0
		# #55: silent while the crew docks, casts off or the boat lies docked.
		shallow_alarm.docked = (
			(
				docking.state != DockingSequence.State.NONE
				and docking.state != DockingSequence.State.MOORED
			)
			or (manual_docking != null and manual_docking.state == ManualDocking.State.SECURED)
		)
		shallow_alarm.instruments_on = boat_systems.powered(&"instruments")
		shallow_alarm.tick(_boat.physics)
	if lesson_runner != null:
		lesson_runner.tick(dt)


## A tow placed the boat at a berth: the contact episode it was in is over.
func _on_towed(_dock_id: StringName, _cost: float, _free: bool) -> void:
	hull_contact.reset()


# --- skip time (#46) ---


## Skip time is offered while anchored with the anchor SET and not dragging, docked or on a
## mooring (#55).
func can_skip() -> bool:
	if skipping:
		return false
	if docking != null and docking.is_docked():
		return true
	var a: Anchor = _boat.anchor
	return a != null and a.state == Anchor.State.SET and not a.dragging


## Pause menu > Skip time: the targets with their times.
func open_skip_page() -> void:
	var page := SkipTimePage.new(self)
	page.build()
	_pause_menu.push_page(page, page.title_key())


## Closes the menu and skips to the next event of this kind behind a 0.3 s fade out and in.
func start_skip(kind: StringName) -> void:
	if not can_skip():
		return
	var target: float = SunCalc.next_event_game_time(Clock.game_time, kind)
	_pause_menu.close()
	skipping = true
	var was_paused: bool = Clock.paused
	Clock.paused = true  # nothing moves during the fades: the boat and sim_time stay put
	var tw: Tween = _fade.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_fade, "color:a", 1.0, SKIP_FADE_S)
	tw.tween_callback(func() -> void: skip_to(target))
	tw.tween_property(_fade, "color:a", 0.0, SKIP_FADE_S)
	tw.tween_callback(
		func() -> void:
			skipping = false
			Clock.paused = was_paused
	)


## Issue #9: the boatyard bought a boat. Closes the trade screen, fades to black and restarts the
## game from `save` (Boatyard.swap_save of a capture) through the loading screen, so the new
## boat is built at its berth.
func swap_boat(save: Dictionary) -> void:
	if trade_screen != null and trade_screen.is_open():
		trade_screen.close()
	var was_paused: bool = Clock.paused
	Clock.paused = true
	var tw: Tween = _fade.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_fade, "color:a", 1.0, SWAP_FADE_S)
	tw.tween_callback(
		func() -> void:
			Clock.paused = was_paused
			Game.pending_load = save
			get_tree().change_scene_to_file(LoadingScreen.SCENE_PATH)
	)


## Runs the skip to game time `target` in 10 game-minute steps: game_time moves (Clock), the
## weather steps for the equivalent real time with the wind set to its target at once, the skip
## hook runs (tides); the boat and sim_time do not move. Stops after the first step a check
## fires in; returns that message ("" when it landed on target).
func skip_to(target: float) -> String:
	_skip_start_kind = weather.target
	var stop: String = ""
	while Clock.game_time < target - 1e-6 and stop == "":
		var step: float = minf(SKIP_STEP_S, target - Clock.game_time)
		Clock.skip_game_seconds(step)
		weather.tick(step / maxf(Clock.day_rate, 1e-6))
		Wind.main.finish_ramp()
		Waves.update_swell(step, weather)
		if skip_hook.is_valid():
			skip_hook.call(step)
		traffic.on_skip(step)
		economy.tick()
		for c: Callable in skip_checks:
			var msg: String = str(c.call())
			if msg != "":
				stop = msg
				break
	celestial.update(Clock.game_time)
	weather.tick(0.0)
	sky.update_now()
	if stop != "":
		Events.message.emit(stop, &"warning")
	return stop


## Skip stop check (#69, spec I6): the tide bringing the keel within TIDE_KEEL_M of the
## bottom (still water at the boat).
func _check_tide_keel() -> String:
	if not Seabed.has_region() or not Seabed.tide_fn.is_valid():
		return ""
	var p: BoatPhysics = _boat.physics
	if Seabed.depth(p.pos) - p.cfg.draft_m < TIDE_KEEL_M:
		return tr("SKIP_STOP_TIDE")
	return ""


## Skip stop check: the weather turning Stormy or worse.
## Issue #71: docked (or moored), the storm does not stop the skip: the boat is in harbour.
func _check_stormy() -> String:
	if docking != null and docking.is_docked():
		return ""
	if weather.is_stormy() and weather.target != _skip_start_kind:
		return tr("SKIP_STOP_STORMY")
	return ""


func _add_fade() -> void:
	var layer := CanvasLayer.new()
	layer.name = "SkipFade"
	layer.layer = 100
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_fade = ColorRect.new()
	_fade.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_fade)


## Highest island ground at world point p (m above MSL; −INF where no island reaches).
func ground_height(p: Vector2) -> float:
	var h: float = -INF
	for isl: Island in islands:
		if (
			isl.data != null
			and isl.data.position.distance_to(p) < IslandShapes.shape(isl.data).reach_m()
		):
			h = maxf(h, isl.height_at(p))
	return h


## Issue #91: the nearest point of any atoll's reef surf band to p (Vector3.INF when none).
func surf_point(p: Vector2) -> Vector3:
	var best := Vector3.INF
	var best_d: float = INF
	for isl: Island in islands:
		if isl.data == null or isl.data.type != IslandData.Type.ATOLL:
			continue
		var q: Vector3 = isl.surf_point(p)
		var d: float = Vector2(q.x, q.z).distance_to(p)
		if d < best_d:
			best_d = d
			best = q
	return best


func boat() -> PlayerBoat:
	return _boat


func get_weather() -> Weather:
	return weather


func hud() -> Hud:
	return _hud


func pause_menu() -> PauseMenu:
	return _pause_menu


## Issue #61: after the region and the weather (it reads the Seabed and the weather kind).
func _add_marine_life() -> void:
	marine_life = MarineLife.new()
	marine_life.boat = _boat.physics
	marine_life.sun_elevation_source = func() -> float:
		return deg_to_rad(SunCalc.elevation_deg(Clock.game_time))
	marine_life.weather_index_source = func() -> int:
		return weather.target.index if weather.target != null else 0
	add_child(marine_life)
	marine_life.setup()


## Issue #55: the docking sequence (zones, gates, moorings) and the trade screen.
func _add_docking() -> void:
	trade_screen = TRADE_SCREEN_SCENE.instantiate() as TradeScreen
	add_child(trade_screen)
	docking = DockingSequence.new()
	docking.name = "Docking"
	docking.hull_contact = hull_contact
	docking.trade_screen = trade_screen
	add_child(docking)
	var dl: Array[DockData] = []
	var ml: Array[MarkData] = []
	if region != null:
		dl.assign(region.docks)
		ml.assign(region.marks)
	docking.setup(_boat, dl, ml)
	_hud.docking = docking
	trade_screen.closed.connect(
		func(cast: bool) -> void:
			if cast:
				docking.cast_off()
	)


## Issue #83 (Learn): manual docking at the region's docks and the moorings' pennants.
func _add_manual_docking() -> void:
	manual_docking = ManualDocking.new()
	manual_docking.name = "ManualDocking"
	var dl: Array[DockData] = []
	var ml: Array[MarkData] = []
	if region != null:
		dl.assign(region.docks)
		ml.assign(region.marks)
	manual_docking.setup(_boat, dl, ml)
	add_child(manual_docking)
	_hud.manual_docking = manual_docking


## Issue #84 (Learn): the crew command wheel, its caption and the horn, over the HUD.
func _add_command_wheel() -> void:
	var cap := COMMAND_CAPTION_SCENE.instantiate() as CommandCaption
	_hud.add_child(cap)
	var horn := HornPlayer.new()
	horn.name = "Horn"
	add_child(horn)
	command_wheel = COMMAND_WHEEL_SCENE.instantiate() as CommandWheel
	command_wheel.boat = _boat
	command_wheel.world = self
	command_wheel.caption = cap
	command_wheel.horn = horn
	_hud.add_child(command_wheel)


## Issue #85: the Systems overlay over the HUD (Menu held, or the pause menu's Systems).
func _add_systems_overlay() -> void:
	systems_overlay = SYSTEMS_OVERLAY_SCENE.instantiate() as SystemsOverlay
	systems_overlay.systems = boat_systems
	systems_overlay.hud = _hud
	systems_overlay.pause_menu = _pause_menu
	_hud.add_child(systems_overlay)


## Issue #56: the economy (after the docking and the hull, which its services use); its tabs
## on the trade screen and the contract deadline skip check.
func _add_economy() -> void:
	economy = Economy.new()
	economy.name = "Economy"
	economy.physics = _boat.physics
	economy.motor = _boat.motor
	economy.hull = hull_state
	economy.docking = docking
	var dl: Array[DockData] = []
	if region != null:
		dl.assign(region.docks)
	add_child(economy)
	economy.setup(dl, Economy.market_defs_for(region))
	TradeTabs.register()
	trade_screen.money_text = func() -> String: return Economy.money_text(economy.money)
	economy.money_changed.connect(func(_m: float) -> void: trade_screen.refresh_header())
	skip_checks.append(economy.skip_check)


## Issue #57: every saved system in the save order (SaveGame); #78: the pause menu's Save
## and Load (SaveItems) and the autosave.
## exact = true: simulation systems whose every plain variable is saved too (bit-exact load).
func _register_saves() -> void:
	SaveGame.clear_registry()
	SaveGame.owner = self
	SaveGame.register(&"clock", Clock, true)
	SaveGame.register(&"wind", Wind.main, true)
	SaveGame.register(&"waves", WavesState.new())
	SaveGame.register(&"weather", weather, true)
	SaveGame.register(&"squalls", squalls, true)
	SaveGame.register(&"economy", economy)
	SaveGame.register(&"physics", _boat.physics, true)
	SaveGame.register(&"controls", _boat.controls, true)
	SaveGame.register(&"motor", _boat.motor, true)
	SaveGame.register(&"anchor", _boat.anchor, true)
	SaveGame.register(&"autopilot", _boat.autopilot, true)
	SaveGame.register(&"grounding", grounding, true)
	SaveGame.register(&"hull", hull_state, true)
	SaveGame.register(&"systems", boat_systems)
	SaveGame.register(&"emergencies", emergencies)
	SaveGame.register(&"docking", docking)
	SaveGame.register(&"track", track)
	SaveGame.register(&"plot", plot)
	SaveGame.register(&"tow", tow)
	SaveGame.register(&"contact", hull_contact, true)
	SaveGame.register(&"ai_boats", traffic)
	if ice_field != null:
		SaveGame.register(&"ice", ice_field, true)
	if attract:
		return  # the menu's background is never saved
	save_items = SaveItems.new()
	save_items.name = "SaveItems"
	save_items.world = self
	add_child(save_items)
	if Autosave.applies(self):
		autosave = Autosave.new()
		autosave.name = "Autosave"
		autosave.world = self
		add_child(autosave)
		_pause_menu.before_quit = autosave.before_quit


## SaveGame.apply calls this last: visuals and the sky on the loaded state, no animations.
func after_load() -> void:
	_boat.snap_visual()
	var wake: Node = _boat.get_node_or_null("WakeTrail")
	if wake != null and wake.has_method("clear"):
		wake.call("clear")
	celestial.update(Clock.game_time)
	sky.update_now()
	_rig.set("_snapped", false)


## Issue #76: a new Cruise game lies docked at the region's start dock (Port Calder's visitor
## berth) with auto-sail and auto-anchor on; the money comes from the economy (data/economy.tres).
## Issue #126: "start_at" &"sea" starts under sail outside the harbour instead (SeaStart).
func _start_new_game(opts: Dictionary) -> void:
	var at_sea: bool = StringName(str(opts.get("start_at", "dock"))) == &"sea"  # #126
	var d: DockData = null
	if at_sea:
		SeaStart.apply(_boat, region)
	elif region != null and region.start_dock_id != &"":
		d = docking.dock_by_id(region.start_dock_id)
	if d != null:
		d = docking.dock_with_room(d, d.position)  # #8: a big boat starts where it fits
		var i: int = docking.room_berth(d)
		if i >= 0:
			docking.dock_now(d, i, false)
	var ap: Autopilot = _boat.autopilot
	ap.auto_anchor = true
	if not ap.enabled and PlayerBoat.auto_allowed():
		ap.toggle()
	if at_sea:
		ap.clear_destination()  # hold the start heading
	Game.first_cruise = false
	var msg: String = str(opts.get("message", ""))
	if msg != "":
		Events.message.emit(tr(msg), &"info")


## Issue #76: the first-time hints and their card under the mode chip.
func _add_hints() -> void:
	hints = Hints.new()
	hints.physics = _boat.physics
	hints.controls = _boat.controls
	hints.autopilot = _boat.autopilot
	var card := HINT_CARD_SCENE.instantiate() as HintCard
	card.fps_counter = fps_counter
	_hud.slot_lesson_card.add_child(card)
	hints.card = card
	hints.chart_open = func() -> bool: return full_chart != null and full_chart.is_open
	hints.trade_open = func() -> bool: return trade_screen != null and trade_screen.is_open()
	hints.near_dock = _near_dock_zone
	add_child(hints)


## Within Hints.DOCK_NEAR_M of a dock zone's ring (not while docked or docking).
func _near_dock_zone() -> bool:
	if docking == null or docking.state != DockingSequence.State.NONE:
		return false
	var p: Vector2 = _boat.physics.pos
	for z: Node in docking.zones:
		var dz := z as DockZone
		if dz != null and p.distance_to(dz.center) - dz.radius() < Hints.DOCK_NEAR_M:
			return true
	return false


## Issue #81: the hull's bilge and the tow (after the fade rect, which the tow uses).
func _add_tow() -> void:
	hull_state = HullState.new(_boat.physics)
	boat_systems = _boat.systems
	boat_systems.hull = hull_state
	if region != null:  # #11: the radio check's harbour station comes from the region
		boat_systems.station_key = region.vhf_station_key
	var prompt := TOW_PROMPT_SCENE.instantiate() as TowPrompt
	add_child(prompt)
	tow = Tow.new()
	tow.name = "Tow"
	tow.boat = _boat
	tow.grounding = grounding
	tow.hull = hull_state
	tow.track = track
	tow.pause_menu = _pause_menu
	tow.prompt = prompt
	tow.fade = _fade
	tow.docking = docking
	if region != null:
		tow.docks.assign(region.docks)
	add_child(tow)
	tow.watch_weather(weather)
	heavy_weather = HeavyWeather.new()
	heavy_weather.physics = _boat.physics
	heavy_weather.controls = _boat.controls
	heavy_weather.autopilot = _boat.autopilot
	heavy_weather.tow = tow
	heavy_weather.weather = weather
	add_child(heavy_weather)


## Issue #86: the boat's emergencies, wired to the hull, the tow, the docking and passage mode;
## the Services tab repairs its breakdowns through the economy.
func _add_emergencies() -> void:
	emergencies = _boat.emergencies
	emergencies.hull = hull_state
	emergencies.tow = tow
	emergencies.docking = docking
	emergencies.manual_docking = manual_docking
	emergencies.passage = passage
	economy.emergencies = emergencies


## Issue #65: the crew-overboard practice, its HUD pill and its chart symbols.
func _add_mob() -> void:
	mob = MobPractice.new()
	mob.boat = _boat
	mob.docking = docking
	mob.passage = passage
	mob.tow = tow
	mob.pause_menu = _pause_menu
	add_child(mob)
	_hud.mob_pill.source = mob.pill_text
	full_chart.chart.overlays.append(mob.draw_chart)
	_hud.depth_chart.chart.overlays.append(mob.draw_chart)


## Issue #66: the AI traffic; the fleet sails in Cruise (the player's game), behind the main
## menu, in Learn lessons with ai_traffic, and wherever ai_traffic asks for it.
## Issue #87: the fog overlay (off) and its AI fog signals over the traffic.
func _add_fog() -> void:
	fog = FogOverlay.new()
	fog.weather = weather
	fog.signals.traffic = traffic
	add_child(fog)


func _add_traffic() -> void:
	traffic = Traffic.new()
	traffic.name = "Traffic"
	traffic.player = _boat
	traffic.docking = docking
	traffic.passage = passage
	add_child(traffic)
	var fleet: TrafficFleet = region.traffic as TrafficFleet if region != null else null
	traffic.setup(fleet, islands)
	if passage != null:
		passage.traffic = traffic
	var cruise: bool = lesson == null and Game.mode == &"cruise" and is_game_world()
	if ai_traffic or attract or cruise or (lesson != null and lesson.ai_traffic):
		traffic.spawn_fleet()


## Issue #18: the ice field of a region with a calving glacier (none otherwise). Contact ice in
## the player's Cruise game, with World.ice, or in a lesson with LessonData.ice; else brash only.
## The warm start runs in _apply_start (a loaded save brings its own field).
func _add_ice_field() -> void:
	if IceField.sources(region).is_empty():
		return
	ice = ice or (lesson == null and Game.mode == &"cruise" and is_game_world() and not attract)
	ice_field = IceField.new()
	ice_field.name = "IceField"
	add_child(ice_field)
	ice_field.setup(region)
	ice_field.contact_on = ice or (lesson != null and lesson.ice)
	ice_field.boat = _boat.physics
	ice_field.autopilot = _boat.autopilot
	ice_field.splash_fx = marine_life.fx
	audio.set_ice_field(ice_field)
	full_chart.set_ice_field(ice_field)
	if _hud.depth_chart != null:
		_hud.depth_chart.set_ice_field(ice_field)
	if passage != null:
		passage.ice = ice_field
	traffic.ice = ice_field  # #18: AI boats slow in the zone and push pieces aside
	var visuals := IceVisuals.new()
	visuals.name = "IceVisuals"
	add_child(visuals)
	visuals.setup(ice_field)
	IceField.main = ice_field
	if Game.debug_build:
		ice_field.register_debug()


## Issue #17: the leg planner (always made; it runs in the Cruise game, with leg_encounters or
## in a lesson that asks for it) and the route buoys' perched birds and seal.
func _add_leg_planner() -> void:
	leg_planner = LegPlanner.new()
	leg_planner.boat = _boat.physics
	leg_planner.autopilot = _boat.autopilot
	leg_planner.anchor = _boat.anchor
	leg_planner.docking = docking
	leg_planner.marine = marine_life
	leg_planner.birds = _birds
	leg_planner.traffic = traffic
	leg_planner.ice = ice_field  # #18: null without a calving glacier
	leg_planner.passage = passage
	leg_planner.lesson = lesson
	leg_planner.marks_layer = marks_layer
	leg_planner.stormy_source = func() -> bool: return weather.is_stormy()
	leg_planner.sun_elevation_source = _birds.sun_elevation_source
	var cruise: bool = lesson == null and Game.mode == &"cruise" and is_game_world()
	leg_planner.active = (
		not attract and (leg_encounters or cruise or (lesson != null and lesson.leg_encounters))
	)
	add_child(leg_planner)
	leg_planner.setup()


## Issue #118: big seas in the player's Cruise game, with big_seas, or in a lesson that asks for them.
func _add_big_seas() -> void:
	Waves.stop_swell()
	var cruise: bool = lesson == null and Game.mode == &"cruise" and is_game_world()
	if big_seas or cruise or (lesson != null and lesson.big_seas):
		Waves.start_swell(weather, Game.rng_seed(Game.RNG_SWELL))


## Issue #72: the skills logbook in Cruise (red right returning's warnings, #67, run in
## it); Learn lessons make their own checkers.
func _add_logbook() -> void:
	if lesson != null or attract or Game.mode != &"cruise":
		return
	logbook = Logbook.new()
	logbook.world = self
	logbook.boat = _boat
	logbook.traffic = traffic
	add_child(logbook)


func _add_full_chart() -> void:
	full_chart = FULL_CHART_SCENE.instantiate() as FullChart
	full_chart.physics = _boat.physics
	full_chart.autopilot = _boat.autopilot
	full_chart.track = track
	full_chart.plot = plot
	full_chart.hud = _hud
	add_child(full_chart)


func _add_audio() -> void:
	audio = AudioDirector.new()
	audio.boat = _boat
	audio.grounding = grounding
	audio.weather = weather
	audio.birds = _birds
	audio.shallow_alarm = shallow_alarm
	audio.squalls = squalls
	audio.full_chart = full_chart
	audio.pause_menu = _pause_menu
	audio.surf_source = surf_point  # #91: the reef surf of the atolls
	add_child(audio)


## Issue #80: passage mode, driven from the full chart (X).
func _add_passage() -> void:
	passage = Passage.new()
	passage.name = "Passage"
	passage.physics = _boat.physics
	passage.autopilot = _boat.autopilot
	passage.anchor = _boat.anchor
	passage.docking = docking
	passage.grounding = grounding
	passage.weather = weather
	passage.squalls = squalls
	passage.shallow_alarm = shallow_alarm
	passage.full_chart = full_chart
	passage.audio = audio
	passage.birds = _birds
	passage.hud = _hud
	add_child(passage)


func _add_fps_counter() -> void:
	var layer := CanvasLayer.new()
	layer.name = "FpsLayer"
	layer.layer = FPS_LAYER
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	fps_counter = FpsCounter.new()
	fps_counter.hud = _hud
	_hud.fps_counter = fps_counter
	layer.add_child(fps_counter)


func _add_debug_root() -> void:
	var ps := load(DEBUG_ROOT_SCENE) as PackedScene
	if ps == null:
		return
	debug_root = ps.instantiate() as CanvasLayer
	debug_root.set("world", self)
	add_child(debug_root)


func _unhandled_key_input(event: InputEvent) -> void:
	if not Game.debug_build:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var w: Wind = Wind.main
	var speed: float = w.base_speed
	var from: float = w.base_from
	match key.keycode:
		KEY_BRACKETLEFT:
			speed = maxf(0.0, speed - DEBUG_SPEED_STEP_MPS)
		KEY_BRACKETRIGHT:
			speed += DEBUG_SPEED_STEP_MPS
		KEY_COMMA:
			from -= deg_to_rad(DEBUG_DIR_STEP_DEG)
		KEY_PERIOD:
			from += deg_to_rad(DEBUG_DIR_STEP_DEG)
		KEY_F9:
			set_test_seabed(not Seabed.depth_override.is_valid())
			get_viewport().set_input_as_handled()
			return
		KEY_K:
			weather.cycle_kind()
			get_viewport().set_input_as_handled()
			return
		_:
			return
	w.set_now(from, speed, w.gustiness)
	get_viewport().set_input_as_handled()


## Debug (F9, F2 menu): a flat 6 m sand bottom everywhere when on (try the anchor anywhere);
## off clears the override and the region's Seabed applies again.
func set_test_seabed(on: bool) -> void:
	if not on:
		Seabed.depth_override = Callable()
		Seabed.bottom_override = Callable()
		print("Debug seabed off")
		return
	Seabed.depth_override = func(_p: Vector2) -> float: return DEBUG_SEABED_DEPTH_M
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	print("Debug seabed: %.0f m of sand" % DEBUG_SEABED_DEPTH_M)
