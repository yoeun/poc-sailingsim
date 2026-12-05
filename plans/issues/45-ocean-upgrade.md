# 45 Ocean upgrade evaluation

Milestone: M10 Ocean upgrade · Status: see README

## 1. Goal

Find out whether a better ocean (GodotOceanWaves, an FFT ocean under the MIT licence, or Swell once it is released) can replace the Gerstner water behind the same `Waves` interface, giving realistic open-ocean storms and big waves, and adopt it if it fits the Steam Deck budget. Gerstner stays as a fallback preset. This also prepares the ground for an underwater view later (diving).

## 2. Depends on

- 02 (`Waves` API: `height(p)`, `velocity(p)`, `normal(p)`, `current(p)`, `sea_dir`, `sea_scale`, `update_sea_state`, `shelter_fn`; the ocean mesh and shader; WaterConfig), 32 (benchmark scene and `bench.sh`), 54 (depth texture for shallow damping and colours), 68 (quality loop), every physics test.

## 3. Files

- `water/backends/gerstner_backend.gd` (the current code moved behind a backend interface)
- `water/backends/fft_backend.gd` (GodotOceanWaves integration)
- `sim/waves.gd` (delegates to the active backend; picked by WaterConfig `backend` and the graphics preset). Ticket fix: `Waves` lives in `sim/` since ticket 02, not `water/`.
- `water/backends/wave_backend.gd`, `water/backends/fft_spectrum.gd` (CPU copy of the GPU spectrum), `water/gerstner_ocean.gd` (was `world/ocean.gd`; `world/ocean.gd` now only holds the backend's `render_node()`), `water/fft_ocean.gd` and `.gdshader`, `tools/ocean_bench.tscn` (windowed GPU bench and readback check), `tools/ocean_cpu_bench.tscn`
- `addons/ocean_waves/` (vendored GodotOceanWaves at a pinned commit, its LICENSE kept)
- `plans/issues/ref/ocean_upgrade_report.md` (the measured comparison and the decision)
- `tests/test_waves_backends.gd`

## 4. Interfaces

```gdscript
# water/backends/wave_backend.gd
class_name WaveBackend extends RefCounted
func height(p: Vector2, t: float) -> float
func velocity(p: Vector2, t: float) -> Vector3
func normal(p: Vector2, t: float) -> Vector3
func update_sea_state(dt: float, wind_mps: float, wind_from: float) -> void
func render_node() -> Node3D
```

`Waves` keeps exactly its public API; nothing outside `water/` changes. Ticket fix: that was not possible as written. `sim/waves.gd` (the API), `sim/water_config.gd` (backend and FFT settings), `world/ocean.gd` (now a host for `render_node()`) and `tests/test_waves.gd` (pins the Gerstner backend for its Gerstner-only checks) changed too. Additions to the API: `Waves.backend()`, `set_backend()`, `reset_backend()`, `backend_name()`, `render_node()`, `shelter_at()`.

## 5. Behaviour

- **Candidates:** GodotOceanWaves (github.com/2Retr0/GodotOceanWaves, MIT): vendor a pinned commit compatible with Godot 4.7; check whether Swell has been released (search the Godot forum and Asset Library) and, if so and its licence allows, evaluate it the same way; otherwise note "not available" in the report.
- **Criteria** (spec section 29): Deck GPU cost ≤ 4 ms in `bench_stormy`; physics queries by a CPU copy of the spectrum (or CPU readback) at ≤ 0.5 ms for 32 queries per frame; storms up to Hurricane look right (rubric); shallow-water damping using the depth texture (waves shrink over reefs and in lagoons as `shelter_fn` does today); deterministic from the seed (headless tests reproducible).
- **CPU heights:** the FFT backend keeps a CPU-side evaluation of the same spectrum at low resolution (e.g. the 16 largest components as Gerstner terms, or a CPU FFT at 64² updated at 10 Hz and bilinearly sampled) so physics never waits for the GPU; the visual and physical surfaces must agree within 10% of Hs at the boat (test).
- **Decision:** if every criterion passes, FFT becomes the default for High and Medium; the Deck preset uses it only if its cost passes there, else Gerstner; Low stays Gerstner. Write the measured numbers and decision in `ocean_upgrade_report.md`.
- **Underwater (room only):** record in the report what each backend needs for an underwater view (underside rendering, fog, caustics) so later diving work can start from it; build nothing.

## 6. Steps

1. Backend interface; move Gerstner behind it (all tests pass unchanged). 2. Vendor and integrate GodotOceanWaves. 3. CPU height path. 4. Shallow damping and determinism. 5. Measure (Mac and Deck), rubric runs, report, decision.

## 7. Tests

`tests/test_waves_backends.gd`: both backends satisfy the `Waves` contract tests from ticket 02 (heights finite, Hs targets per sea state within their ranges, determinism from the seed, shelter reduces amplitude); visual vs CPU height agreement within 10% of Hs; all physics and triangle tests pass with each backend.

## 8. Quality gates

Run every water-related render scenario (02, 15, 17, 27, 54, 66) with the FFT backend: no rubric line below its Gerstner score, and "Water" ≥ 4 for the Stormy and Hurricane stills. Bench numbers from 32's `bench.sh` with each backend.

## 9. Out of scope

- Underwater view, breaking surf simulation, buoyancy for other objects.

## 10. Done when

- [ ] Report written with numbers and the decision; tests and gates pass for whichever backend is the default.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#45 Ocean upgrade evaluation". (check passes and the work is merged; status is `blocked`, see below)

## Blocked

Built and merged on 2026-12-05: the backend interface (Gerstner behind it, all ticket 02 tests unchanged), GodotOceanWaves vendored at `a171446` and driven at `Waves.time`, the CPU spectrum copy (it matches the GPU texels to half-float precision), shallow and shelter damping on the CPU, determinism, `tests/test_waves_backends.gd`, and the report with the Mac numbers (`plans/issues/ref/ocean_upgrade_report.md`). Swell is not released (only a forum preview). The provisional decision is that **Gerstner stays the default**, because the criteria can't all be checked yet:

1. **Deck numbers missing:** there is no Deck here, and ticket 32's `bench_stormy`/`bench.sh` don't exist yet. On the Mac: 0.40 ms GPU for the FFT pass at 256², and 0.48 ms CPU for 32 queries (at the 0.5 ms limit, probably over on the Deck). Run `tools/ocean_cpu_bench.tscn` and 32's bench on the Deck.
2. **Quality gates not run:** `tools/quality.sh` is ticket 68 (scenarios 15, 17, 54, 66 don't exist either). A row `ocean_fft` was added to 68's scenario table.
3. **Shallow-water look:** the shader's depth-texture hook waits for ticket 54.

The README row said "Depends on 02", but section 2 lists 32, 54 and 68; the row is fixed to match. Pick this ticket up again when 32, 54 and 68 are done.
