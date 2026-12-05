# 39 Tides and tidal currents

Milestone: M8 ASA 103 skills · Status: see README

## 1. Goal

The sea rises and falls twice a game day and the water flows through the reef passes with it. Shallow reefs dry at low water and cover at high, the boat drifts in the current, the depth sounder and anchoring take the tide into account, floating pontoons ride up and down, and the chart has a tide table. In the tropics the tide is small and gentle; the cold-water region later has big tides and strong currents through the same code.

## 2. Depends on

- 54 (`RegionData.tide_harmonics`, `Seabed.tide_fn` hook, datum: depth image stores depth below LAT; `depth(p) = depth_below_lat − Σamps + tide(t)`), 02 (`Waves.current(p)`, ocean shader tide uniform), 04 (physics already subtracts current from the water-relative velocity), 07 (anchor low-tide warning: "Will touch bottom at low tide" when the lowest water over the next 12 game hours is under draft + 0.5 m), 66 (floating pontoons, fixed docks), 20 (HUD under the depth chart), 21 (chart panel), 14 (`Clock.game_time`), 22 (bake tool pattern).

## 3. Files

- `sim/tide.gd` (class `Tide`, static): height, rate, predictions, highs and lows
- `tools/bake_currents.gd` (writes `data/regions/tropical/currents.exr`; also run by `bake_region.gd`)
- `sim/current_field.gd` (class `CurrentField`): loads the map, gives `current(p, t)`
- `ui/hud/tide_widget.gd` (tide arrow and "Rising 0.4 m" under the depth chart; current arrow)
- `ui/chart/tide_table.gd` (chart panel: today's highs and lows)
- `tests/test_tide.gd`

## 4. Interfaces

```gdscript
class_name Tide extends RefCounted
static func height(game_time: float) -> float            # metres above MSL
static func rate(game_time: float) -> float              # m per game hour
static func norm_rate(game_time: float) -> float         # −1 (max ebb) .. +1 (max flood)
static func lowest_between(t0: float, t1: float) -> float
static func extremes(day: int) -> Array[Dictionary]      # [{ "kind": &"high"|&"low", "game_time": float, "height": float }]
```

## 5. Behaviour

- **Height** (spec section 18 and I11): `h(t) = Σ amp_i × cos(2π × t_h / period_i − phase_i)` with `t_h` in game hours since day 1 00:00 (phase 0 at day 1 00:00). Tropical: M2 12.42 h 0.35 m, S2 12.00 h 0.12 m (spring range about 0.94 m). K1 (23.93 h) where a region gives it. Set `Seabed.tide_fn = func(t): return Tide.height(t)`, so `Seabed.depth` includes the tide everywhere (grounding, anchoring, sounder, auto-sail, passage checks). The ocean shader's tide uniform raises the water surface (y = h) and shallow colours follow. Fixed docks stay at 1.3 m above MSL; floating pontoons follow `h`.
- **Rate:** `norm_rate = rate / max|rate|` where max|rate| is computed once per region from the harmonics (sum of 2π × amp / period).
- **Current field** (baked offline, 64 m grid, vectors at peak flood in m/s): tropical: a weak regional flood set of 0.15 m/s (0.3 kn) toward 300° in open water, reduced linearly to 0 within 200 m of land; in each atoll pass a jet along the pass axis into the lagoon (flood) of 0.77 m/s (1.5 kn) at the centreline, falling off as a Gaussian across the pass (σ = 25 m) and along it (σ = 120 m from the pass centre); inside lagoons 0.05 m/s. `current(p, t) = field(p) × norm_rate(t)` (ebb reverses it). `Waves.current(p)` returns `current(p, Clock.game_time)` (bilinear). Physics needs no change (ticket 04 subtracts it).
- **HUD** (spec I16): under the round depth chart, one line: an up or down arrow and "Tide 0.6 m, rising" (height above chart datum, `h + Σamps`, one decimal); below it a current arrow pointing where the water flows with "1.2 kn", shown only when the current at the boat is over 0.5 kn.
- **Chart:** a tide table panel (in 38's tool wheel as "Tide table"): today's highs and lows with game times and heights above datum; current arrows on the chart over the passes (opacity 0.5, every 70 px) when the wind lines are shown.
- **Anchoring:** 07's low-tide warning now uses `Tide.lowest_between(now, now + 12 game h)`.
- **Skip time** (14): stops early when the tide brings the keel within 0.3 m of the bottom (I6) — now real.

## 6. Steps

1. `Tide` with tests; hook `Seabed.tide_fn`; shader uniform; pontoons. 2. Current bake and `CurrentField`; `Waves.current`. 3. HUD widget, chart tide table and arrows. 4. Anchor and skip-time hooks. 5. Tests.

## 7. Tests

`tests/test_tide.gd`:
- Tropical spring range (M2 and S2 in phase) 0.94 m ± 0.01; M2 period visible in `extremes` (highs about 12.4 game h apart).
- `Seabed.depth` at a point changes by exactly `Tide.height` difference over time.
- **Drying reef** (spec acceptance): a pixel charted at 0.2 m below datum has `Seabed.depth` under 0.3 m at spring low water and over 1.0 m at spring high water (expected about 0.2 m and 1.14 m).
- **Pass current** (spec acceptance): at peak flood, drifting with sails down and engine off in Blue Lagoon's pass centre, the boat moves at 1.5 kn ± 0.1 over ground.
- Anchor warning fires when the lowest water in 12 h is under 2.2 m.
- Day rate 12 vs 24: tide period in real minutes halves at 24 (formula of game time).

## 8. Quality gates

Render stills `tide_low` and `tide_high` (Turtle Reef's reef flat at spring low and high, top_down): rubric "Water" (the reef dries at low water and is covered at high; colours change accordingly). Behaviour: `region_tour` still passes.

## 9. Out of scope

- Cold-water region tides and strong currents: 44 (data only). Tidal streams atlas UI: not in v1.

## 10. Done when

- [ ] Tests and the quality gate pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#39 Tides and tidal currents".
