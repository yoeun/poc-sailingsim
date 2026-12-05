# Ocean upgrade evaluation (ticket 45)

Measured on 2026-12-05 on Yoeun's Mac (Apple M2 Pro, Metal 3.2, Forward+, Godot 4.7.2). Nothing was measured on the Steam Deck yet: there is no Deck here, and the benchmark scene and `bench.sh` (ticket 32) and the quality loop (ticket 68) don't exist yet.

## Decision

**Gerstner stays the default on every preset for now** (`WaterConfig.backend = &"gerstner"`). The FFT backend is built, tested and can be switched on (`backend = &"fft"` in `data/water_config.tres`, or `SAILSIM_WAVES=fft` in the environment). It is not the default because three of the five criteria can't be checked yet (Deck GPU cost, the storm rubric, the shallow-water look with the real depth texture). The CPU criterion only just passes on the Mac and will probably fail on the Deck's CPU. Look at the decision again once tickets 32, 54 and 68 are done and a Deck run has been made (see "What is left" below).

## Candidates

| Candidate | Licence | Status |
| --- | --- | --- |
| GodotOceanWaves (github.com/2Retr0/GodotOceanWaves) | MIT | Vendored at commit `a171446f8174348895aaafc426576c26261058b9` (2024-09-27) in `addons/ocean_waves/` (compute shaders and `render_context.gd`, LICENSE kept, see `PINNED.txt`). Runs on Godot 4.7.2 with two fixes made in our driver, not in the vendored files: Godot 4.7 wants push constants at their exact size (the addon pads them to 16 bytes), and it wants one uniform set per pipeline (the addon shares sets between shaders with different readonly/writeonly flags). |
| Swell | not published | **Not available.** On 2026-12-05 it existed only as a preview thread on the Godot forum ("Swell – a free water system for Godot 4.7.2+") and was not in the Asset Library. Nothing to evaluate. |

## How the FFT backend works

- `water/backends/wave_backend.gd` (`WaveBackend`) is the interface from the ticket, plus `displacement`, `rest_point`, `components` and `significant_height`, so that `Waves` keeps its public API exactly (`sim/waves.gd` now only delegates). Gerstner lives in `water/backends/gerstner_backend.gd`, and all ticket 02 tests pass unchanged.
- Picture: `water/fft_ocean.gd` runs the GodotOceanWaves compute pipeline (JONSWAP/TMA spectrum, Hasselmann spreading, Stockham FFT) every frame at `Waves.time`, for 3 cascades at 256² texels. `water/fft_ocean.gdshader` is adapted from the addon's water shader. The Gerstner far ring is kept for the horizon.
- Physics: `water/backends/fft_spectrum.gd` is an exact CPU copy of the GPU spectrum (same hash, Gaussian, spectrum and spreading). `FftBackend` keeps the 32 largest cells (`fft_cpu_components`) as moving waves. They are scaled so they carry the whole band's energy, and one fixed-point step (`fft_height_steps`) goes from a point to its rest point. Physics never waits for the GPU and runs headless.
- **GPU readback check** (`tools/ocean_bench.tscn`, windowed): GPU displacement texels against `FftBackend.full_cascade` (the CPU sum over every cell). They agree to the half-float precision of the texture: RMS difference 0.4–2.6 mm against an RMS signal of 0.3–2.5 m, for every cascade, at 256² and 512² and at Hs 1.6 m and 5.7 m. So the CPU copy really is what the GPU draws.
- Sea state: the spectrum's wind snaps to `fft_wind_bins`, with hysteresis. Between snaps only the amplitude follows `sea_scale`, so Hs follows exactly the same curve as the Gerstner sea (4·sqrt(Σa²/2) of the Gerstner components). The tile lengths are set in multiples of the peak wavelength (`fft_tile_per_peak` = 2.7, 0.93, 0.23), so the peak always falls on the same cells and the CPU share stays the same at every wind. A snap rebuilds about 2,700 cells on the CPU and regenerates the GPU spectrum, so the wave pattern visibly changes at a snap. Direction changes turn the tile and do not rebuild it. That makes far-away waves sweep while the sea direction turns, which is also how the Gerstner sea behaves.
- Seed: `Game.seed + 808` seeds the cascades, so headless runs can be reproduced (tested).

## Measurements

### CPU: 32 height queries per frame (criterion ≤ 0.5 ms)

`tools/ocean_cpu_bench.tscn`, headless, mean of 200 frames:

| Backend | 6 kn | 12 kn | 23 kn | 40 kn | CPU share of band variance |
| --- | --- | --- | --- | --- | --- |
| Gerstner (4 waves, 5 steps) | 0.28 ms | 0.28 ms | 0.28 ms | 0.28 ms | n/a |
| FFT, 24 waves, 1 step | 0.38 ms | 0.38 ms | 0.39 ms | 0.40 ms | 0.87 |
| **FFT, 32 waves, 1 step (default)** | **0.48 ms** | **0.49 ms** | **0.48 ms** | **0.50 ms** | 0.89–0.90 |
| FFT, 32 waves, 3 steps | 0.90 ms | 0.89 ms | 0.91 ms | 0.93 ms | 0.90 |
| FFT, 64 waves, 3 steps | 1.68 ms | 1.67 ms | 1.69 ms | 1.74 ms | 0.95 |

Passes on the Mac with no margin left. The cost is GDScript: about 0.22 µs per wave per evaluation. The Deck's Zen 2 cores are slower than the M2 Pro's for GDScript, so expect it to **fail on the Deck**. Ways to win it back: fewer waves (24 waves still agree within about 9% of Hs), or a GDExtension for this one loop.

Before the tiles followed the peak wavelength (fixed 197/73/17 m tiles), light winds spread the energy over many cells: 128 waves only carried 83% at 6 kn (3.2 ms per 32 queries), and the agreement test failed.

### Visual against physics at the boat (criterion: within 10% of Hs)

`tests/test_waves_backends.gd`, `test_fft_visual_matches_physics`: 16 times at one point. Visual = the exact full-spectrum surface (4 fixed-point steps), physics = `Waves.height`.

| Wind | Hs | RMS difference | Worst |
| --- | --- | --- | --- |
| 6 kn | 0.16 m | 6.9% of Hs | 0.034 m |
| 12 kn | 0.63 m | 8.7% of Hs | 0.12 m |
| 18 kn | 1.41 m | 8.1% of Hs | 0.23 m |
| 23 kn | 2.31 m | 8.8% of Hs | 0.45 m |

**Passes** as an RMS figure. The worst single moment is about 20% of Hs: the 10% the CPU waves leave out are short waves. If the criterion was meant as a maximum and not an RMS, it fails.

### GPU (criterion: Deck ≤ 4 ms in `bench_stormy`)

`tools/ocean_bench.tscn`, 1280×800, V-sync off, Hs 5.7 m. Metal on the Mac reports 0 for GPU timestamps and for the viewport GPU time, so the cost below comes from the frame-time difference: the compute pass is run N times a frame and the difference is divided by N−1.

| Case | Mean frame | FFT compute pass (3 cascades) |
| --- | --- | --- |
| Gerstner | 0.46–0.48 ms | n/a |
| FFT surface, compute off | 0.44 ms | n/a |
| FFT 128² | 0.76 ms | 0.16 ms |
| **FFT 256² (default)** | **1.03 ms** | **0.40 ms** |
| FFT 512² | 2.26 ms | 1.59 ms |

**Not measured on the Deck.** A rough guess from GPU throughput (the Deck is about 4–5× slower than the M2 Pro) puts 256² at about 2 ms for compute plus surface, inside 4 ms. That is a guess and not a pass.

### Other criteria

- **Storms look right (rubric):** not run, because `tools/quality.sh` (ticket 68) doesn't exist yet. Own look at the 5.7 m stills: the FFT sea has real swell (it hides the horizon from 1.5 m eye height) and foam, but its smooth GGX shading is a different style from the flat-shaded low-poly Gerstner sea, and it reads flatter from the chase-camera height. The rubric has to decide whether that style change is wanted.
- **Shallow-water damping:** physics damps every wave with `tanh(k·depth)` and `shelter_fn` like the Gerstner sea (tested: 1.5 m of water and shelter 0.3 both shrink Hs). The shader damps by the peak wavelength from a depth texture: the hook (`depth_tex_enabled`) is the same as in `ocean.gdshader` and stays off until ticket 54 supplies the texture. Not tested visually.
- **Determinism:** passes. Heights are equal bit for bit between two backends made from the same seed, and another `Game.seed` gives another sea.
- **Physics and triangle tests with each backend:** the full GUT suite (209 tests) passes with `SAILSIM_WAVES=fft` and with the default Gerstner backend. `tests/triangle.tscn -- --ci` with FFT prints `TRIANGLE PASSED`: triangle_12 and _18 pass (laps 43/42/42 min and 38/37/37 min), and triangle_06 and _23 fail only as their known, non-gating issues, the same as with Gerstner.

## Underwater (room only, nothing built)

- **Gerstner:** the near grid uses `cull_disabled`, so its underside already renders. Underwater needs a camera-below-surface test (`Waves.height` at the camera), a depth fog (volumetric fog or a full-screen pass using the depth texture), a ray-marched or tiled caustics texture projected on the seabed, and a Snell's window (total internal reflection outside about 48.6°). The analytic Gerstner normal makes caustics cheap.
- **FFT:** the same list. The surface shader also needs `cull_disabled` (done) and a separate underside lighting branch, because the addon's GGX/SSS model assumes it is seen from above. Caustics can come straight from the normal-map cascades (they are already on the GPU every frame). Foam from the Jacobian can make bubbles under breaking crests. The CPU wave copy answers "is the camera underwater" without a GPU readback.

## What is left (for the ticket's Blocked note)

1. Ticket 32: run `bench.sh` / `bench_stormy` with both backends on the Mac and the Deck. The Deck GPU must be ≤ 4 ms, and the CPU must be ≤ 0.5 ms for 32 queries (`tools/ocean_cpu_bench.tscn` on the Deck).
2. Ticket 68: run the water scenarios with `SAILSIM_WAVES=fft` against the Gerstner run (no rubric line lower, Water ≥ 4 on the Stormy and Hurricane stills). There is a row for this in 68's scenario table.
3. Ticket 54: feed the depth texture to `fft_ocean.gdshader` (`depth_tex`, `depth_rect`, `depth_tex_enabled`) and check that waves shrink over reefs and in lagoons.
4. Then apply the decision rule: FFT is the default for High and Medium if all of these pass, on the Deck only if its own numbers pass, and Low stays Gerstner. The graphics presets come from ticket 52; until then `WaterConfig.backend` is the only switch.
