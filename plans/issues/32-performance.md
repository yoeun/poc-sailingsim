# 32 Performance pass on the Steam Deck

Milestone: M6 Steam Deck · Status: see README

## 1. Goal

The game holds a steady 40 fps on the Steam Deck at 1280 × 800 with the Steam Deck preset, in the worst case the game has: a stormy squall with rain and lightning at the harbour entrance with other boats around. This ticket builds the benchmark scene and the measuring tools, finds what costs too much, and fixes it within the agreed budgets.

## 2. Depends on

- 31 (Deck build and install). Everything visual up to here (02, 11, 13–18, 20, 22, 26–30, 54, 66).
- 67 (F3 debug overlay). 52 (presets).

## 3. Files

- `tests/bench_stormy.tscn`, `tests/bench_stormy.gd` (the fixed benchmark scene, spec I29)
- `tools/bench.sh` (runs the benchmark for 120 s and writes `build/bench/<date>-<platform>.json` + a frame-time plot PNG)
- `ui/debug/perf_overlay.gd` (extend F3: per-system timing bars)
- `autoload/perf.gd` (class `Perf`: `begin(name)` / `end(name)` scoped timers that compile to nothing in release builds; per-frame averages)
- `plans/issues/ref/perf_baseline.md` (the measured table, written by this ticket)

## 4. Interfaces

```gdscript
# autoload Perf (debug builds only do work)
func begin(section: StringName) -> void
func end(section: StringName) -> void
func averages_ms() -> Dictionary         # last 120 frames
```

## 5. Behaviour

**Targets** (spec section 27 and M14): 40 fps locked on the Deck with the Deck preset (frame ≤ 25 ms, 1% low ≥ 36 fps); 60 fps at High on an M1-class Mac. Budget at 40 fps (25 ms): simulation ≤ 2 ms (boat physics 2 ms within it), ocean ≤ 4 ms, islands ≤ 5 ms, sky and weather ≤ 3 ms, UI ≤ 1 ms, effects ≤ 2 ms, wildlife ≤ 1 ms, AI ≤ 1 ms, audio ≤ 1 ms; rendering of everything else uses the remainder. Memory ≤ 2 GB RAM, ≤ 1.5 GB VRAM.

**Benchmark scene** (spec I29): tropical region, seed "1234", weather Stormy with rain and lightning (squall at the boat), the boat 300 m outside Port Calder's entrance on a reach under auto-sail at reef 2, camera chase default, 3 AI boats (until ticket 36 exists, 3 static moored boats in motion along a circle at 5 kn as stand-ins), 19:00 game time (dusk, lights on). Runs 120 s, fixed seed, the same every run.

**Measuring:** `bench.sh` launches the exported build (Deck: run on the Deck over SSH per 31's guide, or from Gaming Mode with `--bench` argument; Mac: locally) with `-- --bench`, logs frame times and `Perf` sections every frame, writes JSON (avg, p50, p95, p99, 1% low fps, per-section averages, RAM/VRAM from `Performance` monitors) and a plot. Wrap every system's per-frame work in `Perf.begin/end` with these names: `sim`, `ocean`, `islands`, `sky`, `weather_fx`, `ui`, `effects`, `wildlife`, `ai`, `audio`.

**Fix order if over budget** (apply in this order, re-measure after each; stop when the target holds): 1) render scale for the Deck preset 0.85 → 0.75 with FSR; 2) shadows 1024 → 512 and shadow distance 120 m; 3) ocean grid 150 → 120 and LOD distances −20%; 4) island LOD distances −25% and impostors from 2 km; 5) clouds 30 → 20, rain drops 3,000 → 2,000; 6) birds and fish culled from 1 km; 7) switch the Deck preset to the Mobile renderer (spec section 27) and re-check the quality-loop stills for visual regressions. Every change goes in the Deck preset values in ticket 52's table (update the table in `settings.gd` and in ticket 52's file); High is not lowered.

**Stutter:** measure the first 60 s after a fresh install (shader compile hitches): no frame over 100 ms after the loading screen. If there are, add the offending materials to 53's warm-up list.

**Passage mode** (spec I5): at ×16 the simulation ≤ 6 ms a frame on the Deck — measure with a passage in the benchmark build (`--bench-passage`).

## 6. Steps

1. `Perf` timers in every system; F3 bars. 2. Benchmark scene and `bench.sh`. 3. Measure Mac High and Deck preset (Yoeun runs the Deck pass with the guide; the builder can also SSH if Yoeun has set it up). 4. Apply the fix order until targets hold. 5. Record `perf_baseline.md`.

## 7. Tests

- `bench.sh` on the Mac at High: avg ≥ 60 fps, p99 ≤ 20 ms.
- On the Deck (Yoeun-run or SSH): avg ≥ 40 fps with the 40 cap, 1% low ≥ 36 fps, every section within its budget, RAM ≤ 2 GB, VRAM ≤ 1.5 GB; passage ×16 simulation ≤ 6 ms.
- All earlier tests and quality gates still pass after the preset changes.

## 8. Quality gates

Re-run the render scenarios for 15 (sky), 27 (wake), 54 (region tour), 66 (islands tour) with the final Deck preset: no rubric line drops below 3.

## 9. Out of scope

- New visual features. Ocean replacement: 45.

## 10. Done when

- [ ] Targets above met and recorded in `perf_baseline.md` with the Deck numbers.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#32 Performance pass on the Steam Deck".
