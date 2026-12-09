# 38 Chart plotting tools

Milestone: M8 ASA 103 skills · Status: see README

## 1. Goal

The chart becomes a real navigation tool. A tool wheel in the full chart offers a hand-bearing compass, a two-bearing fix, dead reckoning, dividers for distance, and a plotter (parallel rule). The player can find the boat's position the traditional way, plan a course, and compare the result with where the boat really is.

## 2. Depends on

- 21 (full chart, `ChartView`, cursor, snapping, `chart_tools` (Y), A select, `NavUtil` with magnetic conversion, wind lines toggle), 10 (right stick in CHART, triggers), 37 (mark info), 01 (`Clock.sim_time`), 04 (boat position, heading, STW), 57 (`SkillChecker`, `LearnProgress`).

## 3. Files

- `ui/chart/tool_wheel.gd`, `.tscn` (radial menu in the chart)
- `ui/chart/plot_layer.gd` (class `PlotLayer`: everything plotted, drawn as a `ChartView` overlay)
- `ui/chart/tools/bearing_tool.gd`, `fix_tool.gd`, `dr_tool.gd`, `dividers_tool.gd`, `plotter_tool.gd`
- `learn/checkers/fix_checker.gd` (logbook rule)
- `tests/test_plotting.gd`

## 4. Interfaces

```gdscript
class_name PlotLayer extends RefCounted
var lines: Array[Dictionary]     # { "a": Vector2, "b": Vector2, "label": String, "kind": &"lop"|&"course"|&"dr" }
var fixes: Array[Dictionary]     # { "p": Vector2, "sim_time": float, "label": "Fix 14:20" }
var dr_track: Dictionary         # { "from": Vector2, "course_deg_m": float, "speed_kn": float, "start_sim_time": float }
func clear() -> void
func to_dict() -> Dictionary     # saved with the chart track (25)
func from_dict(d: Dictionary) -> void
```

## 5. Behaviour

**Tool wheel** (spec I17): in the full chart, Y opens a wheel (it replaces 21's interim "Y toggles wind lines"): Bearing, Fix, DR, Dividers, Plotter, Wind lines (toggle), Clear plot. Right stick picks, A chooses, B closes. The chosen tool stays active until B.

- **Bearing** (hand-bearing compass): the cursor snaps to marks, lighthouses and island peaks (HIGH islands' summits count as charted landmarks); A takes a bearing from the boat's TRUE position to it, with a seeded random error of ±2° (uniform; like a real hand-bearing compass), shown as "Bearing 047°M". Then A again draws the line of position (LOP): a line through the landmark along the reciprocal, 3 nm long, labelled "047°M 14:20" (game clock).
- **Fix:** take two bearings with the Bearing tool on landmarks at least 30° apart in bearing (warn "Pick landmarks further apart" otherwise); their LOPs intersect → a fix symbol (circle with a dot) labelled with the time. The fix is where the lines cross, not the true position (the error matters).
- **DR (dead reckoning):** from the last fix (or the boat's last known fix; if none, the tool asks for a fix first), A starts a DR track along the boat's current heading (°M) at its current STW, both rounded (1°, 0.1 kn) and shown; the DR track is drawn as a dashed line with a tick and the time every 5 real minutes of sim time (spec I17; DR uses real elapsed time, spec section 2), updating as time runs. A again resets it from the newest fix.
- **Dividers:** A places point 1, A places point 2: shows the distance in nm (two decimals) and the bearing; the third A starts again.
- **Plotter** (parallel rule): A places a point; the right stick rotates a line through it (1° per step at full stick, 30°/s), the bearing shown in °M; A draws it as a course line. Bumpers fine-tune by 1°.
- **Clear plot:** removes all plotted lines, fixes and the DR track (confirm).
- Plotted items are saved (with the chart track in the save, ticket 25 registers `plot` after `track`).

**Logbook rule** (spec section 25 lists chart plotting as a skill; the 34.1 table has no Cruise rule for it, so this is the proposed rule): plot a two-bearing fix within 100 m of the boat's true position at the time of the second bearing → `LearnProgress.tick_skill(&"fix")`. (Planning adds this row to the spec's logbook column.)

## 6. Steps

1. Tool wheel. 2. `PlotLayer` and drawing. 3. Bearing and fix. 4. DR. 5. Dividers and plotter. 6. Save hooks, checker, tests.

## 7. Tests

`tests/test_plotting.gd`:
- With the bearing error set to 0 (test hook), two LOPs from known positions intersect within 1 m of the boat's position.
- With the ±2° error, a fix on two marks 1 nm away at 90° apart lands within 80 m of the truth (worst case ≈ 1852 × tan 2° × √2 ≈ 91 m; assert < 100 m).
- DR from a fix at 6.0 kn on 090°M for 10 real minutes (no current) ends within 1% of the true position (spec section 2 acceptance) and has 2 ticks.
- Dividers: 1,852 m → "1.00 nm".
- Landmarks closer than 30° apart in bearing → warning, no fix.
- Plot items survive save and load.

## 8. Quality gates

Render still `chart_plot` (a fix and a DR track on the full chart near Mount Ashby): rubric "Chart" (plotted lines and labels are readable and look like a paper chart's pencil work).

## 9. Out of scope

- Tide and current vectors on the chart: 39. Learn C3/C4 scripts: 64.

## 10. Done when

- [x] Tests and the quality gate pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#38 Chart plotting tools".

## Build notes (ticket 38)

- **Controls in the chart.** Y (`chart_tools`) opens the `ToolWheel` (9 entries clockwise from the top: Bearing, Fix, DR, Dividers, Plotter, Wind lines, Forecast, Tide table, Clear plot). The right stick (or the left stick, or the mouse) picks, A chooses, B or Y closes. B in CHART is now `chart_back` (help "Back"): wheel, then a pending Clear plot, then the active tool, then the chart; View / G still close the chart at once (`chart_close`). Ticket 40's `chart_forecast` on D-pad right is gone (moved into the wheel as "Forecast"; `SHARED_OK` pair removed), so D-pad right / L is the helm lock again while the chart is open (ticket 34). Ticket 39's tide table moved into the wheel as "Tide table" (on by default, so the tides scenario still shows it; greyed out without a tide). New `InputRouter.chart_look()` (right stick) and `chart_bumpers()` (RB +1, LB -1, fine-tune 1°); `look_stick()` returns zero in CHART so the camera does not orbit behind the chart. Help shows "Pick tool / turn line" and "Fine-tune bearing" in the chart; Remap counts the bumpers in CHART. The keyboard has no right stick: the mouse aims the plotter's line and picks in the wheel; Q / S are the bumpers.
- **Tools** (`ui/chart/tools/`, base `PlotTool`): each gets A (`press`), the right stick x (`turn`), bumper presses (`fine`) and the mouse (`aim`), draws previews, and fills the tool panel bottom centre (title, lines, amber warning, button glyphs; it sits above ticket 55's passage chips and the cursor label avoids it). Bearing and Fix snap only to landmarks: every chart symbol but docks, anchorages and mooring balls, plus the summits of HIGH islands (`FullChart.peaks()`: the shape's `hill_center`, drawn on the full chart as a small triangle with the height). Compass readings are whole magnetic degrees picked uniformly within ±2° of the truth (`BearingTool.error_max_deg`, test hook; seeded by `Game.rng_seed(Game.RNG_PLOT)` and `PlotLayer.bearings_taken`, so the worst fix error at 1 nm / 90° stays under 100 m). The Fix tool's 30° rule uses the angle at which the two lines cross (so bearings 170° apart are refused too); the second bearing is dropped with the warning. DR starts from the newest fix's sim time and position. Dividers' third A places a new point 1. Plotter course lines run 3 nm from their point.
- **PlotLayer** (`ui/chart/plot_layer.gd`): the spec's fields plus `bearings_taken`, fixes keep `game_time`, the DR track keeps `start_game_time` (labels use the game clock: a DR tick every 5 real minutes is an hour of game time at day rate 12). Lines are 1.5 px dark grey "pencil" with italic labels along them (at 55% of the line, kept inside the view), fixes are a circle with a dot, the DR track is dashed with ticks and ends in a half-circle DR symbol. World owns it (`World.plot`), `SaveGame` registers `plot` after `track` (no SAVE_VERSION bump: an older save without it loads with an empty plot).
- **Logbook rule.** `FixChecker` (`learn/checkers/fix_checker.gd`, skill `fix`, step `SKILL_FIX_STEP`, params `max_error_m` default 100) hears the new `Events.fix_plotted(fix_p, true_p)` as the checker event `fix_plotted { fix_p, true_p }`. World makes one in Cruise (mode logbook, ticks `LearnProgress` "fix"); `LessonRunner` forwards the event in Learn. A fix further out than the limit hints `SKILL_FIX_OFF` and keeps waiting.
- **For later tickets.** 42 (skills logbook): take over World's `fixes` checker like `channels`; the rule text is the table row "fix". 64 (C3/C4): `FixChecker.new()`, `setup(world, {"max_error_m": 100}, &"learn")`; a lesson can drive the chart through `FullChart.open_wheel()`, `wheel.selected`, `press_a()`, `set_tool()`, `set_cursor_px()` (the quality script `tests/quality/scripts/chart_plot.gd` does a whole fix and DR this way). 63 (quiz): `PlotLayer.deg_m_text`, `nm_text`, `crossing_deg`, `DividersTool.measure` give the plotting words and numbers.
- **Quality.** New render scenario `chart_plot` (fix on Mount Ashby's summit and Isla Verde's red nun, a DR track with two ticks, wind lines turned off in the wheel, the DR tool's panel). Judge: Chart 4, gate passed. It has no baseline yet: **Yoeun needs to run `tools/quality.sh chart_plot --accept`** to record one. Rubric line (38) added under Chart.
