# 63 Quiz system and question banks

Milestone: M12 Learn mode · Status: see README

## 1. Goal

The knowledge parts of the courses are multiple-choice quizzes, like the real written tests: name the glowing part of the boat, read a buoy, pick the right knot for a job, tell a vessel by its lights at night, answer questions on the rules and on safety. This ticket builds the quiz card, the question format, the pictures (live renders of the 3D boat and the chart, baked night-light renders, drawn knot pictures) and writes every question bank the lessons use. Questions are our own words from public facts (COLREGs, US Coast Guard rules for recreational boats, NOAA, standard seamanship), never from ASA textbooks.

## 2. Depends on

- 57 (`SkillChecker.quiz_requested` / `on_quiz_result`, the runner's `quiz_done` event, `lesson_menu_stage.tscn` for menu-only lessons, `LearnProgress` counters).
- Also used: 05/33 (the boat model and its close-up LOD), 21 (`ChartView` to render chart pictures), 30 (navigation light meshes and colours), 66 (mark meshes), 40 (`Forecast` board data for generated forecast questions), 51 (menu theme), 26 (UI sounds).

## 3. Files

- `autoload/quiz_host.gd` (autoload `QuizHost`)
- `learn/quiz/quiz_question.gd` (class `QuizQuestion`, Resource), `quiz_bank.gd` (class `QuizBank`, Resource)
- `learn/quiz/generators/point_of_sail_gen.gd`, `forecast_gen.gd`, `chart_gen.gd` (generated questions)
- `ui/learn/quiz_card.tscn/.gd`
- `ui/learn/quiz_image.gd` (class `QuizImage`: builds the picture for a question)
- `learn/lesson_menu_stage.tscn/.gd` (57 put it there; fill 57's stand: the boat on a stand, slow orbit, part highlights)
- `boat/part_tags.gd` (class `PartTags`: part id → mesh nodes or marker points on the boat model)
- `tools/quiz/render_lights.tscn/.gd` (bakes the night-light pictures) → `assets/quiz/lights/*.png`
- `assets/quiz/knots/*.svg` (8 drawn knots)
- `data/quiz/*.tres` (banks below), `data/text/quiz_en.csv` (question text keys; loaded with `en.csv`)
- `tests/test_quiz.gd`, `tests/test_quiz_banks.gd`

## 4. Interfaces

```gdscript
class_name QuizQuestion extends Resource
@export var id: StringName
@export var tags: Array[StringName] = []
@export var stem_key: String
@export var option_keys: Array[String] = []    # exactly 4; index 0 is the right answer (shuffled when shown)
@export var explain_key: String                # one or two sentences: why the right answer is right
@export var image_kind: StringName = &""       # &"", &"boat_part", &"chart", &"lights", &"knot", &"mark", &"day_shape"
@export var image_arg: StringName = &""        # part id, chart spot id, lights config id, knot id, mark kind
@export var source: String = ""                # "COLREGs Rule 35(c)", "46 CFR 25.30", "seamanship"
```

```gdscript
class_name QuizBank extends Resource
@export var id: StringName
@export var title_key: String
@export var questions: Array[QuizQuestion] = []
@export var generator: Script                  # optional: func make(count: int, rng: RandomNumberGenerator, ctx: Dictionary) -> Array[QuizQuestion]
```

```gdscript
# autoload/quiz_host.gd
extends Node
signal finished(correct: int, total: int)
func run(bank_id: StringName, count: int, pass_mark: int, filter: Dictionary = {}, ctx: Dictionary = {}) -> void
# filter: { "tags": Array[StringName] } keeps questions with any of these tags; ctx: data for generators (forecast, chart spot)
func is_open() -> bool
```

`LessonRunner` (57) connects `checker.quiz_requested` → `QuizHost.run(...)` and `QuizHost.finished` → `checker.on_quiz_result` plus the `quiz_done` event.

## 5. Behaviour

### Picking questions

- `count` questions drawn without repeats from the bank (after the tag filter) with an RNG seeded from `hash(lesson id + attempt number)` (the attempt number is `LearnProgress.add_to_counter("attempt_<lesson id>")`), so a retry gets a different set and order. Options are shuffled with the same RNG. If the bank has a generator, it supplies the questions instead (or in addition, when the bank also has fixed questions: generated first).
- Pass when `correct ≥ pass_mark`. The spec's default is 80% (for example 16 of 20, 8 of 10).

### Quiz card

- A centred modal 760 × 560 px (it clears both HUD columns), menu theme: header "Question 3 of 20" and a progress bar; the stem (20 px); the picture when the question has one (480 × 270 px, above the options); four options as a vertical list (D-pad up/down, A to choose; keyboard 1–4 or arrows and Enter; mouse click).
- After choosing: the chosen option turns green (#6fcf97) with "Correct" or red (#eb5757) with "Not quite", the right option is always shown green, and the explanation appears below (16 px, grey-white). A for next. Sounds: soft chime for right, low blip for wrong (ticket 26 UI bus).
- End screen: "16 of 20: passed" or "14 of 20: you need 16", with a list of the missed questions (stem and right answer), A to continue. Then `finished(correct, total)`.
- Clocks stop while the card is open (spec I19); in a sailing lesson the boat is frozen under the card.
- Pause works over it; quitting the lesson closes it.

### Pictures (`QuizImage`)

- `boat_part`: the menu stage boat (57's `lesson_menu_stage`) or the lesson boat, camera framed on the part, the part glowing (emissive gold #e2b33c pulsing 1 Hz over its normal material); points (head, tack, clew) get a glowing 0.25 m sphere; edges (luff, leech, foot) a glowing 4 cm line. Rendered live into a SubViewport.
- `chart`: a live `ChartView` render centred on a chart spot from `data/quiz/chart_spots.tres` (id, centre, zoom, highlighted mark id), 480 × 270.
- `mark` and `day_shape`: a live 3D render of a mark kind from ticket 66 on calm water, 3/4 view, daylight (or night for lit marks with a `_night` arg: the light shown at its characteristic, captured mid-flash).
- `lights`: baked PNGs (night, black sea, the vessel's hull barely visible) from `tools/quiz/render_lights.tscn`, run with `godot --headless --path . tools/quiz/render_lights.tscn` (xvfb on Linux); one image per config: power-driven under 50 m seen from ahead, from starboard, from port, from astern; power-driven over 50 m (two masthead lights) from ahead; sailing vessel from ahead, from starboard, from astern; sailing vessel with tricolour masthead; vessel at anchor; tug towing (two masthead lights in a vertical line, yellow towing light from astern); fishing vessel trawling (green over white all-round); vessel not under command (two red all-round); restricted in ability to manoeuvre (red-white-red). Light colours and arcs per COLREGs Annex I (sidelights 112.5°, stern 135°, masthead 225°). 14 PNGs, committed.
- `knot`: 8 drawn knots as SVG line art (512 × 512, rope drawn as a 24 px tan stroke #c9a66b with a 3 px dark outline #4a3b22 and short diagonal lay lines, white background): bowline, cleat hitch, clove hitch, figure-eight stopper, reef (square) knot, round turn and two half hitches, sheet bend, rolling hitch. Each must show the knot's real crossings so a sailor recognises it; label nothing on the picture.

### Banks (`data/quiz/`; counts are the minimum number of fixed questions)

| Bank | Used by | Draw / pass | Size | Must cover |
| --- | --- | --- | --- | --- |
| `boat_parts` | K1 | 20 / 16 | 39 parts | bow, stern, port side, starboard side, transom, hull, keel, rudder, wheel, cockpit, companionway, mast, boom, spreaders, shrouds, forestay, backstay, boom vang, topping lift, traveler, mainsheet, jib sheet, winch, cleat, stanchion, lifeline, bow pulpit, stern rail, roller furler, mainsail, jib, telltales, masthead wind indicator, and the sail parts head, tack, clew, luff, leech and foot. One question per part: "What is this part called?" with 3 wrong options from nearby parts |
| `points_of_sail` | K2 | generated | — | generator: from the hold just completed, "Which point of sail is this?" with the right point and 3 others from close-hauled, close reach, beam reach, broad reach, run |
| `safety_rules` | K9 | 20 / 16 | 40 | rules of the road (Rules 5, 7, 8, 9, 12, 13, 14, 15, 16, 17, 18; 3 each for 12, 13 and 18), personal flotation devices (one wearable per person, throwable on boats 16 ft and over), visual distress signals, sound-producing device, navigation light basics, fuel safety (fuelling with the engine off, ventilating 4 min before starting with a gasoline engine; our boat is diesel), float plans, man overboard first actions, alcohol and boating |
| `marks` | K6 | 10 / 8 | 20 | red nuns and green cans and their numbers (even red, odd green), red right returning, safe-water, isolated danger, day beacons (triangle red, square green), lighthouse characteristics (Fl, Fl(2), Oc, Iso, Mo(A)), preferred-channel marks, buoy pictures (`mark` image) |
| `chart` | C3 | 3 / 2 | 9 | depths on the chart (metres below chart datum), what a contour means, a lighthouse characteristic read from the chart, a hazard symbol, a bearing to a mark from the chart (`chart` image), distance with the latitude scale (1 minute = 1 nm). Generator `chart_gen` may build the bearing and distance ones from the lesson's chart spots |
| `forecast` | C11 | generated | — | `forecast_gen` reads the lesson's forecast board (ticket 40) and asks for the wind at a given time block and the worst weather in the next 12 game hours; wrong options from the other blocks |
| `night_lights` | C12 | 3 / 3 | 14 | one per `lights` picture: "What vessel is this, and which way is it heading?" (options like "Power-driven vessel, under 50 m, seen head-on") |
| `emergencies` | C13 | 10 / 8 | 20 | hypothermia (signs, the "1-10-1" rule, rewarming slowly, no alcohol), cold-water immersion, fire classes (A ordinary combustibles, B flammable liquids, C electrical), extinguisher use (PASS: pull, aim, squeeze, sweep), engine-room fire (cut the fuel), electrical fire (cut the power), taking on water first actions, mayday and pan-pan (channel 16, what to say), abandoning ship as a last resort |
| `knots_gear` | C15 | 20 / 16 | 40 | the 8 knots twice each (name the knot from its picture; pick the knot for a job: a fixed loop = bowline, securing to a cleat = cleat hitch, a stopper at the end of a sheet = figure-eight, joining two lines of different size = sheet bend, a line to a post temporarily = clove hitch, a load on a rail or another line = rolling hitch, tying a reef = reef knot, a mooring to a ring = round turn and two half hitches); ground tackle (chain, rode, scope), winch use, sail care, VHF basics, anchor types (plough, Danforth, claw) |

- Every question has `source` filled. Rules questions cite the rule number; US equipment questions cite 33 CFR 175 or 46 CFR 25 where they apply. No question depends on the ASA's own wording.
- All text keys go to `data/text/quiz_en.csv` (key, English), loaded alongside `en.csv`.
- Write the stems short (under 120 characters) and the options under 50 characters so the card never scrolls at 1280 × 800.

Two examples of the expected style:

- `safety_rules/r14_head_on`: "Two power-driven vessels meet head-on. What should each do?" → "Alter course to starboard" (right) · "Alter course to port" · "The smaller one gives way" · "Both stop and wait". Explain: "Rule 14: in a head-on situation both vessels turn to starboard so they pass port to port." Source "COLREGs Rule 14".
- `knots_gear/job_fixed_loop` (knot images on the options are not used; the picture shows the job): "Which knot makes a fixed loop that won't slip or jam?" → "Bowline" · "Clove hitch" · "Rolling hitch" · "Sheet bend". Explain: "A bowline holds a fixed loop under load and is easy to untie afterwards." Source "seamanship".

### Menu-only lessons

`lesson_menu_stage.tscn` (57 created a placeholder): a calm grey-blue studio with the boat on a cradle, a slow 20 s orbit camera, soft key light. K1, K9 and C15 run their quiz here (ticket 64 sets which bank); the quiz card sits over it and `boat_part` pictures come from this same boat.

## 6. Steps

1. Resources, `QuizHost`, quiz card, the end screen; clocks stop.
2. `PartTags` on the boat model; `boat_part` pictures; the menu stage.
3. Chart, mark and day-shape pictures; the light renders tool and PNGs; the knot SVGs.
4. Generators (point of sail, forecast, chart).
5. Write every bank and its text.
6. Tests and quality stills.

## 7. Tests

- `test_quiz.gd`: running a fake 5-question bank with `pass_mark` 4 and scripted answers (4 right) → `finished(4, 5)`; options are shuffled but the right one is always recorded right; the same attempt number gives the same draw and a new attempt a different one; clocks are paused while open and resume after; keyboard 1–4 and pad D-pad + A both answer.
- `test_quiz_banks.gd`: every bank loads; sizes at least the table's minimums; every question has 4 non-empty options with no duplicates, an explanation, a `source` and text keys that exist in `quiz_en.csv`; every `boat_part` arg exists in `PartTags`; every `lights` arg has its PNG; every knot SVG exists and imports; no stem over 120 characters, no option over 50; the generators return valid questions for a sample forecast and chart spot.

## 8. Quality gates

Render stills: `quiz_boat_part` (K1 card with the boom vang glowing), `quiz_lights` (a night-lights question), `quiz_knot` (the bowline picture on a card), and `quiz_knots_sheet` (all 8 knot SVGs on one sheet). Rubric "Menus" for the cards; rubric line for the sheet: "each of the 8 knots looks different and reads as rope; line art is clean". The judge also answers "Which knot is picture 1?" for the sheet: the bowline must be named.

## 9. Out of scope

- Which lesson asks which quiz and when: 64. Translated question banks (English only in v1, but all through `tr()`).

## 10. Done when

- [x] Every test above passes; the quality stills pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#63 Quiz system and question banks".

## Notes from building 63

- **Interface as built.** `QuizHost.ask(runner, bank, count, pass_mark, filter, ctx = {})` (57's runner calls it without ctx) answers with `runner.on_quiz_done(correct, total)`; `QuizHost.run(bank, count, pass_mark, filter, ctx)` for anything else (signal `finished`). The seed is `hash(lesson id + attempt)` with the attempt from `LearnProgress.add_to_counter("attempt_<lesson id>")`; ctx `"lesson_id"` overrides (ask fills it from `runner.lesson.id`). `start_bank(bank, ...)` takes a made-up bank (tests, quality). The filter is merged into the generators' ctx, so K2's `{ "point": p }` works as a filter.
- **Headless.** `ask` copies `runner.show_ui`; without UI answer with `QuizHost.choose(shown_index)` / `next()` / `right_position()`, or fill `QuizHost.auto_answers` (`true` = right) before the quiz: each question takes one and the quiz finishes by itself (ticket 64's "quiz 7/10" bad runs).
- **Generators.** `points_of_sail`: ctx `"point"` (a `PointsOfSailChecker.POINTS` id). `forecast`: ctx `"forecast"` = `ForecastBoard.blocks(...)` (else `Weather.main` at `Clock.game_time`); odd questions ask the wind for a block, even ones the worst weather in the next 12 h. `chart`: ctx `"spot"` = a `data/quiz/chart_spots.tres` id (`calder_entrance`, `calder_green`, `blue_lagoon_light`, `blue_lagoon_pass`) for bearing (magnetic) and distance questions; without a spot it makes none and the 14 fixed questions are drawn (C3's `chart, 1, 0` gets fixed ones unless 64 passes a spot).
- **Banks (fixed questions):** boat_parts 39, safety_rules 59, marks 26, chart 14, night_lights 14, emergencies 32, knots_gear 48. Text lives in `tools/quiz/bank_text.py`; `python3 tools/quiz/build_banks.py` writes `data/quiz/*.tres` and `data/text/quiz_en.csv` (then Godot's import). Tags let a lesson filter: e.g. safety_rules `rules`, `pfd`, `fuel`, `mob`; knots_gear `knot`, `anchor`, `vhf`; emergencies `hypothermia`, `fire`, `radio`.
- **Pictures.** `QuizImage.make(q, ctx)`; `has_image(kind, arg)`. Mark args: `red_nun`, `green_can`, `safe_water`, `isolated_danger`, `day_beacon`, `lighthouse`, each with an optional `_night`. Day shapes: `ball`, `two_balls`, `ball_diamond_ball`, `two_cones`, `cone_down`, `diamond`. The boat part picture renders the display boat (`PartTags.build_boat`, the menu stage's model with spreaders, stanchions, lifelines, pulpits, cleats, vang, topping lift, traveler and companionway the sailing model lacks) in its own small world, in any lesson. Night-lights PNGs: `godot --path . tools/quiz/render_lights.tscn` (windowed; it rewrites `default_bus_layout.tres` on exit, restore it). Knot SVGs: `python3 tools/quiz/knots.py`.
- **Menu stage** (`learn/lesson_menu_stage.tscn`, not `learn/menu_stage/`): studio, cradle, 20 s orbit, and now its own pause menu (`pause_menu()`), so Retry / Brief / Quit lesson work in K1, K9, C15 and C13_quiz.
- **Sounds:** cues `quiz_right` (soft chime) and `quiz_wrong` (low blip) on the UI bus (tools/audio/synth.py).
- **Quality:** scenario `quiz` (stills quiz_boat_part, quiz_lights, quiz_knot, quiz_knots_sheet). New Scenario field `classify_labels` (labels offered to the judge when they are not simply the classify values): the sheet still is classified among the 8 knot names.
- **Quality result (build):** `quiz` passed: images 8/8, judge Menus 4, Overall 4, the sheet's picture 1 classified as the bowline. The scenario is new and has no baseline yet: Yoeun runs `tools/quality.sh quiz --accept` to record one.
- **Knot drawings, weaker ones:** the rolling hitch (its hitch reads mostly as an X) and the cleat hitch (a subtle locking hitch) are the least clear of the eight; the round turn's half hitches are drawn loose. Knobs in `tools/quiz/knots.py`.
