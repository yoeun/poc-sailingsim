# 10 Input map and input contexts

Milestone: M1 Core sailing · Status: see README

## 1. Goal

One input layer that every system reads: the Steam Deck mapping, the same mapping on Xbox and PlayStation controllers on the Mac (Bluetooth or USB), and a keyboard/mouse mapping. It handles taps versus holds the same way everywhere, applies dead zones, and routes each button to the right meaning for what the player is doing (sailing, a dock prompt, the chart open, a menu…), so one button can mean two things only where those situations can never happen at once. It also shows a help overlay with the active controls and pauses when a controller disconnects.

## 2. Depends on

- 01: project, autoloads (`Game`, `Clock`, `Settings`, `Events`), `en.csv`.

## 3. Files

- `autoload/input_router.gd` (autoload name `InputRouter`, registered after `Events` in `project.godot`)
- `boat/input_setup.gd` (class `InputSetup`, static `apply_defaults()` and `apply_overrides()`; called once from `Game._ready()`)
- `data/input_map.gd` (class `InputMapTable`: the one table, as data, used by setup, the help overlay, the controls screen (ticket 52) and the Deck template (ticket 31))
- `ui/help_overlay.gd`, `ui/help_overlay.tscn`
- `ui/glyphs.gd` (class `Glyphs`: pad type detection and glyph names), `ui/glyphs/` (simple vector glyph textures for Deck, Xbox, PlayStation, keyboard: draw them as small SVGs: letter or symbol in a rounded square or circle; PlayStation uses ✕ ○ □ △ in their usual colours)
- `ui/controller_lost.tscn` (a full-screen dim with "Reconnect the controller")
- `data/text/en.csv`
- `tests/test_input_router.gd`

## 4. Interfaces

```gdscript
# autoload/input_router.gd
extends Node
enum Context { SAILING, DOCK_PROMPT, MARINA_APPROACH, AUTOMATED, CHART, LEARN_ALONGSIDE, COMMAND_WHEEL, FIRST_PERSON, MENUS }
signal command(name: StringName)                         # a routed, context-aware command (list below)
signal hold_progress(name: StringName, fraction: float)  # 0..1 from 0.3 s until the hold fires (HUD progress ring)
signal context_changed(context: Context)
signal device_changed(kind: StringName)                  # &"deck", &"xbox", &"playstation", &"keyboard"
func request_context(ctx: Context, active: bool) -> void # systems turn their context on/off; the highest priority active wins
func context() -> Context
func boat_input_active() -> bool        # false in AUTOMATED, CHART, MENUS, COMMAND_WHEEL: boat controls hold their last values
func steer() -> float                   # -1..1 after dead zone
func steer_is_keyboard() -> bool
func main_trim() -> float               # R2 0..1 (W = 1)
func main_ease() -> float               # R1 0/1 (S = 1)
func jib_trim() -> float                # L2 0..1 (E = 1)
func jib_ease() -> float                # L1 0/1 (Q = 1)
func held_time(action: StringName) -> float   # seconds the action has been held (0 if not)
func look_stick() -> Vector2            # right stick after dead zone (+ mouse handled by the camera)
func chart_stick() -> Vector2           # left stick while CHART
func chart_zoom() -> float              # R2 - L2 while CHART
func last_device() -> StringName
```

```gdscript
# data/input_map.gd — one row per action
class_name InputMapTable extends RefCounted
# row: { action: StringName, label_key: String, pad: Array (JoyButton or JoyAxis entries), keys: Array (Key or mouse), hold_s: float (0 = none) }
static func rows() -> Array[Dictionary]
```

## 5. Behaviour

**Actions** (create every one in `InputSetup.apply_defaults()`; the default table never changes at runtime; remapping overrides from `user://settings.cfg` section `input` are applied after, by `apply_overrides()`):

| Action | Steam Deck / Xbox / PlayStation | Keyboard | Hold |
| --- | --- | --- | --- |
| `steer_left` / `steer_right` | Left stick X (JOY_AXIS_LEFT_X −/+) | A / D, ← / → | |
| `main_trim` / `main_ease` | R2 (JOY_AXIS_TRIGGER_RIGHT) / R1 (JOY_BUTTON_RIGHT_SHOULDER) | W / S | |
| `jib_trim` / `jib_ease` | L2 (JOY_AXIS_TRIGGER_LEFT) / L1 (JOY_BUTTON_LEFT_SHOULDER) | E / Q | |
| `jib_furl` | Y (JOY_BUTTON_Y; △ on PlayStation) | J | 0.3 s, then continues while held |
| `reef_in` | X (JOY_BUTTON_X; □) | R | 2 s (hoist the main, or drop it at reef 2) |
| `reef_out` | B (JOY_BUTTON_B; ○) | F | |
| `engine` | A (JOY_BUTTON_A; ✕) | M | 0.6 s only in the Learn alongside context |
| `throttle_up` / `throttle_down` | D-pad up / down | ↑ / ↓ | |
| `anchor` | D-pad left | N | 1 s |
| `helm_lock` | D-pad right | L | |
| `cam_left/right/up/down` | Right stick | right mouse drag, mouse wheel | |
| `cam_reset` | R3 (JOY_BUTTON_RIGHT_STICK) | C | 0.6 s (first person look at telltales, ticket 33) |
| `view` | View (JOY_BUTTON_BACK; Create/Share on PlayStation) | Tab | 0.4 s opens the chart; it stays open until B or View |
| `chart` | (hold View) | G | |
| `auto_mode` | L3 (JOY_BUTTON_LEFT_STICK) | P | |
| `pause` | Menu (JOY_BUTTON_START; Options on PlayStation) | Esc | 0.6 s opens the Systems overlay (ticket 60) |
| `help` | (pause menu → Controls) | H | |
| `chart_up` / `chart_down` | Left stick Y (JOY_AXIS_LEFT_Y −/+) | | (with `steer_left/right`, feeds `chart_stick()` while CHART) |
| `ui_accept` / `ui_cancel` | A / B | Enter / Esc | |
| `ui_tab_prev` / `ui_tab_next` | L1 / R1 | Q / E | |

Godot 4.7 reads Xbox (Series, One) and PlayStation (DualSense, DualShock 4) pads on macOS over Bluetooth and USB through its built-in SDL controller database, with positional mapping (bottom face button = A = ✕), so the same table works on all three. Keyboard and mouse work in menus too.

**Dead zones:** sticks 0.15 (radial, rescaled to 0..1 beyond it), triggers 0.05. Analogue triggers use their full travel (the trim rate scales with pressure).

**Tap and hold** (the same rule for every button):

- A button with no hold action fires on press.
- A button with a hold action fires its tap command on release if held under 0.3 s, fires its hold command when its hold time is reached, and does nothing if released in between.
- From 0.3 s the router emits `hold_progress(name, (t − 0.3) / (hold − 0.3))` so the HUD can fill a small ring on the box the action belongs to.
- Hold times: View 0.4 s, Y 0.3 s (then "roll in" continues while held), A 0.6 s (Learn alongside only), D-pad left 1 s, X 2 s, R3 0.6 s, Menu 0.6 s.
- Y is special: `furl_hold_start` fires at press + 0.3 s and `furl_hold_end` at release; ticket 05 counts the roll-in from the press.

**Contexts** (exactly one active; priority from highest: MENUS, COMMAND_WHEEL, CHART, AUTOMATED, LEARN_ALONGSIDE, MARINA_APPROACH, DOCK_PROMPT, FIRST_PERSON, SAILING). Systems call `request_context(ctx, true/false)`; this ticket only creates the mechanism and SAILING/MENUS/CHART behaviour; later tickets request their contexts.

Commands emitted, by context (anything not listed keeps its Sailing meaning):

| Context | Active when (requested by) | Commands |
| --- | --- | --- |
| SAILING | default | `engine_toggle` (A), `throttle_up`, `throttle_down`, `anchor_tap`, `anchor_hold`, `helm_lock`, `reef_in` (X tap), `main_hoist_drop` (X hold 2 s), `reef_out` (B), `furl_tap`, `furl_hold_start`, `furl_hold_end`, `view_cycle` (View tap), `chart_open` (View hold 0.4 s, G), `auto_toggle` (L3 tap), `camera_reset` (R3 tap), `pause` (Menu tap), `systems_overlay` (Menu hold), `help` (H) |
| DOCK_PROMPT | inside a dock zone below 3 kn SOG, not docking (ticket 23) | A → `dock` (no `engine_toggle` while the prompt shows) |
| MARINA_APPROACH | within 300 m of a marina gate (ticket 23) | D-pad left / right → `prev_berth` / `next_berth` (no anchoring or helm lock); D-pad up/down stay throttle |
| AUTOMATED | auto-docking, cast off, auto-anchor running (tickets 08, 23) | only B → `cancel_sequence`, D-pad left/right → `prev_berth`/`next_berth` (marinas only), camera, `chart_open`, `pause`; `boat_input_active()` false |
| CHART | chart open (ticket 21) | left stick → `chart_stick()`, triggers → `chart_zoom()`, A → `chart_select`, X → `passage`, Y → `chart_tools`, D-pad up/down → `passage_factor_up/down`, B or View → `chart_close`; boat controls hold their last values |
| LEARN_ALONGSIDE | Learn, stopped (< 0.3 kn) within 1.5 m of a dock or mooring (ticket 58) | hold A 0.6 s → `secure` (tap A still `engine_toggle`) |
| COMMAND_WHEEL | Learn, L3 held (ticket 59) | right stick picks; release L3 → `wheel_release`; face buttons and D-pad ignored (A/B only on the wheel's pages); steering and trimming stay live (ticket 59) |
| FIRST_PERSON | Learn lesson view (ticket 33) | right stick looks; R3 hold → `look_telltales` |
| MENUS | any menu or the trade screen open (tickets 50, 23) | `ui_*` only; no boat input |

`boat_input_active()` is false in AUTOMATED, CHART and MENUS (true in COMMAND_WHEEL since ticket 59); consumers then keep their last control values (rudder and sheets do not move).

**Pad type and glyphs** (`Glyphs`): from `Input.get_joy_name(device)` (case-insensitive): contains "steam deck" or "steam virtual" → `&"deck"`; "xbox" → `&"xbox"` (checked before the PlayStation words, because "Xbox Wireless Controller" contains "wireless controller"); "dualsense", "ps5", "ps4", "dualshock", "playstation" or "wireless controller" → `&"playstation"`; otherwise `&"xbox"`. The last device used (any joypad event vs any key or mouse event) is the active one; `device_changed` fires when it switches. The help overlay and every button chip on the HUD and menus use the active device's glyph set.

**Controller disconnect:** on `Input.joy_connection_changed(device, false)` for the active pad while playing: set `Clock.paused = true`, show `controller_lost.tscn` ("Reconnect the controller"; "Press any key to continue with the keyboard"). On reconnect or a key press, hide it and unpause (only if this screen paused it).

**Help overlay (H, and the pause menu's Controls page later):** a panel listing every action of the active context with its glyph for the active device, read from `InputMapTable`. Two columns, max 620 px wide, centred, dim backdrop; H or B closes it. While open: MENUS context (both clocks stop: `Clock.paused = true`).

**Text keys:** one `ACT_*` label per action (for example `ACT_MAIN_TRIM,Main trim / ease`), `MSG_RECONNECT`, `MSG_CONTINUE_KEYBOARD`, `HELP_TITLE`.

## 6. Steps

1. `InputMapTable` rows and `InputSetup.apply_defaults()`; call it from `Game._ready()`.
2. `InputRouter`: continuous getters with dead zones, tap/hold state machine, `hold_progress`, contexts and routing table.
3. `Glyphs` and the glyph textures; device detection.
4. Help overlay; controller-lost screen.
5. Tests.
6. If tickets 05–09 already have temporary input code, switch them to the router (none should, by build order).

## 7. Tests (`tests/test_input_router.gd`)

Drive the router by feeding `InputEventJoypadButton`, `InputEventJoypadMotion` and `InputEventKey` through `Input.parse_input_event` and stepping `_process` with dt 1/60.

- **Tap:** X pressed 0.2 s → one `reef_in`, no `main_hoist_drop`.
- **Hold:** X pressed 2.1 s → `main_hoist_drop` at 2.0 s ± 1 frame, nothing on release.
- **Between:** X pressed 1.0 s and released → no command; `hold_progress` went from 0 to (1.0 − 0.3) / 1.7.
- **No hold action:** B fires `reef_out` on press.
- **View:** tap → `view_cycle`; hold 0.4 s → `chart_open`.
- **Y:** hold 1.5 s → `furl_hold_start` at 0.3 s, `furl_hold_end` at 1.5 s; tap → `furl_tap`.
- **Dead zones:** stick 0.1 → `steer()` 0; stick 0.575 → 0.5; trigger 0.04 → 0.
- **Contexts:** request DOCK_PROMPT → A gives `dock`, not `engine_toggle`; also request CHART → A gives `chart_select` and `boat_input_active()` is false; release both → A gives `engine_toggle`.
- **AUTOMATED:** X, Y, A, D-pad up ignored; B → `cancel_sequence`.
- **Glyphs:** joy names "DualSense Wireless Controller" → playstation; "Xbox Wireless Controller" → xbox; "Steam Deck" → deck; "8BitDo Pro 2" → xbox.
- **Disconnect:** simulated disconnect of the active pad sets `Clock.paused` and a reconnect clears it.
- **Table:** every row of `InputMapTable` exists in `InputMap` after `apply_defaults()`, and every `label_key` exists in `en.csv`.

## 8. Quality gates

None.

## 9. Out of scope

- Remapping screen (custom key and controller rebinding with clash warnings) and hold-to-toggle accessibility setting: ticket 52. This ticket only provides `apply_overrides()`, glyph lookup through the current `InputMap` binding (never hard-coded per action), and `InputMapTable.SHARED_OK` (the default pairs that share a button on purpose: A `engine`/`secure`, A `engine`/`dock`, D-pad left `anchor`/`prev_berth`, D-pad right `helm_lock`/`next_berth`, X `reef_in`/`passage`, Y `jib_furl`/`chart_tools`, D-pad up/down throttle/`passage_factor_up/down`). Steam Input template for the Deck: ticket 31. The HUD progress ring: ticket 11. Systems overlay: ticket 60. Command wheel: ticket 59.

## 10. Done when

- [x] All tests pass.
- [x] In the game, keyboard and a connected pad both drive the existing systems through the router.
- [ ] Manual check for Yoeun (write the result at the end of this ticket, do not block on it): an Xbox and a PS5 controller paired over Bluetooth on the Mac both steer and trim, and the help overlay shows the matching glyphs.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#10 Input map and input contexts".

## Build notes

- Added the `chart_up` / `chart_down` rows (left stick Y) so `chart_stick()` reads a radial dead zone through the InputMap like every other stick; the spec table had no action for the left stick's Y axis.
- Pad detection checks "xbox" before the PlayStation words: the spec list made "Xbox Wireless Controller" match "wireless controller", contradicting its own test.
- Extra text keys: `ACT_CHART_PAN`, `ACT_CHART_ZOOM`, and `CMD_*` labels for commands that differ from the Sailing meaning (the help overlay uses them in DOCK_PROMPT, MARINA_APPROACH, AUTOMATED, CHART).
- Labels are shared where the spec's example does (`ACT_MAIN_TRIM` for `main_trim`/`main_ease`, `ACT_STEER`, `ACT_THROTTLE`, `ACT_CAMERA`, `ACT_JIB_TRIM`, `ACT_UI_TABS`); the help overlay merges rows by label.
- Routing lives in `InputRouter.SAILING_ROUTES` / `CONTEXT_ROUTES`; `InputRouter.route(ctx, action)` is public (help overlay, ticket 52). Hold times come from `InputMapTable` and only apply when the context has a hold command for that button (A holds only in LEARN_ALONGSIDE, R3 only in FIRST_PERSON); otherwise the tap fires on press.
- COMMAND_WHEEL: releasing L3 while that context is active emits `wheel_release`; ticket 59 decides how L3 enters it.
- A context change drops pending presses (a running hold emits its `end` command, e.g. `furl_hold_end`). `hold_progress` sends 1.0 when the hold fires and 0.0 when a started hold is abandoned.
- `InputRouter.show_help()` / `hide_help()` open and close the overlay (pause menu, ticket 50); it requests MENUS and pauses the Clock only if it was not already. `InputRouter.reset()` clears contexts and button state.
- Overrides: `user://settings.cfg` section `input`, key = action name, value = Array of InputEvent.
- CameraRig no longer creates its own actions; it reads `InputRouter.look_stick()` and listens for `view_cycle` and `camera_reset` commands. Mouse orbit and wheel stay in the rig.

Manual check (Xbox and PS5 controllers over Bluetooth): pending: not done by the builder (no controllers attached); left unticked for Yoeun.
