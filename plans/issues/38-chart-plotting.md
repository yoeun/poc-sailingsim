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

- [ ] Tests and the quality gate pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#38 Chart plotting tools".
