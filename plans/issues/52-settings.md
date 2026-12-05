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
- `ui/menus/settings_screen.tscn`, `settings_screen.gd`, `ui/menus/settings_rows.gd` (row widgets: option, slider, toggle, remap)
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

## 5. Behaviour

**Screen.** Opens from the main menu (Settings) and the pause menu (order 30). Tabs switched with L1/R1 (and clickable): Graphics, Display, Audio, Camera, HUD, Controls, Accessibility, Gameplay. Each row: label left, control right, a one-line description under the focused row. A confirm/changes, D-pad left/right changes options and sliders (sliders step 5%), B goes back (saving is immediate, so there is no Apply button). Mouse and keyboard work too (spec M15). The screen uses `menu_theme.tres`; minimum text 14 px (spec I27). While open from the pause menu both clocks stay paused.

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

**Controls** (section `controls`): two lists, Gamepad and Keyboard, one row per action of the ticket 10 table with its current glyph. A on a row → "Press a button…" (5 s timeout, B or Esc cancels): the next button/key becomes the binding for that action (gamepad events only in the Gamepad list, keys and mouse buttons only in the Keyboard list). If another action in an overlapping context already uses it, ask "Also used by <action>. Swap?" (A swap, B cancel). "Reset to default" per list. Stored as `controls/<device>/<action>` = an event description (`{"type":"joy_button","index":0}`, `{"type":"key","keycode":...}`); applied to `InputMap` at start and on change. The Menu button and Esc can't be unbound. The help overlay and HUD glyphs update at once.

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
- `test_remap.gd`: rebinding `reef_in` on the gamepad to Y with Y used by `furl_tap` asks to swap and swaps; Menu can't be unbound; "Reset to default" restores the ticket 10 table; rebinding persists across a restart; the help overlay shows the new glyph.
- Gamepad only: every row on every tab can be reached and changed with D-pad and A, and B leaves the screen (spec acceptance).

## 8. Quality gates

Render stills `settings_graphics` and `settings_controls` at 100% and 150% text: rubric "Menus" (readable, nothing clipped at 150%, clear focus). Performance note in the report: frame time in `tests/bench_stormy.tscn` at each preset on the Mac (the Deck numbers are checked in M6).

## 9. Out of scope

- Audio content and captions display: 26. First-person camera: 33. Systems overlay and breakdowns: 60. Steam Deck build and on-device checks: 31.

## 10. Done when

- [ ] Tests and the quality gate pass.
- [ ] In the game: switch from High to Low and see the change immediately; rebind a button and use it; restart and find everything kept.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#52 Settings screen".
