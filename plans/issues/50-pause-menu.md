# 50 Pause menu

Milestone: M1 Core sailing · Status: see README

## 1. Goal

Menu (Esc) pauses the game and opens a gamepad-first menu: resume, auto-sail switches, controls help, and quit. Other tickets add their own items (save, load, settings, skip time, call for a tow, debug weather and time) through a small registry, so the menu grows without this ticket knowing about them. The game also pauses itself when the window loses focus, so suspending the Steam Deck is safe.

## 2. Depends on

- 10: `InputRouter` (`pause` command on a Menu tap, MENUS context, glyphs), help overlay.
- 01: `Clock.paused`, `Settings`, `Game.mode`, `en.csv`.
- 08 (if done): `Autopilot` switches. If 08 is not done, skip the Auto-sail page until it is (the registry makes this a one-line addition).

## 3. Files

- `ui/menus/pause_menu.tscn`, `ui/menus/pause_menu.gd` (class `PauseMenu`)
- `ui/menus/menu_list.gd` (reusable vertical list of buttons and toggles with focus neighbours; ticket 51 and 52 reuse it)
- `ui/menus/auto_sail_page.gd`
- `ui/theme.tres` (menu styles, if ticket 11 created the theme; else create it)
- `data/text/en.csv`
- `tests/test_pause_menu.gd`

## 4. Interfaces

```gdscript
class_name PauseMenu extends CanvasLayer
signal opened()
signal closed()
static func register_item(id: StringName, label_key: String, order: int, action: Callable, enabled: Callable = Callable(), visible: Callable = Callable(), disabled_reason: Callable = Callable()) -> void
# enabled/visible/disabled_reason are evaluated each time the menu opens; disabled items show greyed with the reason under them
func open() -> void
func close() -> void
func is_open() -> bool
```

## 5. Behaviour

- **Opening:** the `pause` command (Menu tap, Esc) opens it; while open: `Clock.paused = true`, InputRouter context MENUS (no boat input), the 3D scene stays visible behind a dim (rgba(0, 0, 0, 0.45)) and a centred panel 420 px wide (theme panel style). Menu / Esc / B on the top page closes it and restores `Clock.paused` to what it was before opening.
- **Focus loss:** on `NOTIFICATION_APPLICATION_FOCUS_OUT` (window loses focus, Deck suspend), open the pause menu if not already open (only during play, not in the main menu).
- **Items in Cruise** (order numbers leave gaps for later tickets):

| Order | Item | Added by | Notes |
| --- | --- | --- | --- |
| 10 | Resume | 50 | |
| 20 | Save | 25 | greyed with a reason when saving isn't allowed |
| 30 | Load | 53 | |
| 40 | Settings | 52 | |
| 50 | Skip time | 14 | only docked or anchored |
| 60 | Auto-sail | 50 | opens the Auto-sail page |
| 70 | Controls | 50 | the help overlay (ticket 10) for the active device; once ticket 52 exists, opens Settings > Controls (rebinding) directly, with the help overlay one button away |
| 80 | Call for a tow | 56 | |
| 90 | Weather (debug) | 67 | debug builds only |
| 95 | Time of day (debug) | 67 | debug builds only |
| 99 | Quit to main menu | 50 | until ticket 51 exists, "Quit game" (`get_tree().quit()`); confirm dialog "Quit? Unsaved progress is lost." with Yes / No, No focused |

- **Learn mode items** (when `Game.mode == &"learn"`; ticket 57 fills the actions): Resume, Retry, Brief, Settings, Controls, Quit lesson. No save, tow, skip time or auto-sail.
- **Auto-sail page** (Cruise only): toggles "Auto-sail" (all three assists together, same as L3), "Auto helm", "Auto trim", "Auto reef" (reefing, furling, hoisting), "Auto-anchor". Each reads and writes the `Autopilot` fields. Also a line showing hand tasks ("Main and jib: you") with a "Give all back" button (clears `hand_tasks`).
- **Navigation:** gamepad only works everywhere: focus neighbours set on every control (top and bottom wrap), A confirms, B goes back a page (or closes on the top page), L1/R1 switch tabs where a page has tabs. Mouse hover focuses, click confirms; keyboard arrows move, Enter confirms, Esc goes back. Button glyph hints at the bottom of the panel: "A Select · B Back" (glyphs for the active device).
- **Text:** all labels through `tr()`: `PAUSE_TITLE`, `PAUSE_RESUME`, `PAUSE_AUTOSAIL`, `PAUSE_CONTROLS`, `PAUSE_QUIT_MAIN`, `PAUSE_QUIT_GAME`, `PAUSE_QUIT_CONFIRM`, `AUTO_ALL`, `AUTO_HELM`, `AUTO_TRIM`, `AUTO_REEF`, `AUTO_ANCHOR`, `AUTO_GIVE_BACK`, `UI_YES`, `UI_NO`, `HINT_SELECT_BACK`.

## 6. Steps

1. `menu_list.gd` (buttons, toggles, greyed rows with a reason, focus wiring).
2. `PauseMenu` with the registry and the built-in items; open/close and clock pause; focus loss.
3. Auto-sail page.
4. Tests.

## 7. Tests (`tests/test_pause_menu.gd`)

- Opening sets `Clock.paused` and context MENUS; closing restores both; if `Clock.paused` was already true before opening, it stays true after closing.
- 60 s of `sim_step` while open moves neither clock.
- `register_item` with order 25 appears between Resume and Settings; an `enabled` Callable returning false shows the item greyed with its reason and A does nothing.
- Every visible control has focus neighbours (no dead ends): walking down from the first item reaches every item and wraps.
- Auto-sail page: toggling "Auto trim" off sets `assist_trim = false` and leaves the others.
- Learn mode: the item list is exactly Resume, Retry, Brief, Settings, Controls, Quit lesson.
- Focus-out notification opens the menu.

## 8. Quality gates

None.

## 9. Out of scope

- Save, Load, Settings, Skip time, Call for a tow, debug Weather and Time of day: their own tickets register them. Main menu: ticket 51. Systems overlay on a Menu hold: ticket 60.

## 10. Done when

- [x] Tests pass; the menu works with gamepad alone, and with mouse and keyboard.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#50 Pause menu".
