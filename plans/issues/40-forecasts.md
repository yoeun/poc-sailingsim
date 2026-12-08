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

- [x] Tests and the quality gate pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#40 Weather forecasts".

## Build notes (2026-12-08)

- **Chart entry without 38:** the chart tool wheel (ticket 38) is not built yet, so the chart opens the board with its own command `chart_forecast` on D-pad right / L in the CHART context (InputRouter.CONTEXT_ROUTES, InputMapTable.SHARED_OK, help "Forecast"); the panel sits on the chart's right side under the top strip, above the tide table. **38:** move it into the wheel as "Forecast" (`FullChart.toggle_forecast()`) and free D-pad right.
- **Current block:** the board's first block is the block now in force (the weather's target kind and `Weather.step_wind_from_deg`, new, saved), forecast with the same seeded one-rung-off roll as when it was ahead (`WeatherPlan.forecast_step`, split out of `forecast()`), so a block never changes as it comes closer. A block the plan does not hold (locked lesson weather) repeats the one before.
- **Hurricane lead:** a hurricane enters the plan 24 game hours ahead, one block past the board's 8 blocks; the red line shows from the warning, and the hurricane block joins the board 3 hours later. The line also shows whenever a hurricane block is on the board without an active warning (a second hurricane while the first is pending; `Weather.setup` now also announces any hurricane in a freshly rolled plan).
- **Sea breeze:** a region's afternoon sea breeze (ticket 44, Northern Sound) is added to the block's speed (averaged over the block), so the board does not under-forecast the afternoon there.
- **Tuning:** `WeatherConfig.forecast_spread_kn` (2), `forecast_gust_factor` (0.35), `forecast_squall_index` (3 = rain).
- **Banner:** ticket 13's `ShelterBanner` already does the "Seek shelter" banner; reused unchanged.
- **Learn hooks (57, 63, 64):** `ForecastBoard.blocks(Weather.main, game_time)` returns the 8 blocks as data (start, end, kind, wind_from_deg, speed_kn/lo/hi, gust_kn, squalls) and `ForecastBoard.hurricane_line()` the red line, so C11's questions and quiz items can be written from the same data the board draws; a lesson can show a `ForecastBoard` (`ui/forecast/forecast_board.tscn`, `layout` GRID or LIST) with `show_from(Clock.game_time)`.
- The services tab's old forecast rows (and the strings TRADE_FORECAST, TRADE_WIND) are gone; the board shows at every dock.
- Quality: new scenario `forecast_board` (stills forecast_trade, forecast_chart; rubric Menus with a new (40) clause). It has no baseline yet: `tools/quality.sh forecast_board --accept` is Yoeun's call.
