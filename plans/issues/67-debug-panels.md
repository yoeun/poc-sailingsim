# 67 Debug panels F3, F4, F5 and debug menus

Milestone: M1 Core sailing · Status: see README

## 1. Goal

Yoeun expects to tune time, physics and handling a lot. In debug builds, three panels make that fast: F3 shows performance and live boat state, F4 edits the time settings live, F5 edits every physics and handling constant live; both editors can save their values back to the `.tres` files. A debug menu (F2) opens test scenes such as the triangle course, and the pause menu gets debug Weather and Time of day pages. None of this exists in release builds.

## 2. Depends on

- 01: `TimeConfig`, `Clock`, `Settings`.
- 04: `BoatConfig` and the boat. Also edits `WaterConfig` (02), `WindConfig` (03), `MotorConfig` (06), `AnchorConfig` (07), `AutoConfig` (08) when they exist.
- 12 (if done): the triangle scene for the F2 menu. 50 (if done): pause menu registry for the debug pages.

## 3. Files

- `ui/debug/debug_root.tscn`, `ui/debug/debug_root.gd` (CanvasLayer layer 50; created by `world.gd` only when `OS.is_debug_build()`)
- `ui/debug/perf_panel.gd` (F3)
- `ui/debug/resource_editor.gd` (generic editor for any Resource: one row per exported property)
- `ui/debug/time_panel.gd` (F4), `ui/debug/physics_panel.gd` (F5, tabs: Boat, Water, Wind, Motor, Anchor, Auto)
- `ui/debug/debug_menu.gd` (F2)
- `ui/debug/weather_page.gd`, `ui/debug/time_page.gd` (pause menu debug pages)
- `tests/test_resource_editor.gd`

## 4. Interfaces

```gdscript
class_name ResourceEditor extends VBoxContainer
signal changed(property: StringName, value: Variant)
func edit(res: Resource, title: String) -> void   # builds rows for float, int, bool, Array[float]/PackedFloat32Array/PackedVector2Array (as text "a, b, c" / "x:y, …"), StringName
func save_back() -> Error                         # ResourceSaver.save(res, res.resource_path)
func revert() -> void                             # reload from disk, re-apply to the live object
```

## 5. Behaviour

- **Debug only.** Everything here is created only when `OS.is_debug_build()`; the export presets (ticket 31) exclude `ui/debug/` from release builds.
- **F3 performance overlay** (top-left under the mode chip, small monospace 12 px on a dark panel, toggled by F3): FPS, frame time (ms, 1 s average and max), `sim_step` time (ms, measured around `world.sim_step`), physics sub-steps per frame, draw calls (`RenderingServer.get_rendering_info`), memory (static MB); then boat state: SOG/STW kn, heading, COG, TWS/TWA, AWS/AWA, heel, leeway, rudder, sheets, AoAs, reef, furl, main state, engine, anchor, autopilot status; `Clock` day, time of day, `sim_time`, `game_time`, `day_rate`.
- **F4 time panel** (right side, 360 px wide, scrollable): a `ResourceEditor` on `Clock.config` (the live `TimeConfig`). Changing `cruise_day_rate` calls `Clock.set_mode(Game.mode)` so it applies at once. Buttons: "Save to time_config.tres", "Revert". Under them: "Jump to" buttons 06:00, 09:00, 12:00, 17:30, 21:00 (set `game_time` to that time today, or tomorrow if past).
- **F5 physics panel** (right side, 400 px wide, tabs Boat / Water / Wind / Motor / Anchor / Auto): a `ResourceEditor` per config, editing the live resource instances the systems hold (all systems must read their config each step, not copy values at startup; fix any that copy). Each tab has Save and Revert. Changing a value takes effect on the next physics step.
- Editing panels take input focus: while F4 or F5 is open with a field focused, the InputRouter context is MENUS (no boat input); the clocks keep running.
- **T key** (debug): jump to the next of 06:00, 09:00, 12:00, 17:30, 21:00 (kept from the proof of concept).
- **F2 debug menu** (centred list): "Triangle course" (12 kn) and its 6/18/23 kn variants (change scene to `tests/triangle.tscn` with the condition), "Reload world", "Toggle auto-sail destination 1 nm upwind", "Set seabed: 6 m sand everywhere" (`Seabed.depth_override`, for anchoring tests), "Clear seabed override". Later tickets add scenes here (`DebugMenu.register(label, callable)`).
- **Pause menu debug pages** (registered in the pause menu at orders 90 and 95 when ticket 50 is done): Weather: until ticket 13, sliders for wind speed (0–80 kn), direction (0–359°) and gustiness (0–1.5) calling `Wind.main.set_target`; ticket 13 replaces it with the six kinds. Time of day: a slider 0–24 h and the jump buttons.

## 6. Steps

1. `ResourceEditor` with tests.
2. Debug root, F3, F4, F5; make sure every system reads its config live.
3. F2 menu, T key, pause menu pages.

## 7. Tests (`tests/test_resource_editor.gd`)

- Editing a float row on a test Resource changes the live value and emits `changed`.
- `PackedVector2Array` round trip through its text form.
- `save_back()` to a temp copy (`user://test_cfg.tres`) and reload gives the edited values; `revert()` restores the file's values.
- Changing `TimeConfig.cruise_day_rate` to 24 in the editor makes 60 s of `Clock.advance` move `game_time` 1440 s (restore after).

## 8. Quality gates

None.

## 9. Out of scope

- The quality loop itself (68). Weather kinds (13). Release build exclusion settings (31).

## 10. Done when

- [ ] Tests pass; F2, F3, F4, F5 and T work in a debug run; live edits change the boat's behaviour immediately; Save writes the `.tres`.
- [ ] Nothing from `ui/debug/` is instanced when `OS.is_debug_build()` is false (check by forcing the flag in a test).
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#67 Debug panels F3, F4, F5 and debug menus".
