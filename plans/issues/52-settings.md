# 52 Settings screen

Milestone: M4 Cargo loop · Status: see README

## 1. Goal

One settings screen, reachable from the main menu and the pause menu, that works with the gamepad alone, applies every change immediately (no restart) and remembers it. It covers graphics presets tuned for the Steam Deck, frame rate, display, audio, camera, HUD, control remapping, accessibility and a few gameplay switches.

## 2. Depends on

- 01: `Settings` autoload (`get_value`, `set_value`, `user://settings.cfg`; a corrupt file is replaced by defaults).
- 50: `PauseMenu.register_item`. 51: `menu_theme.tres`, main menu.
- 10: `InputMapTable` (actions, default gamepad and keyboard events, contexts), glyphs.
- Readers of settings (each listens to `Settings.changed`): 02 water grid, 15 clouds, 16 rain, 09/33 camera, 11 HUD, 20 shallow alarm, 26 audio, 60 breakdowns, 66 reduced flashes, 51 hints, 08 auto mode allowed.

## 3. Files

- `autoload/settings.gd`: add `signal changed(section: String, key: String, value: Variant)`, `const DEFAULTS: Dictionary`, `func apply_preset(name: StringName)`, `func reset_section(section)`
- `ui/menus/settings_screen.tscn`, `settings_screen.gd`, `ui/menus/settings_rows.gd` (row widgets: option, slider, toggle, remap), `ui/menus/remap.gd` (class `Remap`: binding storage, clash check)
- `world/graphics_applier.gd` (class `GraphicsApplier`, Node in World and in the main menu: applies graphics and display settings live)
- `default_bus_layout.tres` (buses Master, Music, Ambience, Boat, UI, Alarms; created here if ticket 26 hasn't)
- `tests/test_settings.gd`, `tests/test_remap.gd`

## 4. Interfaces

```gdscript
# autoload/settings.gd additions
signal changed(section: String, key: String, value: Variant)
const DEFAULTS := { "graphics": {...}, "display": {...}, "audio": {...}, "camera": {...}, "hud": {...}, "controls": {}, "accessibility": {...}, "gameplay": {...} }  # values below
func apply_preset(name: StringName) -> void      # &"low", &"medium", &"high", &"deck": writes the graphics keys
func get_or_default(section: String, key: String) -> Variant   # DEFAULTS when missing
func reset_section(section: String) -> void
```

**Audio hooks (ticket 26, built):** bus faders (`AudioServer.set_bus_volume_db`) are free for these settings: the mix ducking lives in an `AudioEffectAmplify` ("MixGain", effect 0) on Music, Ambience and Boat, owned by `AudioDirector`. Captions: `Cues.set_caption_enabled(on)` (Cues reads `accessibility/captions`, default true, at start).

## 5. Behaviour

**Screen.** Opens from the main menu (Settings) and the pause menu (order 40, ticket 50's table; 30 is Load). Tabs switched with L1/R1 (and clickable): Graphics, Display, Audio, Camera, HUD, Controls, Accessibility, Gameplay. Each row: label left, control right, a one-line description under the focused row. A confirm/changes, D-pad left/right changes options and sliders (sliders step 5%), B goes back (saving is immediate, so there is no Apply button). Mouse and keyboard work too (spec M15). The screen uses `menu_theme.tres`; minimum text 14 px (spec I27). While open from the pause menu both clocks stay paused.

**Every change is applied at once and saved** (`Settings.set_value` saves immediately and emits `changed`).

**Graphics** (section `graphics`; spec section 20):

| Key | Low | Medium | High | Steam Deck |
| --- | --- | --- | --- | --- |
| `render_scale` (FSR 1.0 when < 1) | 0.75 | 0.85 | 1.0 | 0.85 |
| `msaa` | off | 2x | 4x | off |
| `shadow_size` (0 = off) | 0 | 512 | 2048 | 1024 |
| `ocean_grid` | 100 | 150 | 200 | 150 |
| `clouds` | 20 | 30 | 40 | 30 |
| `rain_drops` | 2000 | 4000 | 6000 | 3000 |
| `ssao` | off | off | on | off |

Row "Preset" (Low / Medium / High / Steam Deck / Custom): picking one writes all keys; changing any key sets the preset to Custom. Default: Steam Deck on the Deck (picked on first launch by 51), High on the Mac. `GraphicsApplier` applies: viewport `scaling_3d_mode` FSR and `scaling_3d_scale`, `msaa_3d`, `RenderingServer.directional_shadow_atlas_set_size` and the sun's `shadow_enabled`, `Environment.ssao_enabled`; ocean, clouds and rain apply through their own tickets' listeners (`changed`). Change takes effect without a restart (spec acceptance).

**Frame rate and display** (section `display`): frame cap 30 / 40 / 60 / Unlimited (`Engine.max_fps` 30/40/60/0; default 40 on the Deck, 60 on the Mac; spec I24); V-sync on (fixed). Mac only (hidden on the Deck): window mode Windowed / Fullscreen / Borderless; resolution 1280 × 800, 1600 × 1000, 1920 × 1200, 2560 × 1600 (windowed only).

**Audio** (section `audio`): Master, Music, Effects, Ambience, 0–100 (defaults 80, 60, 80, 70); `linear_to_db(v / 100)` on buses Master, Music, Boat + UI (Effects), Ambience; Alarms follow Master only (spec I33 buses). Captions toggle is under Accessibility.

**Camera** (section `camera`): sensitivity 0.5–2.0 (default 1.0, multiplies orbit and tilt speed), invert X, invert Y (off), first-person roll 0–100% (default 50%; spec I27; ticket 33 reads it).

**HUD** (section `hud`): depth chart, wind rose, compass tape, event messages (on/off each, default on); trim bands (default on; applies in Cruise only, spec I16); text size 100 / 125 / 150% (ticket 11 handles 125/150, merging the Reef box into the Main box so the right column fits 800 px).

**Controls** (section `controls`; custom key and controller rebinding, Yoeun 2026-12-05):
- Two lists, Gamepad and Keyboard & mouse, switched with L1/R1. One row per action of ticket 10's `InputMapTable.rows()` (rows are generated from that table, so actions added by later tickets, such as the command wheel, Systems overlay and horn keys, appear by themselves), grouped by context (Sailing, Chart, Docking and marina, Learn, Menus) with the action's name, its tap/hold note ("hold 2 s") and the current binding's glyph for the active pad type (Deck, Xbox or PlayStation glyphs follow the rebound button).
- A on a row → "Press a button…" (5 s timeout, B or Esc cancels; B can itself be bound by pressing it twice): the next button, trigger or D-pad direction (Gamepad list) or key or mouse button (Keyboard list) becomes the binding. Hold times stay with the action, not the button. The analogue sticks are not rebindable (left stick steers, right stick camera/look); their keyboard equivalents are.
- **Clash check:** two actions clash when they share an input and can both fire in the same context (ticket 10's context table; an action listed for a context, or a Sailing action not overridden there). Pairs that share a button by design, one as a tap and one as a hold or in contexts that never overlap (for example A `engine` tap / A `secure` hold in Learn alongside; D-pad left `anchor` / `prev_berth`; X `reef_in` / X `passage` in the chart), are listed in `InputMapTable.SHARED_OK` and never warn while both keep their default pairing. On a clash: "Also used by Tack the jib (Sailing). Swap?" (A swap the two bindings, X keep both anyway with the row marked by an amber ⚠ and the text "Clash", B cancel). The screen header shows "2 clashes" while any remain.
- "Reset to default" per list, and per row (Y). The Menu button and Esc can't be unbound; `ui_accept`/`ui_cancel` follow A/B only if the player rebinds them in the Menus group.
- Stored in `user://settings.cfg` as `controls/<pad|keys>/<action>` = an event description (`{"type":"joy_button","index":0}`, `{"type":"joy_axis","axis":5,"sign":1}`, `{"type":"key","keycode":...}`, `{"type":"mouse_button","index":1}`); applied to `InputMap` by ticket 10's `apply_overrides()` at start and on every change. The help overlay, HUD chips, hints and menu footers use the bound input at once (through `Glyphs`).
- Reachable from Settings > Controls, the main menu's Settings, and the pause menu's "Controls" item (ticket 50), which opens this tab directly with a "Button map" toggle (X) that shows the help overlay picture of the pad with the current bindings.

**Accessibility** (section `accessibility`; spec section 20 and I27):
- Colour-blind marks (off): red marks show a "R" letter and a triangle top, green a "G" and a square top on the 3D marks and the chart; HUD port/starboard indicators show "P"/"S".
- Reduced camera shake (off): shake amplitude × 0.2.
- Hold to toggle (off): every hold action (View 0.4 s, Y 0.3 s, A 0.6 s, D-pad left 1 s, X 2 s, R3 0.6 s) is done instead by a double tap within 0.4 s; ticket 10's tap/hold machine reads this flag.
- Captions (on): text captions for alarms, horn, thunder and sail flogging (ticket 26 shows them).
- Reduced flashes (off): lights and lightning fade instead of flashing (66, 16 read it).
- Trim band and heel colours always also carry a number or pattern (no setting).

**Gameplay** (section `gameplay`): shallow alarm depth 1–10 m (default 3.0, ticket 20); auto mode allowed (on: when off, Cruise starts with auto-sail off and its toggle is hidden; docking stays automatic); tutorial hints (on) and "Show hints again" (51's `reset_all()`); random breakdowns Off / Rare (default Off; ticket 60 reads it).

**Not settings in v1:** language (English only, spec I32), units (knots and metres everywhere, spec I26; the section 20 units row is superseded).

## 6. Steps

1. `Settings` additions (defaults, `changed`, presets).
2. Screen frame, tabs, row widgets, navigation.
3. `GraphicsApplier`; display and audio; camera and HUD keys wired to their readers.
4. Controls remapping.
5. Accessibility and gameplay keys; pause and main menu entries.
6. Tests; quality still.

## 7. Tests

- `test_settings.gd`: change every setting to a non-default value, free and recreate `Settings` (simulated restart from the file): all kept (spec I29); a corrupt `settings.cfg` → defaults; `apply_preset(&"deck")` writes the Deck column; changing MSAA sets the preset to Custom; changing the preset updates the viewport's scale and MSAA in the same frame (spec acceptance: no restart); `changed` fires once per change.
- `test_remap.gd`: rebinding `reef_in` on the gamepad to Y with Y used by `furl_tap` asks to swap and swaps; choosing "keep both" marks both rows ⚠ and the header counts 1 clash; binding `helm_lock` to a key used only in the Menus context (Enter) gives no warning, and a Chart-only button given to a Menus-only action gives none (as written, `reef_in` to a Chart-only button would overlap, since `reef_in` is Passage in the chart); default `SHARED_OK` pairs never warn; Menu can't be unbound; per-row and per-list "Reset to default" restore the ticket 10 table; a rebound key and a rebound trigger both drive the action in play; rebinding persists across a restart; the help overlay, a HUD chip and a hint show the new glyph; a hold action rebound to another button keeps its hold time; actions added after this ticket (a fake row appended to the table in the test) appear in the list.
- Gamepad only: every row on every tab can be reached and changed with D-pad and A, and B leaves the screen (spec acceptance).

## 8. Quality gates

Render stills `settings_graphics` and `settings_controls` at 100% and 150% text: rubric "Menus" (readable, nothing clipped at 150%, clear focus). Performance note in the report: frame time in `tests/bench_stormy.tscn` at each preset on the Mac (the Deck numbers are checked in M6).

## 9. Out of scope

- Audio content and captions display: 26. First-person camera: 33. Systems overlay and breakdowns: 60. Steam Deck build and on-device checks: 31.

## 10. Done when

- [x] Tests and the quality gate pass.
- [x] In the game: switch from High to Low and see the change immediately; rebind a button and use it; restart and find everything kept.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#52 Settings screen".

## Notes from the build (2026-12-08)

- **Quality:** one scenario `settings_screen` renders `settings_graphics`, `settings_controls` and both at 150% text (`*_150`); judge Menus 4, passed. No baseline yet (first run); nothing needs `--accept`. The main_menu judge notes now say Settings is enabled (its baseline still shows the greyed item).
- **Performance note** (`tests/bench_stormy.tscn` does not exist; measured with `tools/perf_probe.tscn -- --kind=stormy --preset=P` on the Mac at 1280 x 800, no frame cap): High 7.5 ms avg / 16.4 ms p95, Medium 6.9 / 10.3, Low 7.5 / 16.8, Steam Deck 7.5 / 16.9. The Mac is not GPU bound at this size, so the presets barely differ here; the Deck numbers are ticket 32's. `perf_probe --preset` now applies the whole preset in a scratch settings file.
- **Deviations:** the Controls tab's two lists are switched by L1 / R1 as two pages of the tab cycle (Graphics … HUD, Controls: Gamepad, Controls: Keyboard & mouse, Accessibility …), so L1 / R1 also leave the tab. Reset a row: Y or Backspace / Delete; Button map: X or H. `hud/shallow_alarm_m` stays in the `hud` section (ticket 20 reads it) though its row is on the Gameplay tab. `camera/first_person_roll` is stored as 0..1 (the row shows percent). Rebinding is stored as `controls/pad/<action>` and `controls/keys/<action>`; ticket 10's old `input` section is no longer read.
- **Defaults:** the first launch now stores the High preset on the Mac (Steam Deck preset and a 40 fps cap on a Deck), so every reader sees an explicit preset. Readers that only knew the preset name (nav lights, spray, fish) still read `graphics/preset`; with no stored preset they keep their old fallbacks.
- **For 53 (save slots):** settings are separate from saves (`user://settings.cfg`); `Settings.path` can point elsewhere and `Settings.load_file()` re-reads it. A corrupt file is replaced by defaults (tested in `test_settings.gd`).
- **For 32 (Deck performance):** the knobs are `Settings.PRESET_VALUES[&"deck"]` (render scale, MSAA, shadow size, ocean grid, clouds, rain drops, SSAO); `GraphicsApplier` applies them live; the High preset turns SSAO on and sets the shadow atlas to 2048 (the project default was 4096, no SSAO).
- **For 57 (Learn) and later tickets:** the pause menu's Settings (order 40) and Controls items open the screen; new actions in `InputMapTable.rows()` appear in the Controls lists by themselves; a row may carry `"group"` (`&"sailing"`, `&"chart"`, `&"docking"`, `&"learn"`, `&"menus"`) and `"contexts"` (for actions InputRouter does not route). Hint texts use `{action}` tokens (`Hints.fill_text`) so they follow rebinding. `PlayerBoat.auto_allowed()` reads Gameplay > Auto mode allowed.
- **Also fixed:** `Seabed._base_depth_below_lat` now returns open-sea depth when the region's depth map was cleared while a seabed mesh thread still reads it (a flaky "index -1" script error in `test_fps_counter` seen during this build's check). The pause menu's Controls item now opens Settings > Controls (ticket 50's note); `test_glyphs` and `test_pause_menu` follow that.
