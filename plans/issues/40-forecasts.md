# 40 Weather forecasts

Milestone: M8 ASA 103 skills · Status: see README

## 1. Goal

Good skippers check the weather before leaving. Every harbour has a forecast board, and the chart has the same forecast: the next 24 game hours in 3-hour blocks with the weather, wind direction and speed, and gusts. It is usually right and sometimes one step off, like a real forecast. Hurricane warnings come at least 24 hours ahead.

## 2. Depends on

- 13 (`Weather` plan: each step pre-rolls the next 8 steps (24 game hours) from the seed; `forecast(from_step)` with a seeded 10% chance per block of showing one step off; `hurricane_warning(arrives_game_time)`; weather table with wind per kind), 24 (Services tab: replace its simple list with this board), 38 (chart tool wheel: add "Forecast"), 21 (chart), 11 (weather pill: tapping is not possible on a pad; the board is the way in), 14 (clock formatting), 57 (Learn C11 uses the board).

## 3. Files

- `ui/forecast/forecast_board.tscn`, `forecast_board.gd` (shared panel)
- `ui/forecast/weather_icons.gd` (simple vector icons drawn in code: sun, sun-cloud, cloud, rain, storm, hurricane)
- `ui/trade/services_tab.gd` (embed the board), `ui/chart/tool_wheel.gd` (add "Forecast")
- `ui/hud/shelter_banner.gd` ("Seek shelter" banner from the hurricane warning on; if 56 or 41 already made it, reuse)
- `tests/test_forecast.gd`

## 4. Interfaces

```gdscript
class_name ForecastBoard extends Control
func show_from(game_time: float) -> void     # 8 blocks starting at the current 3-hour block
```

## 5. Behaviour

- **Board** (spec section 25): title "Forecast · issued 15:00"; 8 rows (or columns on the 760 px trade modal: two rows of 4), one per 3-game-hour block: time range ("15–18"), weather icon and name, wind direction as a compass word and arrow ("NE ↙"), wind speed range in knots ("12–16 kn"), gusts ("gusts 22"), and a squall note for Rain and worse ("squalls likely"). Values come from `Weather.forecast(current_step)`: the plan's kind (or the one-step-off kind for that block, seeded, 10%), the wind for that kind from the weather table (speed ±2 kn around the table's speed, direction from the plan step), gusts = speed × (1 + 0.35 × gustiness). The board never peeks at real outcomes beyond the plan.
- **Hurricane:** when `hurricane_warning` has fired, the board's top line is red: "Hurricane warning: arrives Day 4 about 06:00. Seek shelter in a harbour." The HUD shows the "Seek shelter" banner (spec I9) from the warning until the hurricane arrives, whenever the boat is not docked.
- **Where:** the dock Services tab (every dock), the chart tool wheel "Forecast" (a panel over the chart's right side), and Learn lesson C11's start screen (ticket 64 opens it).
- **Learn C11** asks 2 questions about the board's content (64 writes them from the board's data).

## 6. Steps

1. Icons; board panel. 2. Wire to `Weather.forecast`; hurricane line; banner. 3. Embed in Services and the chart. 4. Tests; still.

## 7. Tests

`tests/test_forecast.gd`:
- With seed "1234", over 200 forecast blocks compared with what then happens, 85–95% match the actual kind (the 10% one-step-off rule), and the mismatches are exactly one step away.
- A hurricane is never shown without the warning line, and the warning comes ≥ 24 game hours before arrival.
- Blocks are aligned to 3-hour game boundaries and labelled with game times.

## 8. Quality gates

Render still `forecast_board` (in the trade modal and in the chart): rubric "Menus" (readable at a glance, icons clear, fits the 760 px modal).

## 9. Out of scope

- VHF weather broadcasts: not in v1. Barometer: not in v1.

## 10. Done when

- [ ] Tests and the quality gate pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#40 Weather forecasts".
