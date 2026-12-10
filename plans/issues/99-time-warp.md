# 99 Time warp and a faster day clock

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

Yoeun (2026-12-09): sailing is really slow. Two changes:

1. **Time warp in the normal 3D view.** ×1, ×2 and ×4 while hand-steering or on auto-sail; ×8 and ×16 only while the full chart is open (chart-only speeds). It is the same simulation as ×1, more of it per frame: the fixed-substep loop passage mode (ticket 55) already runs. There is no second integration path. Warp drops back to ×1 by itself whenever something needs the skipper: shoals, AI traffic close by, squalls, rough weather, dock zones, emergencies and any alarm. The rules come from one shared "stop reasons" source that passage mode uses too. Learn mode stays at ×1.
2. **A faster day.** `TimeConfig.cruise_day_rate` goes from 12 to 24: a game day takes 1 real hour instead of 2. Section 5 lists everything this changes and what this ticket does about each.

There is no "sail there" skip feature (Yoeun's decision). Passage mode (55) stays the way to fast-forward a whole leg on auto-sail.

## 2. Depends on

- 01: `Clock` (`advance`, `day_rate`, `passage_factor`, `set_mode`, `to_dict`), `TimeConfig`, `data/time_config.tres`.
- 55: `World.sim_step` loop over `_inner_step`, `Passage` (start/stop rules, `_alarm_text()`, `_shoal_ahead()`, `shoal_in_corridor()`, `_set_3d()`), `PassageChips`, `NavUtil.eta_minutes` dividing by `passage_factor`. Read 55's "Notes (built)" first. Two Worlds in one process only match bit for bit once the static sea state is reset (`Waves.sea_scale`, `sea_dir`, `phase_anchor`), as `QualityScript.set_wind` does.
- 10: `InputMapTable`, `InputRouter` (`SAILING_ROUTES`, `CONTEXT_ROUTES`, tap/hold, `hold_progress`, contexts), `SHARED_OK`, glyph rules (glyphs come from the current `InputMap` binding and are never hard-coded).
- 11 / 76 / 93: `Hud` (`slot_top_right`, `HudBox`, night style), `ClockPill`.
- 14: skip time (`World.can_skip`, `skip_checks`). 17: `Squalls.nearest_ahead`, `warned` signal. 20: `ShallowAlarm`. 21: `FullChart` (`is_open`, `opened`, `closed`). 23: `DockingSequence` (`zones`, `prompt_kind`, `is_busy`, `is_docked`), `DockZone.inside`, `MarinaGate.in_basin`. 24: `Economy` (contracts, lots, `real_minutes_text`). 25 / 53: `SaveGame`, `SaveRules`, `Autosave`. 26: `AudioDirector.set_passage`. 36: `Traffic` (`boats()`, `alarm_text()`). 41: `HeavyWeather.overpowered`. 35: `MobPractice.is_running()`. 60: the `SYSTEMS` context. 52: Controls screen (rows from `InputMapTable`, clash check). 56 / 61: `HullState`, `Tow`, `Emergencies` (`active`), `Events.emergency`. 57: `Game.mode`, `LearnSetup`. 62: `FogOverlay` (Learn only today). 67: F3/F4 panels. 68: quality loop.
- All done.

## 3. Files

- New `world/stop_reasons.gd` (`class_name StopReasons`, RefCounted): the shared rules. Code moves here from `world/passage.gd`.
- New `world/time_warp.gd` (`class_name TimeWarp`, Node, child of World, added like `_add_passage()`).
- New `world/fast_view.gd` (`class_name FastView`, static helper): 3D off/on, boat visuals, birds and the passage audio mix. Moved from `Passage._set_3d()` and the `audio.set_passage` calls, so passage mode and warp use the same code.
- New `ui/hud/warp_chip.gd` (`class_name WarpChip`, `HudBox`): the factor chip.
- `world/passage.gd`: uses `StopReasons` and `FastView`; behaviour unchanged (all of `tests/test_passage.gd` passes untouched).
- `world/world.gd`: the `sim_step` loop count, `_add_time_warp()`, the autosave tick (section 5). It is at 1072 of 1200 lint lines, so keep the additions short and put logic in the new files.
- `autoload/clock.gd`: `warp_factor`, `steps_per_frame()`, `day_rate` in `to_dict`/`from_dict`.
- `sim/time_config.gd`, `data/time_config.tres`: `cruise_day_rate` 24 and the warp tunables.
- `data/input_map.gd`, `autoload/input_router.gd`: the warp actions and routes.
- `ui/hud/hud.gd`: the chip in `slot_top_right`. `ui/chart/passage_chips.gd`: highlights the live factor.
- `sim/nav_util.gd`, `sim/economy/economy.gd`: real-minute texts divide by `Clock.steps_per_frame()`.
- `sim/economy/economy.gd` (load rescale), `data/goods/*.tres` and `sim/economy/economy_config.gd` / `data/economy.tres` (spoil life), `world/weather/squall_config.gd` / `data/squall_config.tres` (squall intervals). See section 5.
- `world/save/autosave.gd`, `learn/learn_setup.gd`, `ui/menus/menu_background.gd`, `ui/debug/perf_panel.gd` (F3 line).
- `data/text/en.csv`.
- Tests: new `tests/test_time_warp.gd` and `tests/test_stop_reasons.gd`, both added to a shard list in `tools/check.sh` with rules in `tools/check_map.txt`. Existing tests that assume rate 12 change (section 7).
- Quality: new `tests/quality/scenarios/warp_x4.tres` with `tests/quality/scripts/warp_x4.gd`; `day_24h.tres` rescaled.
- `boat/autopilot.gd` is at 1197 of 1200 lint lines. Warp needs nothing from it. If something there must change, put the code in a separate file, as 85 did with `boat/auto_clear.gd`.

## 4. Interfaces

```gdscript
# autoload/clock.gd (additions)
var warp_factor: int = 1                 # time warp (ticket 99): 1, 2, 4 in 3D; 8, 16 with the chart open
func steps_per_frame() -> int            # passage_factor while a passage runs (> 1), else warp_factor; never < 1
# to_dict() adds "day_rate"; from_dict() keeps it as Clock.saved_day_rate (missing = 12.0). warp_factor is never saved.

# sim/time_config.gd (additions; values in data/time_config.tres)
@export var cruise_day_rate: float = 24.0                 # was 12 (ticket 99)
@export var warp_allowed: bool = true
@export var warp_speeds: Array[int] = [1, 2, 4]           # the 3D view
@export var warp_chart_speeds: Array[int] = [8, 16]       # only while the full chart is open
@export var warp_traffic_m: float = 926.0                 # an AI boat this close drops warp (0.5 nm)
@export var warp_shoal_depth_m: float = 5.0               # the corridor ahead (same as passage's SHOAL_DEPTH_M)
@export var warp_drop_flash_s: float = 1.0                # the chip shows amber "×1" this long after an auto-drop
@export var warp_hidden_3d_from: int = 8                  # at this factor and above the 3D view is off (FastView)
```

```gdscript
class_name StopReasons extends RefCounted
# References set by World (any may be null; a null source never stops anything):
var physics: BoatPhysics; var autopilot: Autopilot; var anchor: Anchor; var docking: DockingSequence
var grounding: Grounding; var weather: Weather; var squalls: Squalls; var shallow_alarm: ShallowAlarm
var traffic: Traffic; var fog: FogOverlay; var emergencies: Emergencies; var hull_state: HullState
var tow: Tow; var mob: MobPractice
func alarm_text() -> String              # moved from Passage._alarm_text(), unchanged
func rough_weather() -> bool             # Weather.is_stormy()
func squall_ahead() -> bool              # Squalls.nearest_ahead(pos, heading) != null
func shoal_ahead() -> bool               # moved from Passage._shoal_ahead() (cached corridor); see Behaviour for the direction
static func shoal_in_corridor(p: Vector2, dir: Vector2, length: float) -> bool  # moved, unchanged
func passage_reason() -> Dictionary      # {reason: StringName, text: String} or {}: exactly Passage's current order (alarm, weather, squall, shoal)
func warp_reason() -> Dictionary         # passage_reason() plus the warp-only reasons below, {} when warp may run
```

```gdscript
class_name TimeWarp extends Node
signal changed(factor: int)
signal dropped(reason: StringName, text: String)   # an automatic drop to ×1
var reasons: StopReasons
var passage: Passage
var full_chart: FullChart
func factor() -> int                     # Clock.warp_factor
func can_raise() -> String               # "" if warp may go above ×1 now, else the reason text
func set_factor(f: int) -> void          # clamps to the allowed list for the view (3D or chart); refuses with a message
func step(d: int) -> void                # one speed up (+1) or down (-1) in the allowed list
func cycle() -> void                     # R3 hold: next speed, wrapping to ×1 after the top one
func drop(reason: StringName, text: String = "") -> void   # to ×1 with a message
func check_step() -> void                # World.sim_step, after every inner step while warp_factor > 1
func reset() -> void                     # to ×1 without a message (load, new game, Learn, menu background)
```

## 5. Behaviour

**One loop, no second integration path.** `World.sim_step(dt)` becomes `for i in Clock.steps_per_frame(): _inner_step(dt)`. After each inner step it calls `passage.check_step()` while a passage runs (as now), or `time_warp.check_step()` while `Clock.warp_factor > 1`. A stop or drop ends that frame's loop, so a drop happens at the exact sim moment and not up to 15 steps late. `Clock.advance` stays as 55 left it: it never multiplies. Nothing in `_inner_step` may read the warp factor. Like passage mode, ×4 ends bit-identical to the same inputs at ×1. This holds for anything driven per inner step: auto-sail, held controls, and `InputRouter.sim_tick()` playback. Live hand-steering naturally differs, because the player reacts per real frame.

**Passage and warp share the factor slot.** Only one is above 1 at a time. `Passage.start()` first calls `time_warp.reset()`, then sets `passage_factor`. When a passage stops, warp is ×1 (it stopped for a reason). `steps_per_frame()` returns `passage_factor` when it is above 1, else `warp_factor`.

**Speeds.** In the 3D view: `warp_speeds` (×1, ×2, ×4). While the full chart is open, `warp_chart_speeds` are added (×8, ×16). When the chart closes above ×4, warp clamps to ×4 (no message; the chip shows it). Opening the chart keeps the current factor. Asking for ×8 in 3D is refused with "×8 and ×16 only on the chart" (info).

**Inputs** (rows in `InputMapTable`, so the help overlay, the Controls screen (52) and the Deck template (31) pick them up; glyphs through the `InputMap` binding as always):

| Action / command | Pad (Deck, Xbox, PlayStation) | Keyboard | Contexts |
| --- | --- | --- | --- |
| `warp_cycle` | hold R3 0.6 s (the existing `cam_reset` action; tap is still `camera_reset`) | hold C 0.6 s (same action) | SAILING, CHART (not AUTOMATED, see below) |
| `warp_up` / `warp_down` (new actions) | none (the pad is full) | `=` / `-` | SAILING, CHART |
| `passage_factor_up/down` (existing) | D-pad up / down | ↑ / ↓ | CHART: with no passage running they now step warp through ×1–×16; during a passage they change the passage factor as before |

- R3 hold: add `&"warp_cycle"` as the hold command of `cam_reset` in `SAILING_ROUTES` (`[&"camera_reset", &"warp_cycle"]`) and in the CHART routes. AUTOMATED keeps `[&"camera_reset"]` only, since a running sequence is a drop reason anyway. FIRST_PERSON keeps `look_telltales` (Learn only, and Learn is ×1). The R3 hold time stays 0.6 s from `InputMapTable`. `hold_progress(&"warp_cycle", …)` fills the ring on the warp chip (or on the clock pill at ×1).
- `=` and `-` are also Learn's command keys 11 and 12 (ticket 59). Learn never warps and Cruise never has the wheel, so add `[&"warp_up", &"command_12"]` and `[&"warp_down", &"command_11"]` to `SHARED_OK`. Do not use `,` `.` `[` `]` `K` `T`: debug builds use them (`World._unhandled_key_input`, `DebugRoot`).
- Labels: `ACT_WARP_UP`, `ACT_WARP_DOWN`, and `CMD_WARP_CYCLE` for the R3/C hold in the help overlay. Ticket 52's clash check must report no clash for the defaults.

**Starting or raising warp** (`can_raise()`; the first failing reason is shown as an info message `WARP_REFUSED` "Can't speed up time: %s"):
- `Game.mode != &"cruise"` or `warp_allowed` false: "Time warp is not available here" (`WARP_NOT_HERE`). In Learn, the chip and the hint never show.
- A passage is running: the command is ignored (the D-pad belongs to the passage).
- Docked, on a mooring, inside a dock zone or a marina basin, a docking, cast-off or anchoring sequence running, or the anchor not UP: the matching reason text (below). Skip time (14) is the tool for waiting at anchor or at the dock.
- Any `warp_reason()` that holds now.

**Automatic drop to ×1** (`StopReasons.warp_reason()`, checked after every inner step while warp > 1, in this order; the first one wins):
1. Everything passage mode stops for, through `passage_reason()` and unchanged: the alarm text (GROUNDED, anchor down or dragging, the shallow alarms of 20 (`under_keel_active`, `ahead_active`), the traffic collision warning of 36 (`Traffic.alarm_text()`)), rough weather (Stormy or Hurricane: 13, 41), a squall within 1,500 m and ±45° of the heading (17).
2. Shoal ahead: water under `warp_shoal_depth_m` (5 m) within `passage_stop_shoal_m` (300 m) ahead in the 200 m corridor. With a destination set on auto-sail, the corridor runs along the course to it and stops at the 370 m arrival circle, as in 55. Otherwise (hand-steering, or auto-sail without a destination) it runs along the boat's heading. Use the cached sample: again after 1 m moved or a course change.
3. AI traffic: any AI boat (`traffic.boats()`, not `DOCKED`) within `warp_traffic_m` (926 m).
4. Dock zones (23): any `DockZone.inside` or `MarinaGate.in_basin` in `docking.zones`, `docking.prompt_kind != &""`, `docking.is_busy()` or `docking.is_docked()`.
5. Emergencies and damage (56, 61): any `Emergencies.active` entry, `Events.emergency` with phase start, `HullState` water rising (its leak-fast or bilge-full signals), the tow offered or towing.
6. Crew-overboard practice running (35), fog active (62; `FogOverlay` exists only in Learn today, but the rule covers Cruise fog if it ever comes), the heavy-weather "Overpowered" warning (41, `overpowered(true)`).
7. Any alarm: `Events.message` with kind `&"warning"` or `&"alarm"` from any system. This is the catch-all: a new warning added by a later ticket drops warp with no change here. It also covers the squall gust warning of 17 and contract or spoilage warnings. Messages the TimeWarp itself sends are `&"info"`, so they never trigger it.
8. Auto-sail switching itself off while it was on (the boat would sail on unattended).
9. `SYSTEMS` context opened (60): the skipper is busy with the boat's systems.

On a drop: `Clock.warp_factor = 1`, `dropped(reason, text)`. The chip shows amber "×1" for `warp_drop_flash_s`, then hides. The event bar shows info `WARP_DROPPED` "Normal time: %s" with the reason text. For reason 7 that message already said why, so no second message: only the chip flash. Once a reason has dropped warp, raising it again is refused while the reason still holds. A one-shot message (7) does not block raising again.

Reason texts: reuse `PASSAGE_SHOAL`, `PASSAGE_SQUALL`, `PASSAGE_WEATHER`, `PASSAGE_ALARM_AGROUND`, `PASSAGE_ALARM_ANCHOR`, `HUD_ANCHOR_DRAGGING`, the shallow and traffic texts, `PASSAGE_CAST_OFF`, `PASSAGE_BUSY`. New: `WARP_REASON_TRAFFIC` "Boat nearby", `WARP_REASON_DOCK` "Near a dock", `WARP_REASON_EMERGENCY` "Trouble on board", `WARP_REASON_MOB` "Crew overboard drill", `WARP_REASON_FOG` "Fog", `WARP_REASON_OVERPOWERED` "Overpowered", `WARP_REASON_AUTO_OFF` "Auto-sail off", `WARP_REASON_SYSTEMS` "Checking the boat's systems".

**Passage mode after the refactor.** `Passage.check_step()` keeps its own `autosail_off` and `arrived` checks and then calls `reasons.passage_reason()`. Its order, texts and messages stay exactly as built. Passage does not gain the warp-only reasons in this ticket (see Out of scope). Its start refusals stay in `Passage`.

**HUD** (`WarpChip` in `slot_top_right`, left of the clock pill): "×4" (`WARP_FACTOR` "×%d"), Barlow Semi Condensed Bold 15 px, white on purple #7a4fd0, the same look as passage mode's factor chip. It is visible only while `warp_factor > 1` and no passage runs (the passage has its own chip), plus the amber flash after a drop. Night style as 76. The HUD keeps its top strip while the chart is open, so the chip stays visible over the chart. The chart's passage chips row (`PassageChips`) lights the chip of the live warp factor when no passage runs, and none at ×1. X then starts a passage at the lit factor, or at `Passage.DEFAULT_FACTOR` (8) from ×1. ETA in real minutes (`NavUtil.eta_minutes`, the objective pill, the chart info panel) and the contract "41 min" text (`Economy.real_minutes_text`) divide by `Clock.steps_per_frame()` instead of `passage_factor`. F3 (67) adds "warp ×N" after `day_rate` on its clock line.

**What the player sees and hears at warp:**
- ×2 and ×4 (3D shown): everything keyed to `Clock.sim_time` runs at the warp rate, because it is the simulation: the water (`Waves.time`), the boat's motion, sails, flag, wake trail, light characteristics of marks, surf. Effects stepped with the real frame `delta` (spray, smoke and rain particles, birds, the camera's follow smoothing, HUD animations) keep real time. The camera's follow lag at ×4 and 7 kn is about 2 m (`FOLLOW_RATE` 6/s), so no change is needed. Audio keeps the normal mix: continuous layers follow the sim state with their usual real-time smoothing, and one-shots (winches, tacks, the bell) fire when their sim event happens.
- ×8 and ×16 (chart open; `warp_hidden_3d_from`): exactly passage mode's screen. `FastView.set_hidden(true)` does what `Passage._set_3d(false)` and `audio.set_passage(true)` do today: the viewport's `disable_3d`, `BoatPhysics.visuals = false`, `Birds.set_forced_hidden(true)`, and the AudioDirector passage mix (Boat and Music muted, Ambience −10 dB). It is undone when the factor goes below 8 or the chart closes. `FastView` decides from "passage active or warp ≥ `warp_hidden_3d_from`", so passage and warp never fight over it.
- Cost: print the average `sim_step` ms per frame at each factor when warp drops back to ×1, in debug builds (as 55 does). Ticket 32 measures on the Deck. ×4 with the 3D view on runs four full inner steps per frame. If it is over budget on the Deck, 32 decides, not this ticket.

**Pause and menus.** `Clock.paused` already stops the loop, so warp needs no special case: the pause menu, help overlay, trade screen, controller-lost screen and skip-time fades keep the factor, and it resumes when they close. The trade screen and skip time only happen docked or anchored, so warp is already ×1 there. Quitting to the main menu, a load, a new game and the start of a lesson call `time_warp.reset()`. `MenuBackground` and `LearnSetup` also set `Clock.warp_factor = 1` next to their `passage_factor = 1`.

**Save and load.** The warp factor is never saved. A loaded game starts at ×1. `SaveRules` does not change: saving at warp is allowed, written between frames as now; only an active passage refuses. Timed autosave (53, `INTERVAL_S` 900) counts real play seconds: move `autosave.tick` out of `_inner_step` to once per `sim_step` frame (with that frame's `dt`, skipped while paused). At ×1 nothing changes; at ×16 it would otherwise save every 56 real seconds. Update ticket 53's text ("every 15 real minutes of play (sim time …)") to "real play time" in the same commit.

**cruise_day_rate 12 → 24.** Set it in `data/time_config.tres`, the `TimeConfig` script default and `Clock.day_rate`'s initial value. What it changes, and what this ticket does about each:
- **Contract deadlines (24): reachable, the rule unchanged.** `allowed_game_s = d / (4 kn) × 1.5 × day_rate` at roll time, and game time then runs at the same `day_rate`. So the window in sim (real) seconds does not depend on the rate: the longest leg (Cedar dock to Ice Bay, 7,825 m) still gets 5,703 s (95 real min) at either rate. Warp does not change this either: game and sim time move together. Two things do change:
  - **Old saves.** Contracts and offers in a save made at 12 hold game-time windows computed at 12. Loaded at 24, they would get half the real time. Fix: `Clock.to_dict` saves `day_rate`; on load, when the saved rate (missing = 12) differs from the current one, `Economy` multiplies every remaining game-time window by `current / saved`: an active contract's `deadline − now` (when still ahead; before-dark deadlines stay at that sunset), each offer's `allowed_game_s`, and each cargo lot's `fresh_h_left`. No `SAVE_VERSION` bump is needed (a missing key reads as 12). Regenerate `tests/fixtures/saves/` if 25's round-trip fixture test needs it (see 25's notes).
  - **Perishable contract cargo would spoil inside the deadline.** Spoil life is in game hours (fish, oysters, salmon, ice 24 h; fruit 48 h). At 24 that is 60 real minutes for fish. Ice Bay's salmon to Cedar sailed straight at the contract pace (4 kn) takes 63 min, so the cargo would spoil before a deadline the contract promises. **Planning default, flagged to Yoeun:** double `spoil_game_h` (fish, oysters, salmon 24 → 48, fruit 48 → 96) and `EconomyConfig.ice_life_game_h` 24 → 48. Real-time spoilage then stays what it was at 12. The deadline rule (straight line, 4 kn, +50%) is untouched. If Yoeun says no, drop this bullet; Ice Bay–Cedar and Otter–Ice Bay perishable contracts then need ice or more than 4.4 kn made good.
  - Late penalty and failure are in game hours (`fail_after_game_h` 24): a contract now fails 1 real hour after its deadline instead of 2. Left as is.
  - "Before dark" offers: today's sunset is half as far away in real time, so fewer offers qualify. Left as is.
- **Squalls (17): planning default, flagged to Yoeun.** Spawn intervals are in game minutes: Rain 60–120, Stormy 30–60. At 24 that would mean a squall every 2.5–5 real minutes in rain and every 1.25–2.5 in a storm, with each cell's life and motion in sim time. Double both ranges in `data/squall_config.tres` (120–240 and 60–120) so squalls come as often in real time as now, and fix the "at day rate 12" comments.
- **Weather steps (13):** `weather_step_game_h` stays 3. Weather now changes every 7.5 real minutes instead of 15, and the 8-step plan covers 1 real hour. Forecasts (40) and the plan stay in game hours. Left as is; say so in the ticket notes.
- **Day, sun, sky, tides, markets:** a day is 1 real hour. Sunset to sunrise is about 30 real minutes. A tide turns every 15.5 real minutes, and currents (39) change twice as fast. Market drift, stock recovery and contract offers per game day come twice as often in real time. AI ferry and fishing departures (36, game-time schedules) also come twice as often. All of this is the intended faster day. No change beyond the tests.
- **Unchanged by the rate:** autosave (now real time), passage mode speeds (passage factor counts sim steps), emergencies' `rare_mean_interval_s` (sim seconds), fuel, boat physics, the tow's skip (its game skip doubles at 24 by its formula; 56 already tests that). The chart's DR ticks (38) every 5 real minutes are now 2 game hours apart (the labels are computed, so they stay correct). The attract menu holds 17:30 anyway (51).
- **F4 (67):** the time panel's `ResourceEditor` shows the new warp fields automatically. Editing `cruise_day_rate` still applies at once. Its "Jump to" buttons do not change.
- **Docs:** ticket 01 and 14's text were updated with this ticket (planning). When building, also update 68's `day_24h` row, 53's autosave sentence and 17's interval comments. Check `README.md` and `docs/` for "2 real hours" or "day rate 12" stated as the shipped value.

## 6. Steps

1. `StopReasons` and `FastView`: move the code out of `Passage` and change nothing else. All of `tests/test_passage.gd` and `passage_x16` pass unchanged.
2. `Clock.warp_factor`, `steps_per_frame()`, the loop in `sim_step`, and the `TimeConfig` fields. Prove ×1 is unchanged (every earlier test passes before the rate change).
3. `TimeWarp`: speeds, chart-only speeds, `can_raise`, drops (`warp_reason`), the per-inner-step check, the reset points, autosave per frame.
4. Input rows and routes, `SHARED_OK`, the text keys; the `WarpChip`; the chart chips and the ETA divisors; F3.
5. `cruise_day_rate` 24. Update the tests that assume 12 (section 7). Save the `day_rate` and rescale on load. Spoil and squall data (the two flagged defaults). Rescale `day_24h`.
6. Tests, `warp_x4`, and the quality runs (section 8).

## 7. Tests

`tests/test_time_warp.gd` (two Worlds in one process: reset `Waves.sea_scale`, `sea_dir`, `phase_anchor` before each, as 55's notes say):
- **Bit-identical ×4 vs ×1, auto-sail:** seed "1234", 12 kn from 075°, auto-sail from Port Calder's entrance toward Palm Cay. 2,400 frames at ×4 vs 9,600 frames at ×1: position, heading, `u`, `v`, `sim_time`, `game_time` and `Wind.main` state equal (assert within 1e-6; expect exact).
- **Bit-identical ×4 vs ×1, hand-steered:** the same start with auto-sail off and a recorded `InputRouter` playback (57) holding steer 0.3 and both trims for 160 sim s: equal end state.
- **×16 on the chart vs ×1:** the same as the first case through the real chart path (open the chart, step to ×16): equal end state; `disable_3d` true while at ×16 and false after the chart closes.
- **Chart-only speeds:** in 3D, `set_factor(8)` is refused with "×8 and ×16 only on the chart" and the factor stays; with the chart open, D-pad up from ×1 goes ×2, ×4, ×8, ×16 and stops at ×16; closing the chart at ×16 leaves ×4; `cycle()` in 3D goes 1→2→4→1 and on the chart 1→2→4→8→16→1.
- **Inputs:** R3 held 0.6 s in SAILING fires `warp_cycle`, an R3 tap still fires `camera_reset`; `=`/`-` step; in AUTOMATED, R3 held does not warp; during a passage, D-pad up changes the passage factor and leaves `warp_factor` 1.
- **Learn lock:** `Game.mode = &"learn"`: `warp_up`, `warp_cycle` and `set_factor(4)` leave ×1 and show "Time warp is not available here"; the chip is hidden; `LearnSetup` resets a ×4 warp to ×1.
- **Each auto-drop reason, one case each**, all at ×4, each asserting factor 1 within the same frame's loop, the `dropped` reason and the message: a 1 m `depth_override` shoal on the heading 250 m ahead while hand-steering (reason `shoal`), and the same shoal 200 m to the side keeps ×4; the shallow under-keel alarm; GROUNDED; anchor dropped; `Squalls.spawn_now(1200)` ahead; `Weather.set_kind_now(&"stormy")`; `Traffic.spawn_encounter` 800 m away (drop) vs 1,200 m (keeps ×4); entering a dock zone at Palm Cay; `Emergencies.start(&"engine_fire")` (or any kind 61 has); `HullState` leak fast; MOB practice started; Learn-only fog switched on in a Cruise World (the rule still fires); `HeavyWeather.overpowered(true)`; `Events.message.emit("x", &"warning")` (no second message); auto-sail switched off; SYSTEMS context. Each persistent reason also refuses `can_raise()` with its text.
- **Pause:** `Clock.paused` for 60 frames at ×4 leaves the factor at 4 and the boat still; unpausing continues at ×4.
- **Save/load:** a save taken at ×4 has no warp key; loading it starts at ×1. A save dict with no `day_rate` and an active contract 3,600 game s from its deadline loads at 24 with 7,200 game s left; an offer's `allowed_game_s` and a lot's `fresh_h_left` double the same way.
- **Autosave:** at ×16, 900 real s (54,000 frames) gives one timed autosave, not 16.
- **Clock:** 60 frames at `warp_factor` 4 and `day_rate` 24 advance `sim_time` 4 s and `game_time` 96 s.

`tests/test_stop_reasons.gd`: `passage_reason()` returns the same reason as the old `Passage.check_step()` for each of 55's cases. `shoal_in_corridor` is unchanged (55's cases). `warp_reason()` is `{}` in open water in sunny weather with no traffic.

Existing tests that assume 12 (update each to state its rate explicitly or to expect 24; never delete a case):
- `test_time_config.gd` (expects `cruise_day_rate` 12 → 24, plus the new warp fields).
- `test_clock.gd`: `test_cruise_rate` (720 → 1440, or set 12 first); `after_each` restores 12 (restore the loaded value instead); `test_config_rate_change` (use 12 as the other rate); `test_sunrise_to_sunrise_real_seconds` (7200 → 3600, or set 12).
- `test_sun.gd`, `test_resource_editor.gd` (`test_time_panel_day_rate_applies_at_once` sets 24: use 12), and any test that reads `Clock.config.cruise_day_rate` or relies on `set_mode(&"cruise")` giving 12. Search for `720`, `7200`, `day_rate` and `set_mode(&"cruise")` in `tests/`.
- Tests that already pin `Clock.day_rate = 12.0` (contracts, tow, squalls, weather, forecast, skip time, heavy weather, nav util, tide, marine life) keep working. Check `test_squalls.gd` against the doubled intervals and the spoilage tests in `test_economy*.gd` against the doubled lives.
- `tests/test_input_router.gd`: the R3 hold case and that every new row's label key exists in `en.csv`. `test_remap.gd`: the defaults give no clash.

## 8. Quality gates

- New `warp_x4` (behaviour plus one still): auto-sail from 3 km off Palm Cay at ×4 for 5 sim minutes, then the same at ×1. Targets: `warp_end_diff` ≤ 1e-6, `warp_wall_s` (print it), and `warp_drop_squall` (a squall spawned ahead at 4 sim minutes drops to ×1 before the cell is within 1,200 m). Still `warp_hud` at 2 sim minutes, chase camera, rubric "HUD": the ×4 chip is readable next to the clock and does not overlap the weather pill or the objective pill.
- `day_24h`: `duration_s` 3600, stills at half their `t` (450, 900, 1350, 1800, 2625, 2737.5, 3150), and judge notes saying "day rate 24 (one game day = 1 real hour)". `metrics.py` reads `day_rate` from the result, so its sun times follow.
- Rate-affected scenarios: run `tools/quality.sh passage_x16 day_24h weather_cycle region_tour dock_smoke dock_smoke_save docking harbor_visit tides forecast_board traffic_day traffic_night traffic_harbor squall_pass marine_life chart_plot lee_sail warp_x4` (the northwest tours pin `day_rate` 1 and are unaffected). A still whose light changes because the day is shorter (day becomes night): pin that still's `game_time_h` to its value at 12, as `weather_cycle` does, so its baseline still applies. A behaviour target that moved only because tides or weather steps now come sooner: report it in the notes; do not loosen the target without saying so.
- Never run `--accept`. Scenarios whose baseline needs a new image (`warp_x4`, `day_24h`) are left for Yoeun's `--accept`.

## 9. Out of scope

- A "sail there" skip or teleport (Yoeun: no).
- Giving passage mode the warp-only reasons (traffic within 0.5 nm, dock zones, emergencies, fog, the message catch-all). That would change 55's tested behaviour; a later ticket can do it through `StopReasons`.
- Warp in Learn. Rails for AI boats at warp (36's 2 km rails stay passage-only). A Deck performance fix for ×4 with 3D on (32).
- Changing the contract deadline rule (Yoeun: straight line, 4 kn, +50%, unchanged).

## 10. Done when

- [ ] ×1/×2/×4 in 3D and ×8/×16 on the chart work from pad and keyboard, end bit-identical to ×1, and drop to ×1 for every reason in section 5; Learn stays ×1.
- [ ] `cruise_day_rate` is 24; every effect listed in section 5 is handled as written (the two flagged defaults as Yoeun decided), and the ticket notes record the results.
- [ ] Tests and the quality runs pass; `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#99 Time warp and a faster day clock".
