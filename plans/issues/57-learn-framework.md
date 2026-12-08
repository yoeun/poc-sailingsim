# 57 Learn framework: lessons, checkers, progress file

Milestone: M12 Learn mode · Status: see README

## 1. Goal

The game's second mode, Learn, is a sailing course. This ticket builds everything a lesson needs except the lesson content itself: the lesson resource, the checker base class that grades what the player does with the boat, the shared fail rules, the brief, live checklist, results card with a 10-second replay, the course screens and certificates, input recordings for automated lesson tests, and the progress file `user://learn.json` that also stores the Cruise skills logbook ticks. Ticket 64 writes the 24 real lessons on top of it; tickets 34–42 reuse `SkillChecker` and `LearnProgress` for the Cruise logbook.

Everything in Learn is manual: no auto-sail, assists, auto-anchor, automatic docking or passage mode. Pause, retry and quit are always available.

## 2. Depends on

- 08 (`Autopilot`: `toggle()` already does nothing in Learn; `AutoConfig.main_aoa_deg` 15 and `jib_aoa_deg` 14 are the "best" angles of attack used for "trim held").
- 33 (`FirstPersonRig`, `CameraRig` view modes; lessons start in first person).
- 51 (main menu, `Game.pending_load`, `menu_theme.tres`, `menu_list.gd`).
- Also used, all already built by then: 01 (`Clock`, `Game.mode`, `Events`, `Settings`, `tr()`), 04 (`BoatPhysics` fields), 05 (`BoatControls`, `Events.tacked/jibed`, `Events.boom_crossed`), 06 (`Motor`), 07 (`Anchor`), 10 (`InputRouter`), 11 (HUD slots, mode chip), 12 (`World.sim_step`, `SimRunner`), 13 (`Weather.set_kind_now`, `locked`), 19 (`Grounding`, `Events.grounded`), 25 (saving already refused in Learn), 50 (`PauseMenu` Learn item list), 65 (`Events.hull_contact`).

Note: this ticket is built before 34–42 (they depend on it), although its milestone number is later.

## 3. Files

- `learn/lesson_data.gd` (class `LessonData`, Resource)
- `learn/course_data.gd` (class `CourseData`, Resource) and `data/courses/keelboat.tres`, `data/courses/coastal.tres`, `data/courses/test.tres`
- `learn/skill_checker.gd` (class `SkillChecker`, RefCounted): the base class every lesson and logbook checker extends
- `learn/learn_math.gd` (class `LearnMath`, static helpers: trim held, irons, point of sail, bow point)
- `learn/common_rules.gd` (class `CommonRules`, RefCounted): the fails that apply to every lesson
- `learn/lesson_runner.gd` (class `LessonRunner`, Node, child of World in Learn mode)
- `learn/replay_buffer.gd` (class `ReplayBuffer`, RefCounted): last 10 s of poses
- `learn/input_recording.gd` (class `InputRecording`, RefCounted) and `autoload/input_router.gd` (playback hook)
- `learn/checkers/test_t1_checker.gd` and `data/lessons/test/T1.tres` (a small built-in test lesson, course `test`, debug only)
- `autoload/learn_progress.gd` (autoload name `LearnProgress`)
- `autoload/game.gd` (add `pending_lesson`)
- `autoload/events.gd` (add `crew_command`, `sound_signal`, `boat_contact`, `lesson_started`, `lesson_finished`)
- `world/world.gd` (Learn setup from a `LessonData`)
- `ui/learn/course_screen.tscn/.gd` (course and lesson list, opened from the main menu "Learn")
- `ui/learn/brief_screen.tscn/.gd`
- `ui/learn/lesson_card.tscn/.gd` (HUD: lesson card and live checklist)
- `ui/learn/results_card.tscn/.gd`
- `ui/learn/certificate_screen.tscn/.gd`
- `ui/learn/replay_view.gd` (top-down replay camera)
- `ui/menus/main_menu.gd` (Learn item opens the course screen)
- `ui/menus/pause_menu.gd` (fill the Learn item actions)
- `data/text/en.csv`
- `tests/test_learn_progress.gd`, `tests/test_skill_checker.gd`, `tests/test_lesson_runner.gd`, `tests/test_input_recording.gd`
- `tests/quality/scenarios/learn_lesson_card.tres`, `learn_results.tres`

## 4. Interfaces

```gdscript
class_name LessonData extends Resource
@export var id: StringName                     # &"K1".. &"K9", &"C1".. &"C15", &"T1"
@export var course: StringName                 # &"keelboat", &"coastal", &"test"
@export var order: int                         # position in its course list
@export var title_key: String                  # tr key, e.g. "LESSON_K3_TITLE"
@export var brief_keys: Array[String] = []     # 2–4 paragraphs, tr keys
@export var controls_keys: Array[String] = []  # "Buttons you'll use" lines, tr keys
@export var checker: Script                    # extends SkillChecker
@export var checker_params: Dictionary = {}
@export var limit_s: float = 0.0               # real seconds from Start; 0 = no limit
@export var irons_fails: bool = false          # K3, C6
@export var menu_only: bool = false            # K1 (3D boat orbit), K9 and C15 (quiz only): no sailing World needed
@export var seed: String = "lesson"            # fixed, so every attempt is the same
# start state (ignored when menu_only)
@export var region: StringName = &"tropical"
@export var start_pos: Vector2                 # world x, z; ignored when start_berth is set
@export var start_heading_deg: float = 0.0
@export var start_stw_kn: float = 0.0
@export var start_berth: StringName = &""      # DockData berth or mooring id: boat starts secured there (ticket 58)
@export var time_of_day_h: float = 10.0
@export var weather_kind: StringName = &"sunny"
@export var fog: bool = false                  # ticket 62
@export var wind_kn: float = 12.0
@export var wind_twa_deg: float = NAN          # if set, wind comes from start heading + this; else wind_from_deg
@export var wind_from_deg: float = 90.0
@export var gustiness: float = 0.3
@export var main_state: int = 2                # BoatControls.MainState (DOWN 0, UP 2)
@export var reef: int = 0
@export var main_sheet: float = 0.4
@export var jib_furl: float = 1.0
@export var jib_sheet: float = 0.4
@export var engine_running: bool = false
@export var throttle_step: int = 2             # MotorConfig.steps index, 2 = neutral
@export var ai_traffic: bool = false           # region AI boats (ticket 36); encounters are spawned by checkers
@export var view: StringName = &"first_person" # or &"boat_up" (K1 orbit uses its own camera)
```

```gdscript
class_name CourseData extends Resource
@export var id: StringName
@export var title_key: String                  # "COURSE_KEELBOAT" = "Keelboat", "COURSE_COASTAL" = "Coastal Cruising"
@export var lesson_ids: Array[StringName] = [] # in order; lesson files are data/lessons/<course>/<id>.tres
@export var hidden: bool = false               # true for the test course (shown only with the debug menu)
```

```gdscript
class_name SkillChecker extends RefCounted
enum Result { RUNNING, PASSED, FAILED }
signal step_changed(index: int)                # a step was completed or became active
signal finished(result: Result)
signal hint(text_key: String)                  # shown as an info message; never fails anything
signal quiz_requested(bank: StringName, count: int, pass_mark: int, filter: Dictionary)   # ticket 63 answers
var mode: StringName = &"learn"                # &"learn" (lesson) or &"logbook" (Cruise, ticket 42)
var result: Result = Result.RUNNING
var steps: Array[Dictionary] = []              # { "key": String (tr key), "args": Array, "done": bool }
var any_order: bool = false                    # steps may be done in any order (K2, C1)
var fail_reason: String = ""                   # tr key of the broken rule
var params: Dictionary = {}
var elapsed: float = 0.0                       # sim seconds since setup
var world: Node
func setup(world_: Node, params_: Dictionary, mode_: StringName = &"learn") -> void   # stores, then calls _setup()
func tick(world_: Node, dt: float) -> void     # elapsed += dt; if RUNNING calls _tick(dt)
func on_event(name: StringName, data: Dictionary) -> void   # records commands; if RUNNING calls _on_event
func on_quiz_result(correct: int, total: int) -> void       # virtual; default does nothing
func add_step(key: String, args: Array = []) -> int
func complete_step(index: int) -> void         # marks done; when every step is done → pass_now()
func current_step() -> int                     # first not-done step (any_order: -1)
func had_command(id: StringName, window_s: float = 10.0) -> bool   # given within the last window_s sim seconds; always true in logbook mode
func pass_now() -> void
func fail_now(reason_key: String) -> void
# virtuals for subclasses
func _setup() -> void
func _tick(dt: float) -> void
func _on_event(name: StringName, data: Dictionary) -> void
```

Event names delivered to `on_event` (by `LessonRunner` in Learn, by `Logbook` in Cruise):

| name | data | source |
| --- | --- | --- |
| `command` | `{ "id": StringName }` | `Events.crew_command` (ticket 59 emits) |
| `sound` | `{ "kind": StringName }` (`prolonged`, `short`, `five_short`, `one_prolonged_two_short`) | `Events.sound_signal` (ticket 62 emits) |
| `tacked`, `jibed` | `{}` | `Events.tacked`, `Events.jibed` (05) |
| `boom_crossed` | `{ "angular_speed": float, "main_sheet": float }` | `Events.boom_crossed` (04) plus `physics.main_sheet` at that moment |
| `hull_contact` | `{ "speed": float, "hard": bool }` | `Events.hull_contact` (65) |
| `boat_contact` | `{ "other_id": StringName, "speed": float }` | `Events.boat_contact` (ticket 36 emits) |
| `grounded` | `{ "severity": float }` | `Events.grounded` (19) |
| `anchor_state` | `{ "state": int }` | `Events.anchor_state_changed` (07) |
| `secured`, `cast_off` | `{ "id": StringName }` | ticket 58 |
| `quiz_done` | `{ "correct": int, "total": int }` | ticket 63 (also calls `on_quiz_result`) |

```gdscript
class_name LearnMath extends RefCounted
const BOW_X_M := 4.6
static func bow_point(physics: BoatPhysics) -> Vector2
static func trim_ok(physics: BoatPhysics, which: StringName) -> bool   # |aoa − best| ≤ 5°; best = AutoConfig main_aoa_deg / jib_aoa_deg; a furled jib or a main that is DOWN counts as ok
static func point_of_sail(twa_deg: float) -> StringName   # |twa|: <40 &"no_go", 40–55 &"close_hauled", 55–80 &"close_reach", 80–100 &"beam_reach", 100–150 &"broad_reach", 150–180 &"run"
static func in_irons(physics: BoatPhysics) -> bool       # STW < 0.5 kn and |TWA| < 35° (the timer lives in the caller)
```

```gdscript
class_name WindowTimer extends RefCounted   # in learn_math.gd: "held for X s with at least 80% good"
func _init(window_s: float, fraction: float = 0.8) -> void
func feed(ok: bool, dt: float) -> void
func done() -> bool                     # true once window_s has elapsed with ok-time ≥ fraction × window_s
func reset() -> void
```

```gdscript
# autoload/learn_progress.gd  (autoload name: LearnProgress)
extends Node
signal skill_ticked(id: StringName)
signal lesson_passed(id: StringName)
signal certificate_earned(course: StringName)
var path: String = "user://learn.json"         # tests point it elsewhere
func load_file() -> void                       # in _ready()
func tick_skill(id: StringName) -> void        # idempotent; stores the game day and hour; saves; emits skill_ticked the first time only
func is_ticked(id: StringName) -> bool
func skill_info(id: StringName) -> Dictionary  # { "game_day": int, "game_hour": float } or {}
func session_counter(id: StringName) -> int    # persistent counters for multi-session rules (ticket 36's 3 give-way encounters)
func add_to_counter(id: StringName, n: int = 1) -> int
func record_pass(lesson_id: StringName, time_s: float) -> void   # keeps the best time; checks the course certificate
func is_passed(lesson_id: StringName) -> bool
func best_time(lesson_id: StringName) -> float   # INF if never passed
func course_complete(course: StringName) -> bool
func certificate_date(course: StringName) -> String   # "" if not earned
func open_lesson(lesson_id: StringName) -> void      # leave whatever is running and show that lesson's brief
func lesson(lesson_id: StringName) -> LessonData     # loads data/lessons/<course>/<id>.tres (null if missing)
func reset_all() -> void                              # debug menu only
```

```gdscript
class_name LessonRunner extends Node
enum Phase { BRIEF, RUNNING, FINISHED }
signal phase_changed(phase: Phase)
var lesson: LessonData
var checker: SkillChecker
var rules: CommonRules
var phase: Phase = Phase.BRIEF
var started_sim_time: float
func begin(lesson_: LessonData) -> void   # called by World after the start state is applied; shows the brief
func start_exercise() -> void              # brief's Start
func retry() -> void                       # reload the World with the same lesson
func quit_lesson() -> void                 # back to the course screen
func time_left() -> float                  # INF without a limit
```

```gdscript
class_name CommonRules extends RefCounted
var irons_fails: bool
func _init(runner: LessonRunner) -> void
func tick(world: Node, dt: float) -> String      # returns a fail reason key or ""
func on_event(name: StringName, data: Dictionary) -> String
```

```gdscript
class_name InputRecording extends RefCounted
var lesson_id: StringName
var frames: Array = []        # per sim tick: changed getter values and fired commands (delta encoded)
func record_tick(router: Node) -> void
func save(path: String) -> void
static func load_from(path: String) -> InputRecording
# InputRouter additions (ticket 10's autoload):
#   var playback: InputRecording = null   # when set, every getter returns the recorded value for the current tick and recorded commands are emitted; live devices are ignored
#   var recorder: InputRecording = null   # when set, record_tick(self) runs every sim tick
#   func playback_tick() -> void          # World.sim_step calls it first thing each tick while playback is set
```

```gdscript
# autoload/events.gd additions
signal crew_command(id: StringName)          # ticket 59 emits
signal sound_signal(kind: StringName)        # ticket 62 emits
signal boat_contact(other_id: StringName, speed_mps: float)   # ticket 36 emits on any contact with an AI boat
signal lesson_started(id: StringName)
signal lesson_finished(id: StringName, passed: bool, reason_key: String)
# autoload/game.gd addition
var pending_lesson: StringName = &""         # set before changing to the World in Learn mode
```

## 5. Behaviour

### Entering Learn

- **Main menu "Learn"** (ticket 51's item) opens the course screen. Every lesson is open from the start (no locks); the list shows the recommended order.
- **Course screen:** two tabs (LB/RB or L1/R1 switch): "Keelboat" and "Coastal Cruising". Each row: id, title, a tick if passed, best time ("Best 4:12"), or "Coming later" greyed if the lesson's `.tres` file does not exist yet (ticket 64 adds them). A on a row opens its brief. A header line per course: "6 of 9 lessons passed" and, when complete, "Certificate earned 5 Dec 2026" (A on it shows the certificate). Footer text: "The courses follow the published ASA 101 and ASA 103 standards. Not affiliated with or endorsed by the American Sailing Association." No ASA name or logo anywhere else. With the debug menu enabled the hidden `test` course shows as a third tab.
- **Opening a lesson** (`LearnProgress.open_lesson`): sets `Game.mode = &"learn"`, `Game.pending_lesson = id`, and changes to the World scene (or, for `menu_only` lessons, to a light `lesson_menu_stage.tscn`: an empty 3D stage with the boat model on a stand, used by K1's quiz images and by K9/C15; ticket 63 fills its content). From Cruise (the logbook's "Practise in Learn", ticket 42), the confirm "Leave this game? Unsaved progress will be lost" comes first.

### Learn world setup (World, when `Game.mode == &"learn"`)

1. `Clock.set_mode(&"learn")` (day rate 1, from `TimeConfig.learn_day_rate`), `Clock.set_start(0, lesson.time_of_day_h)`. `Game.set_seed(lesson.seed)` so every attempt has the same gusts and waves.
2. Region `lesson.region` loads as in Cruise. AI traffic only when `ai_traffic` is true. Dock zones are not created (ticket 23 already skips them in Learn); passage chips are hidden (55); saving is refused (25); random breakdowns are off; the tow is never offered.
3. `Weather.set_kind_now(lesson.weather_kind)` and `Weather.locked = true`. Then `Wind.main.set_now(from, wind_kn × 0.514444, gustiness)` where `from = start_heading + wind_twa_deg` (wrapped) if `wind_twa_deg` is set, else `wind_from_deg`. Fog: ticket 62 reads `lesson.fog`.
4. Boat: at `start_berth` (ticket 58 places and secures it; until 58 exists, a lesson with a berth is "Coming later") or at `start_pos` / `start_heading_deg` with forward velocity `start_stw_kn`; heel 0. Sails from the fields (`main_state`, `reef`, `main_sheet`, `jib_furl`, `jib_sheet`; main hoist 1 if UP, 0 if DOWN). Engine: `running` sets `Motor.state = RUNNING` at `throttle_step`; else OFF. Anchor UP.
5. Autopilot: `enabled = false`, all assists false, `auto_anchor = false`, `hand_tasks` cleared (ticket 08 already keeps `toggle()` from doing anything; L3 instead opens the command wheel, ticket 59).
6. Camera: `lesson.view` (`first_person` default via ticket 33; the player may still cycle with View).
7. HUD: mode chip "LEARN · <lesson id> <title>"; trim bands hidden (11/33); the lesson card shown (below).
8. A `LessonRunner` child is created and `begin(lesson)` called. `Clock.paused = true` until the player presses Start on the brief, so nothing moves under the brief.

### Brief

A centred card (640 px wide, menu theme): course and id ("Keelboat · K3"), title, the brief paragraphs, "What you need to do" (the checker's step list, built by `_setup()` so it matches the checklist exactly), "Time limit 15:00" (or "No time limit"), "Buttons you'll use" (controls lines with the current pad's glyphs), and buttons Start (A) and Back (B → course screen). The pause menu item "Brief" shows the same card again with only a Close button (clocks stop while it is open, spec I19).

### Running

- `start_exercise()`: `Clock.paused = false`, `started_sim_time = Clock.sim_time`, `Events.lesson_started(id)`, `phase = RUNNING`. The checker gets `setup(world, lesson.checker_params, &"learn")` before the brief is shown (to build the steps), and starts ticking now.
- **Each physics tick** (World calls `runner.tick(dt)` at the end of `sim_step`, step 7 of ticket 12's order): `checker.tick(world, dt)`, then `rules.tick(world, dt)`, then the time limit; the `ReplayBuffer` records a frame every 0.1 s.
- **Events**: the runner connects to the `Events` signals in the table above and forwards each to `rules.on_event` and `checker.on_event` (rules first). For `boom_crossed` it adds `physics.main_sheet` read at that moment.
- **Quiz requests**: `checker.quiz_requested` is forwarded to ticket 63's `QuizHost` if it exists (`get_node_or_null("/root/QuizHost")`); without it the runner fails the lesson with "LEARN_FAIL_NO_QUIZ" ("This lesson needs the quiz system") so a missing piece is obvious. While a quiz card is open the clocks stop (I19).
- **Hints**: `checker.hint` → `Events.message(tr(key), &"info")`, at most one every 10 s.

### Common fail rules (spec 34.1, every lesson; `CommonRules`)

Checked in this order; the first that fires fails the lesson with its reason key:

| Rule | Condition | Reason text |
| --- | --- | --- |
| Hard touch | `hull_contact` with `speed > 0.3` m/s | "Hard touch at 0.4 m/s: come in slower" (speed with one decimal) |
| Grounding | any `grounded` event | "You ran aground" |
| Collision | any `boat_contact` | "You hit another boat" |
| Crash jibe | `boom_crossed` with `main_sheet > 0.5` | "Crash jibe: sheet the main in before the boom crosses" |
| Knockdown | heel above 35° for 3 s continuously | "Knocked down: ease the sheets or reef earlier" |
| Time limit | `limit_s > 0` and `Clock.sim_time − started_sim_time ≥ limit_s` | "Out of time" |
| Irons | only if `irons_fails`: `LearnMath.in_irons` for 15 s continuously | "Stuck in irons for 15 s" |

When `irons_fails` is false, 15 s in irons only gives the hint "In irons: back the jib to get out" (once per irons episode). A checker may also fail with its own reasons (`fail_now`). Grounding and contact messages from tickets 19 and 65 still show as usual.

### Finishing

- On `checker.finished` or a common rule: `phase = FINISHED`, `Clock.paused = true`, all boat input ignored, `Events.lesson_finished(id, passed, reason_key)`.
- **Pass:** `LearnProgress.record_pass(id, elapsed)` where elapsed is real seconds from Start. Results card: "Passed" (green #6fcf97 title), every step ticked, "Time 6:41 · Best 5:58", buttons Next lesson (A; the next id in the course, hidden after the last), Retry (X), Lessons (B). If this pass completes the course, the certificate screen shows first, then the results card.
- **Fail:** results card: "Not yet" (amber #f2c94c title), the reason text in large type, the step list with ticks so far, buttons Retry (A), Brief (Y), Lessons (B). Behind the card the **replay** plays: the last 10 s from `ReplayBuffer`, shown from above (`ReplayView`: camera 70 m above the boat's position at the moment of failure, looking straight down, north-up, boat-relative positions drawn with the real boat model moved kinematically, plus any dummy, AI boat or mark positions the buffer holds), at 1×, looping with a 1 s hold on the last frame, and a "Replay" label with a 10 s progress bar. The World's simulation stays paused; only the replayed visuals move.
- **Retry** reloads the World scene with `Game.pending_lesson` unchanged (a fresh start state, same seed). **Quit lesson** (pause menu) or Lessons returns to the course screen. Nothing mid-lesson is saved; earlier passes stay.

`ReplayBuffer`: a ring of 100 frames (0.1 s apart): `{ "t", "pos", "heading", "heel", "boom", "jib_side", "others": [{ "kind", "id", "pos", "heading" }] }`; checkers add their own objects through `runner.replay_extra(kind, id, pos, heading)` each tick (ticket 35's dummy, ticket 36's encounter boats).

### HUD lesson card

Top-left, under the mode chip at (24, 64), 300 px wide, the same dark panel style as the HUD boxes (ticket 11 theme): line 1 lesson id and title; line 2 the timer "3:12 / 15:00" (turns amber with 60 s left); then the checklist (spec I16: "Learn checklist under the lesson card"): one row per step, an empty box, a tick (✓, #6fcf97) when done, the active step in white and later steps in 60% grey; with `any_order` all undone rows are white. Long lists (more than 7 rows) show the active row and its neighbours and scroll. A done row flashes once (0.3 s). The card never overlaps the compass tape; with 125%/150% text it grows down, not right.

### Pause menu in Learn

Ticket 50 already lists exactly Resume, Retry, Brief, Settings, Controls, Quit lesson; this ticket supplies the actions (`retry()`, the brief card, `quit_lesson()`). Retry and Quit lesson ask "Restart this lesson?" / "Leave this lesson?" first.

### Certificates

When `record_pass` makes every lesson in a course passed for the first time: `certificate_earned(course)` and the certificate screen: a cream card with a navy border, "Keelboat" or "Coastal Cruising" as the title, "Course complete", the date (the real system date, display only), the lesson list with best times, and A to continue. It is also reachable from the course screen header. Taking a lesson again never removes a certificate.

### Progress file `user://learn.json`

```json
{
  "version": 1,
  "lessons": { "K3": { "passed": true, "best_time_s": 401.2, "passes": 2 } },
  "certificates": { "keelboat": "2026-12-05" },
  "skills": { "heave_to": { "game_day": 3, "game_hour": 14.5 } },
  "counters": { "rules_of_road_give_way": 2 }
}
```

- Written whenever something changes, atomically: write `learn.json.tmp`, then rename over `learn.json`; keep the previous file as `learn.json.bak`.
- Unreadable or wrong `version` → move it to `learn.json.bad`, start empty, message "Learn progress could not be read; starting fresh" (warning) on the next menu screen. `version` follows the save rule: no upgraders before the first public release (old files refused this way).
- Not part of Cruise saves; a new Cruise game never touches it (spec section 25).
- Real dates in it are display only; nothing in the game logic reads them (the `Clock` rule applies to logic).

### Input recordings (lesson tests, spec section 30)

- In Learn with the debug menu on, F7 toggles recording: from Start to the end of the lesson, `InputRouter.recorder` records every sim tick. On finish it saves `user://recordings/<id>_<pass|fail>_<n>.json` and shows the path. Copy good ones into `tests/recordings/` (ticket 64 commits them).
- Frame format: `{ "i": tick_index, "v": { getter: value, ... only changed values }, "c": [commands fired this tick], "h": { action: held_time } }`, for the getters `steer`, `steer_is_keyboard`, `main_trim`, `main_ease`, `jib_trim`, `jib_ease`, `look_stick` and every `command` signal and `hold_progress` firing.
- Playback: `InputRouter.playback = rec` makes every getter return the recorded value of the current tick (holding the last value between changes), emits recorded commands on their tick, and ignores live devices. Because the World is seeded and steps at a fixed 1/60 s, a playback reproduces the run exactly.
- `tests/helpers/lesson_harness.gd` (class `LessonHarness`): `run(lesson_id, recording_path, max_s) -> Dictionary` builds a headless Learn World with `SimRunner`, starts the exercise immediately (skipping the brief), plays the recording and returns `{ "passed": bool, "reason": String, "time_s": float, "steps_done": int }`. Ticket 64 uses it for every lesson.

### Test lesson T1 (course `test`, hidden)

Open water, 10 kn, close-hauled on starboard tack (`wind_twa_deg` 45), main and jib up, limit 180 s. Steps: "Sail at 3 kn or more for 20 s" (STW ≥ 3 kn, `WindowTimer(20, 1.0)`), then "Tack" (`tacked` event, then STW back above 2 kn within 20 s, else fail "Lost all speed in the tack"). No commands. It exists to test this framework and as a template for ticket 64.

## 6. Steps

1. `LessonData`, `CourseData`, course files (keelboat K1–K9, coastal C1–C15 ids listed; lesson files come in 64), `LearnProgress` with the file format, atomic write and fallback.
2. `SkillChecker`, `LearnMath`, `WindowTimer`; `Events` and `Game` additions.
3. World Learn setup and `LessonRunner` with `CommonRules`, events forwarding, time limit, finish flow.
4. Course screen, brief, lesson card, results card, certificate screen; main menu and pause menu hooks.
5. `ReplayBuffer` and `ReplayView`.
6. `InputRecording`, InputRouter playback/recorder, F7, `LessonHarness`.
7. Test lesson T1 and its checker; record a good run and a bad run (stall in the tack) into `tests/recordings/T1_pass.json` and `T1_fail_speed.json`.
8. Tests and quality scenarios.

## 7. Tests

- `test_learn_progress.gd`: tick_skill is idempotent and survives a reload from disk; record_pass keeps the best time and counts passes; finishing all of a 2-lesson fake course emits `certificate_earned` once; a corrupt file is moved to `.bad` and an empty state loads; a wrong version likewise; a new Cruise game (`Game.mode = &"cruise"`, new World) leaves the file byte-identical (spec section 25 acceptance: ticks survive a new game).
- `test_skill_checker.gd`: steps in order complete only in order; `any_order` completes in any order; passing fires `finished(PASSED)` once; `fail_now` after a pass is ignored; `had_command(&"ready_about", 10)` is true 9.9 s after a `command` event and false at 10.1 s; always true in `logbook` mode; `WindowTimer(30, 0.8)` is done after 30 s with 24 s ok and not with 23.9 s.
- `test_lesson_runner.gd` (headless, T1): a scripted controller that meets both steps passes and records the pass; each common rule fails with its reason: a forced `hull_contact(0.4, true, 0)`, a forced `grounded`, a forced `boat_contact`, a `boom_crossed` with main sheet 0.6 (and not with 0.4), heel forced to 36° for 3 s (and not for 2.9 s), the time limit at 180 s; with `irons_fails` false, 15 s in irons only gives the hint; with it true it fails. Clock and boat stay frozen while the brief is open and after finishing. Autopilot `enabled` stays false after pressing L3 in Learn. Retry reloads with the same seed: the wind at t = 30 s matches within 1e-6.
- `test_input_recording.gd`: record a 60 s scripted session, play it back on a fresh World: final position within 1 cm and heading within 0.01°; `LessonHarness.run(&"T1", "tests/recordings/T1_pass.json", 200)` passes and `T1_fail_speed.json` fails with "Lost all speed in the tack".
- Gamepad only: course screen → brief → Start → pause → Retry → Quit lesson is reachable with D-pad and A/B alone.

## 8. Quality gates

- Render stills `learn_lesson_card` (T1 running, first person, 2 of 3 steps shown, one ticked) and `learn_results` (T1 failed, results card over the replay): rubric "HUD" for the first (the card does not cover the boat's bow or the jib telltales in first person, text readable at 1280 × 800) and "Menus" for the second.
- Behaviour: none beyond the tests.

## 9. Out of scope

- The 24 real lessons, their checkers, recordings and briefs: 64. Quizzes and quiz images: 63. Command wheel: 59. Manual docking, Secure and moorings: 58. Boat systems: 60. Emergencies: 61. Fog and horn: 62.
- The Cruise skills logbook screen and its checkers: 42 (it uses `LearnProgress` and `SkillChecker` from here; the README row title mentions a logbook screen, but that screen is built in 42).

## 10. Done when

- [x] Every test above passes; both quality stills pass.
- [x] T1 can be played from the main menu (debug menu on) with the gamepad alone, passed and failed (test_learn_screens drives it with pad events; not played by hand).
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#57 Learn framework".

## Notes from the build (ticket 57)

Corrections and choices made while building, for 34–42 and 58–64:

- `WindowTimer` is its own file, `learn/window_timer.gd` (GDScript allows one `class_name` per file). The window slides: only the last `window_s` seconds count, and it stays done until `reset()`.
- There is no `Events.boom_crossed`: the runner listens to `BoatPhysics.boom_crossed` and adds `main_sheet`.
- `SkillChecker.fail_now(reason_key, args = [])` takes optional format args (`fail_args`); `step_text(i)` formats a step. `LessonRunner.reason_text()` gives the fail text; `CommonRules.args` carries the hard-touch speed.
- `LessonData.region` defaults to `&""` (not `&"tropical"`: no code may name a region id, test_region_format), so every lesson file sets its region; `&""` means open water with no islands (T1 uses it). `LessonData.playable()` is false for a `start_berth` lesson until ticket 58 makes `LessonData.berths_supported()` return true (the course screen shows it "Coming later").
- World setup lives in `learn/learn_setup.gd` (`LearnSetup.pending()`, `before_build`, `apply`), so `world.gd` only calls it. `World.lesson_ui = false` builds a lesson World without brief/card/results (LessonHarness).
- Ticket 63: `LessonRunner` calls `QuizHost.ask(runner, bank, count, pass_mark, filter)` when `/root/QuizHost` exists; the host answers with `runner.on_quiz_done(correct, total)`. The menu-only stage `learn/lesson_menu_stage.tscn` is a bare 3D stage (boat model, camera) with a runner; 63 fills it.
- Ticket 42: `LearnProgress.open_lesson(id)` does not ask "Leave this game?"; the logbook's "Practise in Learn" asks first. `learn/checkers/squall_reef_checker.gd` now calls `LearnProgress.tick_skill` directly. Tests that can tick a skill or record a pass must point `LearnProgress.path` at a test file (LessonHarness does it by itself when the path is the default).
- Results card buttons X / Y have no input actions (adding some would clash in the remap and Steam Input tables): the card reads pad X / Y directly, keyboard R (Retry) and F (Brief; the keys with glyph SVGs); every button also takes focus and A / Enter.
- "Yes, teach me" on the first launch now opens the Learn course screen (Keelboat) and still turns Cruise's hints on for later.
- T1 has 2 steps, so the `learn_lesson_card` still shows 2 steps, the first ticked (the Quality gates line says "2 of 3"). Its "Tack" step completes when, within 20 s of the `tacked` event, the boat is at |TWA| ≥ 30° on the new tack with STW ≥ 2 kn.
- Recordings `tests/recordings/T1_pass.json` and `T1_fail_speed.json` were made by `T1Pilot.record()` (tests/helpers/t1_pilot.gd), a scripted keyboard helmsman pressing the steer actions through `Input`.
- The results card and the certificate hide the HUD (a retry reloads it); the replay camera is 70 m up but 38 m west of the boat, so the boat plays right of the centred card instead of under it (the first judge round scored 2 for a hidden boat and the Replay label over the mode chip). Learn buttons use the main menu's `MainMenuItem` style (gold focus bar).
- Quality: `learn_lesson_card` HUD 4, `learn_results` Menus 4 (no baselines exist for them; nothing to accept). The rubric's (57) clauses only count once the README says done, so the status was set to done in the worktree before the quality run.
