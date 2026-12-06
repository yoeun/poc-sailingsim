# 27 Wake, bow wave, spray and boat details

Milestone: M5 Feel and wildlife · Status: see README

## 1. Goal

The boat leaves a wake that grows with speed and fades behind it, pushes a white bow wave when moving well, and throws spray over the bow when it slams into waves or heels hard in a seaway. Small moving details make it feel alive: the wheel turns with the rudder, the Windex and flag show the wind, telltales stream, the furler drum turns, reef lines and the anchor chain show. All of it scales with the Steam Deck budget.

## 2. Depends on

- 04 (STW, `pos`, `psi`, heel, `vis_height`, `vis_pitch`, rudder angle), 02 (`Waves.height`, `Waves.velocity`, `sea_scale`), 03 (apparent wind for spray drift), 05 (furl, reef state, sail meshes, telltale positions), 07 (anchor state, rode), 52 (graphics preset for particle counts).

## 3. Files

- `boat/fx/wake_trail.gd` (+ `shaders/wake.gdshader`)
- `boat/fx/bow_wave.gd`
- `boat/fx/spray.gd` (GPUParticles3D)
- `boat/details/wheel.gd`, `flag.gd` (+ `shaders/flag.gdshader`), `telltales.gd` (telltale state rules; `boat/sail_rig.gd` draws them)
- Already built by earlier tickets and not duplicated: the Windex, furler drum, reef bundles, reef points and cringles are drawn by `boat/sail_rig.gd` (05); the anchor rode from the bow roller and the anchor buoy by `boat/anchor_visual.gd` (07). (Ticket fix: the original list asked for `windex.gd`, `furler_drum.gd`, `reef_lines.gd` and `anchor_chain.gd`, written before 05 and 07 built them.)
- `tests/test_wake_spray.gd`

## 4. Interfaces

```gdscript
class_name WakeTrail extends MeshInstance3D
const SEGMENTS := 60
func width_at_speed(stw_mps: float) -> float     # tests
```

## 5. Behaviour

- **Wake** (spec section 23): a 60-segment ribbon mesh from the transom. A new segment point every 0.33 s (so 20 s of history), placed on the water at the transom (y = `Waves.height` + 0.03 m, updated every frame for every point so the trail rides the waves). Width at each point = 1.2 m + 0.35 m per m/s of STW when that point was laid, spreading 0.15 m/s with age. Foam alpha = clamp(STW / 3 m/s, 0, 1) × (1 − age / 20 s)². The shader: white foam with noise breakup (scrolling noise texture, flat-shaded low-poly look), additive-free (alpha blend), no shadows. Below 0.3 m/s no new points are laid.
- **Bow wave** (above 3 kn): two particle strips (or two thin animated meshes) forming a V from the bow, each 3–8 m long scaling with STW from 3 to 7 kn, white crest with foam bits; height 0.1–0.4 m.
- **Spray** (spec section 23): a burst of GPUParticles3D at the bow when the bow's vertical speed relative to the water surface exceeds 1.5 m/s (ticket 73 lowered it to 1.2 m/s: at 1.5 a 20 kn beat in a 1.8 m sea gave about 2 bursts in 30 s) (compute from `vis_height`/`vis_pitch` and `Waves.velocity` at the bow), or while heel > 25° with significant wave height over 1 m. 40–120 particles per burst (preset), white-blue, 0.6–1.2 s life, emitted upward and forward, then carried aft by the apparent wind (particle velocity + AW vector × 0.6), gravity 9.8. On High a soft splash decal on the deck is not used (keep it simple).
- **Prop wash** and exhaust: already in 06 (section 7); not here.
- **Details** (spec section 23 and the requirements): the wheel turns with the rudder × 3; the Windex at the masthead points into the apparent wind; a small courtesy flag on the backstay streams with the apparent wind (cloth via vertex shader, waving faster with AWS); telltales (spec M2: 3 pairs on the jib luff at 25/50/75% height and 2 on the main leech at battens 2 and 3 of 4) stream aft when the sail is trimmed right, flick up and around when luffing or stalled (read 05's AoA per sail: stream when AoA 8–18°, windward pair lifts below 6°, leeward pair stalls above 22°); the furler drum turns when the jib rolls; reef lines and cringles visible at reef 1 and 2 (slab reef bundles along the boom); the anchor chain hangs from the bow roller to the water while the anchor is down, and an anchor buoy floats over the anchor.
- **Budgets:** wake + bow wave + spray ≤ 0.8 ms GPU on the Deck preset; spray particle counts Low 40 / Medium 80 / High 120 / Deck 60.

## 6. Steps

1. Wake ribbon and shader. 2. Bow wave. 3. Spray. 4. Details. 5. Tests; quality scenario.

## 7. Tests

- `test_wake_spray.gd`: `width_at_speed(0)` 1.2 m, at 3 m/s 2.25 m; after 20 s of sailing at 6 kn the trail has 60 points and its oldest alpha is under 0.05; stopping leaves no new points; a forced bow vertical speed of 2 m/s triggers one spray burst, 1.0 m/s none; telltale state: AoA 12° → streaming, 3° → windward lifted, 25° → leeward stalled.

## 8. Quality gates

`tools/quality.sh` arrives with ticket 68 (not a dependency of this ticket); until then skip workflow step 6. Ticket 68 adds the scenario and runs this gate on 27:

Render scenario `wake_spray` (new): flat calm at 6 kn (stills `wake_side`, `wake_top`), 20 kn wind with Hs ~1.5 m on a beat (`spray_bow` clip 10 s, still `spray_side`), and a night still. Rubric "Wake and spray" (spec acceptance: wake length and spray visibly scale with speed and sea state; foam reads as foam, low-poly style, no hard edges popping) and "Boat details" (wheel, Windex, telltales and flag behave plausibly in the clip).

## 9. Out of scope

- Navigation lights: 30. Sail cloth simulation: none (05's sails stay rigid low-poly shapes).

## 10. Done when

- [x] Tests pass. (Quality gate: run by ticket 68, see section 8.)
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#27 Wake, bow wave, spray and boat details".
