# 02 Water: Waves API and Gerstner ocean

Milestone: M1 Core sailing · Status: see README

## 1. Goal

The player sees a low-poly tropical sea that moves with the wind, and every part of the game (boat, camera, wildlife, effects) asks one place, `Waves`, about the water. The visible surface and the surface the hull floats on are the same numbers, so the boat never floats above or sinks into the drawn waves. The API is narrow on purpose: later the ocean can be swapped for GodotOceanWaves or Swell by reimplementing `Waves` and the shader only.

## 2. Depends on

- 01: `Clock.sim_time` (wave time), `Seabed.depth()` (shallow-water damping; the stub returns 50 m until ticket 54), project folders, `tools/check.sh`.

## 3. Files

- `sim/waves.gd` (class `Waves`, static functions only)
- `sim/water_config.gd` (class `WaterConfig`), `data/water_config.tres`
- `world/ocean.gd`, `world/ocean.tscn`
- `shaders/ocean.gdshader`
- `world/world.tscn` (replace the placeholder plane with `ocean.tscn`)
- `tests/test_waves.gd`

You may read `poc/scripts/waves.gd` and `poc/shaders/ocean.gdshader` for reference; the formulas below are the same, with the tuning knobs added.

## 4. Interfaces

```gdscript
# sim/water_config.gd
class_name WaterConfig extends Resource
@export var steepness: float = 0.55
@export var ref_wind_mps: float = 7.0          # sea_scale 1.0 at this 10 m wind
@export var wind_exponent: float = 2.0         # sea_scale target = (tws / ref_wind) ^ wind_exponent
@export var sea_scale_min: float = 0.15
@export var sea_scale_max: float = 7.0
@export var amp_scale: float = 0.67            # tuning knob, range 0.4–1.2 (see Behaviour)
@export var wavelength_scale: float = 0.8      # tuning knob, range 0.6–1.2
@export var sea_scale_tau_s: float = 120.0     # time constant toward the target
@export var sea_dir_turn_rate: float = deg_to_rad(2.0)   # rad/s
# components relative to sea_dir: x = angle (rad), y = amplitude (m), z = wavelength (m)
@export var components: Array[Vector3] = [Vector3(0.0, 0.35, 34.0), Vector3(0.5, 0.20, 19.0), Vector3(-0.6, 0.12, 11.0), Vector3(1.1, 0.07, 9.0)]
```

```gdscript
# sim/waves.gd
class_name Waves extends RefCounted
const G := 9.81
static var config: WaterConfig          # loaded lazily from res://data/water_config.tres
static var time: float = 0.0            # wave clock in seconds; Ocean sets it to Clock.sim_time each tick
static var sea_dir: Vector2 = Vector2(0, 1)   # unit vector, direction the waves TRAVEL (x, z)
static var sea_scale: float = 1.0
static var shelter_fn: Callable = Callable()  # ticket 54 sets it: func(p: Vector2) -> float in 0..1; empty = 1.0
static func height(p: Vector2) -> float
static func displacement(p: Vector2) -> Vector3     # of the rest point p
static func velocity(p: Vector2) -> Vector3          # orbital velocity at the surface, m/s
static func normal(p: Vector2) -> Vector3
static func current(p: Vector2) -> Vector2           # tidal current; returns Vector2.ZERO until ticket 39
static func update_sea_state(dt: float, tws_mps: float, wind_from: float) -> void
static func shallow_factor(depth_m: float, wavelength_m: float) -> float
static func components_now() -> Array[Vector4]       # per wave: dir.x, dir.y, amplitude, wavelength, after sea_scale, knobs
static func significant_height() -> float            # 4 * sqrt(sum(A^2 / 2)) of components_now()
```

```gdscript
# world/ocean.gd   (root of ocean.tscn, a Node3D named Ocean)
extends Node3D
@export var grid_cells: int = 200            # per side; settings presets use 100/150/200/150 (ticket 52)
@export var size_m: float = 600.0
@export var far_radius_m: float = 20000.0
var follow_target: Node3D                     # camera rig look point; until ticket 09, the World's Camera3D
```

## 5. Behaviour

**Wave components.** For each configured component `(angle, A0, λ0)`:

- direction `d = sea_dir.rotated(angle)` (normalised),
- amplitude `A = A0 × sea_scale × amp_scale × shelter × shallow`, where `shelter = shelter_fn.call(p)` if set, else 1, and `shallow = shallow_factor(Seabed.depth(p), λ)` (both evaluated at the query point),
- wavelength `λ = λ0 × sqrt(sea_scale) × wavelength_scale`,
- `k = 2π / λ`, `ω = sqrt(G k)`, phase `f = k (d · p) − ω t`.

**Gerstner displacement** of a rest point p (same as the PoC): per wave, horizontal amplitude `h = min(steepness / (4 k), A)`; displacement += `(d.x · h · cos f, A · sin f, d.y · h · cos f)`.

**height(p):** Gerstner moves points sideways, so find the rest point that ends up above p by 5 fixed-point steps: `q = p; repeat 5: q = p − displacement(q).xz`; return `displacement(q).y`. (3 steps leave up to 3 cm of error at sea_scale 7, failing the 1 cm surface consistency test; 5 steps measured 6 mm worst over 20 000 samples.)

**velocity(p):** time derivative of the displacement at rest point p: per wave `(d.x · h · ω · sin f, −A · ω · cos f, d.y · h · ω · sin f)`.

**normal(p):** central differences of `height()` with ε = 0.5 m: `Vector3(−(h(x+ε) − h(x−ε)), 2ε, −(h(z+ε) − h(z−ε))).normalized()`.

**shallow_factor(depth, λ):** 1.0 if `depth ≥ λ / 2`, else `tanh(k · max(depth, 0))` with `k = 2π / λ`. So lagoons and shoals are flat.

**Sea state follows the wind** (`update_sea_state`, called every physics tick by `world.gd` once ticket 03 lands):

- target `= clamp((tws / ref_wind_mps) ^ wind_exponent, sea_scale_min, sea_scale_max)`; `sea_scale += (target − sea_scale) × (1 − exp(−dt / 120))`.
- The downwind direction is `wind_from + π` (compass angle, 0 = north = −Z, clockwise): as a vector `Vector2(sin(a), −cos(a))`. `sea_dir` turns toward it at most 2°/s (shortest way).

**Why amp_scale 0.67 and wavelength_scale 0.8:** with the raw components, significant wave height (Hs = 4σ) at sea_scale 1 is 1.21 m, about 1.6× too high for the behaviour targets at 12–23 kn, and the main period is about 0.4 s too long. 0.67 and 0.8 put every wind inside the targets below. They are tuning knobs: if a later change moves the targets, change these, not the code.

**Ocean mesh** (`ocean.gd`):

- A `MeshInstance3D` with a flat `PlaneMesh` `size_m` square, `grid_cells × grid_cells` subdivisions, material `ocean.gdshader` in near mode. Every frame, move it to the follow target's x, z position snapped to the grid step (`size_m / grid_cells` = 3 m) so the vertices don't swim.
- A second `MeshInstance3D`: a flat disc of radius `far_radius_m` (64 segments) at y = −0.05, centred the same way, with the same shader in far mode (`far = true`: no vertex displacement, normals from the same waves only, fading to a flat normal by 2 km). Cut a 290 m-radius hole in the disc or draw it with a lower render priority so the near grid wins.
- `_physics_process` with `process_priority = −100` (runs before the boat): `Waves.time = Clock.sim_time`.
- `_process`: writes uniforms each frame: `wave_dirs[4]` (vec2), `wave_amp[4]`, `wave_len[4]`, `steepness`, `time` (= `Waves.time` interpolated by the frame fraction is not needed; just `Clock.sim_time`), `far`.

**Shader** (`shaders/ocean.gdshader`, spatial, `render_mode cull_disabled`):

- Vertex: the same Gerstner displacement as `displacement()` (no shelter or shallow factor in the shader for now; ticket 54 adds the shelter and depth textures as uniforms). Normal from the analytic Gerstner derivative.
- Fragment: low-poly look, flat shaded (`NORMAL` from screen-space derivatives of `VERTEX`). Colour by depth: deep #0b4f7a at ≥ 40 m, mid #1d8fb3 at 10 m, shallow #4fd1c5 at 3 m, sand #e6d8a8 at 0 m, blended linearly between these depths. Until ticket 54 the depth comes from a uniform `default_depth = 50.0` (so the sea is deep blue). Add `uniform sampler2D depth_tex` and `uniform vec4 depth_rect` (x, z, width, height in metres) now with `depth_tex_enabled = false`; ticket 54 fills them.
- Roughness 0.08, specular 0.5, a Fresnel term `pow(1 − dot(N, V), 5)` mixing toward the sky colour #bfe3f5 at 30%, and a crest foam tint (white at 25%) where the vertex height is above 0.7 × the summed amplitude.

## 6. Steps

1. `WaterConfig` + `data/water_config.tres` with the defaults above.
2. `Waves` static functions. Load `config` lazily (`if config == null: config = load(...)`).
3. `tests/test_waves.gd` (section 7) for the math; make it pass headless.
4. `ocean.gdshader`, `ocean.gd`, `ocean.tscn`; put it in `world.tscn` instead of the placeholder plane. Add a temporary `Camera3D` in `world.tscn` at (0, 12, 30) looking at the origin and set it as `follow_target` (ticket 09 replaces it with the camera rig).
5. Shader parity test: port the shader's displacement formula into the test as GDScript and compare (section 7).
6. Run the game: the sea moves, crests are sharp, no seams between the near grid and the far disc, no swimming when the camera moves.

## 7. Tests (`tests/test_waves.gd`)

Set `Waves.time` explicitly in each test; reset `sea_scale = 1`, `sea_dir = Vector2(0, 1)`, `shelter_fn = Callable()` in `before_each`.

- **Surface consistency:** for 100 random p within ±300 m and t in 0–600 s, `displacement(q).xz + q` lands within 1 cm of p for the q that `height()` found, at sea_scale 1 and 7.
- **Shader parity:** a GDScript port of the shader's vertex displacement gives the same y as `displacement()` within 1 cm at 100 random points (sea_scale 1 and 7).
- **Velocity:** `velocity(p)` matches `(displacement at t + 0.001 − displacement at t − 0.001) / 0.002` within 1%.
- **Normal:** at sea_scale 0.15 (near flat) `normal()` is within 3° of up.
- **shallow_factor:** `(100, 34)` → 1.0; `(2, 34)` → tanh(2π/34 × 2) ≈ 0.354 ± 0.001 (tanh(0.3696) = 0.3536); `(0, 34)` → 0.
- **Sea state ramp:** from sea_scale 1, tws 14 m/s (target 4.0), 120 s of `update_sea_state(1/60, …)` gives 1 + 3 × (1 − e⁻¹) ≈ 2.896 ± 0.02.
- **Clamp:** tws 0 → target 0.15; tws 30 → 7.0.
- **Sea direction:** wind from 0 (north) → sea_dir turns toward (0, 1) (travelling south); from sea_dir (1, 0) it needs 45 s to turn 90° (±1 s).
- **Behaviour target: significant wave height.** For each wind 6, 12, 18, 23 kn (× 0.514444 m/s), set `sea_scale` to its target directly, sample `height(Vector2(0, 0))` at 10 Hz for 600 s, Hs = 4 × standard deviation. Expect within ±25% of 0.2, 0.6, 1.2, 2.0 m.
- **Behaviour target: peak period.** The longest component's period `sqrt(2π λ / G)` is in 2–3 s at 6 kn, 3–4 s at 12 kn, 4–5 s at 18 kn, 5–6 s at 23 kn (inclusive, ±0.1 s).

## 8. Quality gates

`tools/quality.sh` is built in ticket 68. Until then, skip workflow step 6 for this ticket; ticket 68 runs these gates on 02 and fixes any failure.

- Behaviour (measured in scenario "weather cycle"): Hs and peak period as in the tests above, in the running game. Roll and pitch periods are ticket 04's.
- Rubric "Water": waves read as one coherent sea moving with the wind, not a repeating pattern; no visible tiling within 200 m; the hull sits in the water (from ticket 04); spray and wake follow the hull (ticket 27).
- Tuning knobs if the gate fails: `amp_scale` (0.4–1.2), `wavelength_scale` (0.6–1.2), `wind_exponent` (1.5–2.0).

## 9. Out of scope

- Wind and the call to `update_sea_state`: ticket 03.
- Depth-coloured shallows and the lagoon shelter mask: ticket 54 (sets `shelter_fn` and the shader's depth texture).
- Tidal current in `current()`: ticket 39.
- Ocean upgrade (GodotOceanWaves or Swell): ticket 45.
- Wake and spray: ticket 27.

## 10. Done when

- [x] All tests in section 7 pass, including both behaviour targets.
- [x] The game shows a moving low-poly sea with no seams or swimming when the camera moves.
- [x] Nothing outside `sim/waves.gd` and `shaders/ocean.gdshader` contains wave formulas.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done in the README; squash-merged as "#02 Water: Waves API and Gerstner ocean".
