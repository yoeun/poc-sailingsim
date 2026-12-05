# 11 HUD frame and core boxes

Milestone: M1 Core sailing · Status: see README

## 1. Goal

The player reads the boat at a glance without the centre of the screen ever being covered: speed and heel on the left, the three sail boxes (Main, Reef, Jib) and a wind rose on the right, a compass tape on top, a mode chip, event messages, and the engine pill at the bottom centre. This ticket builds the HUD frame (two bottom columns and the top strip) and these core boxes. Later tickets add their own panels into slots this frame provides.

**Look:** match `plans/issues/ref/hud_v3_sailing.png` (sailing) and `plans/issues/ref/hud_v3_motoring.png` (engine running, sails down). These are the approved mockups (board "BoatUp3" and "BoatUp3Motor" on the HUD canvas). The objective pill, clock and weather pills, gust pill and the round depth chart in those images belong to later tickets: leave their slots empty.

## 2. Depends on

- 04: `BoatPhysics` outputs (`sog`, `stw`, `heel`, `tws`, `twa`, `aws`, `awa`, `main_aoa`, `jib_aoa`, luff/stall flags, `main_sheet`, `jib_sheet`, `jib_furl`, `heading`, `cog`, `vmg_to()`).
- 05: `BoatControls` (`main_state`, `reef`, `main_hoist`, `main_state_changed`).
- 06: `Motor` (`state`, `step_index`, `throttle`, `rpm()`, `fuel_l`, signals).
- 07: `Anchor` (state, `rode_out`, `scope()`, `dragging`, `depth_at_anchor()`), for the anchor panel.
- 08: `Autopilot` (`enabled`, `status_text`, `hand_tasks`, `destination`).
- 10: `InputRouter.hold_progress`, `device_changed`, `Glyphs` for button chips.
- If tickets 06 or 07 already built the engine pill or the anchor panel, move them into this frame's slots; otherwise build them here.

## 3. Files

- `ui/theme.tres`, `ui/fonts/` (Barlow Regular/Medium/SemiBold/Bold and Barlow Semi Condensed Medium/SemiBold/Bold, OFL; add to `CREDITS.md`)
- `ui/hud/hud.tscn`, `ui/hud/hud.gd` (CanvasLayer; the frame and slots)
- `ui/hud/speed_box.gd`, `heel_box.gd`, `sail_dial_box.gd` (Main, Reef, Jib share it), `wind_rose.gd`, `compass_tape.gd`, `mode_chip.gd`, `event_bar.gd`, `engine_pill.gd`, `anchor_panel.gd`, `hold_ring.gd`
- `ui/hud/hud_style.gd` (colours and sizes as constants)
- `world/world.tscn` (add the HUD)
- `data/text/en.csv`
- `tests/test_hud_layout.gd`, `tests/test_event_bar.gd`

## 4. Interfaces

```gdscript
# ui/hud/hud.gd
class_name Hud extends CanvasLayer
var boat: Node            # PlayerBoat (physics, controls, motor, anchor, autopilot)
# slots later tickets fill (empty Control nodes positioned by the frame)
@onready var slot_objective: Control      # under the compass tape (ticket 21)
@onready var slot_top_right: HBoxContainer # clock and weather pills (tickets 13, 14)
@onready var slot_gust: Control           # under the top-right pills (ticket 17)
@onready var slot_left_panel: Control     # above the left column (anchor panel, Learn checklist)
@onready var slot_depth_chart: Control    # bottom of the left column, 200 px (ticket 20)
@onready var slot_lesson_card: Control    # top left under the mode chip (ticket 57)
func set_text_scale(s: float) -> void     # 1.0, 1.25, 1.5 (Settings)
func box_rect(name: StringName) -> Rect2 # for layout tests
```

## 5. Behaviour

**Canvas:** 1280 × 800 reference, `CanvasLayer` layer 10, anchors so it scales with the window (stretch mode from ticket 01). Theme `ui/theme.tres`: default font Barlow 14 px; numbers in Barlow Semi Condensed Bold. Panels: background rgba(6, 24, 36, 0.62), corner radius 14 px, no border. Colours: text #f2f5f7, muted #b8c7d1, true wind #7fb6ff, apparent wind #ffd76a, green #9ee6a6, amber #ffd76a, main #ff7a66, jib #4fd2e0, destination purple #8a4fd8 (chip text on #c9a2ff for AUTO), red #e0463a. Button chips: 10 px bold #d8e0e6 on #23394a, radius 4 px, glyph text from `Glyphs` for the active device.

**Middle third stays clear:** nothing may sit inside x = 427–853 px and y = 160–680 px (the band from 160 px below the top to 120 px above the bottom). The top strip and the bottom-centre engine pill may enter it. A layout test checks this.

**Left column** (bottom-left, 24 px from the left, bottom 40 px, 216 px wide, items centred, 12 px gap), top to bottom:

- `slot_left_panel` (anchor panel and later panels)
- **Speed box** 152 px wide: SOG in kn, one decimal, Barlow Semi Condensed Bold 44 px, centred, "kn" 14 px muted; under it the purple destination icon + "VMG 3.7 kn" (VMG toward the destination; "—" with no destination).
- **Heel box** 152 px wide: a semicircular gauge ±45°, needle at the heel, green band 0–20°, amber from 25°, red from 30° (the gauge segments and the number both change colour; the number also carries the side letter, so colour is never the only signal), text "Heel 14° P" (P = port, S = starboard).
- `slot_depth_chart` (200 px; the left column widens to 200 px at this row only).

**Right column** (bottom-right, 24 px from the right, bottom 16 px, 216 px wide, 12 px gap), top to bottom:

- Three separate boxes about 160 px wide, each: a 68 × 60 px dial (arc from −120° to +120°, track #23394a 9 px, needle in the sail's colour), two chips under the dial, then name (bold, in the sail's colour), value and state text.
  - **Main** (R2 / R1 chips): needle = main sheet (0 = in, 1 = out); a green band where the sheet puts AoA in 8–20° (compute from the current AWA: sheet range `(|awa°| − 20 − 5)/85` to `(|awa°| − 8 − 5)/85`, clamped); state "Drawing", "Luffing" (amber), "Stalled" (amber), "Reefing…", "Hoisting…", "Lowering…"; "Main: hand" when the main is a hand task under auto-sail.
  - **Reef** (B / X chips): dial with 3 detents (0, 1, 2), readout "0/2", "1/2", "2/2"; state "Full sail", "Reef 1", "Reef 2", "Reefing…".
  - **Jib** (L2 / L1 chips): needle = jib sheet, green band like the main using 14°/8°-based limits (`(|awa°| − 20 − 8)/57` to `(|awa°| − 8 − 8)/57`), readout furl % ("100%"), state "Drawing", "Luffing", "Stalled", "Backed", "Poled out", "Jib: hand".
  - In Learn the green bands are hidden and the dials show sheet % only (Settings HUD "trim bands" applies in Cruise only).
  - **Collapse:** main DOWN → the Main box becomes a one-line pill "Main down · hold X to hoist" and the Reef box is hidden. Jib furled (furl 0) → "Jib · furled" pill with a Y chip.
  - At 125% and 150% text the Reef box merges into the Main box (a "Reef 0/2" line under Main's state) so the column fits 800 px.
- **Wind rose** 184 px round: light face #e8f1f5, dark bezel #0b2233 8 px, red N badge on the rim (north), purple chevron badge on the rim toward the destination (hidden with none), true wind arrow (blue) and apparent wind arrow (amber) pointing in where each wind comes from, labels "TW 12.6 kn" and "AW 16.9 kn" in the lower face, a boat outline in the centre with the main (main colour) and jib (jib colour) as lines at their real angles. Boat-up or north-up follows the camera's view mode (ticket 09). Downwind the AW arrow shortens with AWS; when running (|TWA| > 165°) an amber gybe-danger wedge (±15°) shows dead astern. A light grey "no-go" wedge ±42° (best upwind TWA) at the wind.
- **Caption** under the rose, 14 px semibold (the 14 px text minimum) with a text shadow: point of sail and tack, from TWA: "In irons" (< 30°), "Close hauled" (< 60°), "Close reach" (< 80°), "Beam reach" (< 100°), "Broad reach" (< 150°), "Running" (≥ 150°), plus " · stbd tack" / " · port tack" (wind from starboard = starboard tack), or "Motoring · sails down".

**Top strip:**

- **Compass tape** centred, top 16 px, 380 px wide, ±35° shown, ticks every 5°, labels every 15° and cardinal letters (N red), the heading under a white caret, a purple triangle at the destination bearing (hidden with none). No heading number box. Headings show magnetic later (ticket 21 adds variation and "M").
- `slot_objective` under it at top 60 px.
- **Mode chip** top-left (24, 24): "CRUISE · Hand sailing · Boat-up", or with auto-sail "CRUISE · AUTO · Beating, starboard tack" (AUTO in a #c9a2ff tag); "LEARN · …" in Learn. "AUTO" appears only on this chip.
- `slot_top_right` (right 24, top 24) and `slot_gust` under it.

**Engine pill** (bottom centre, bottom 24 px): "Engine off · A start" (Engine in amber). While RUNNING (and STARTING) it becomes a throttle box in the same spot: dial from full astern (−120°) through neutral (top, white tick) to full ahead (+120°), 6 detents, needle at the actual throttle, D-pad down / up chips, text "Ahead 66%" / "Neutral" / "Astern 50%", rpm and fuel ("2,250 rpm · 74 L").

**Anchor panel** (in `slot_left_panel`, only while the anchor is not UP): title "Anchor", state ("Dropping", "Set", "Dragging!" in red, "Raising"), rode out "32 m of 55", scope "4.6:1" with a bar against the 5:1 target, a 2-minute depth trend graph (sampled every 2 s, 152 × 40 px), and the hint line (for example "Motor astern gently to set the anchor").

**Event messages** (`event_bar.gd`): top centre under the objective slot (y = 112), max 3 lines, newest on top, each shown 4 s then fading 0.3 s; the same message key at most once every 6 s; kinds info (white), warning (amber), alarm (red, plus `Events` alarm sound hook in ticket 26). Listens to `Events.message`. Any input acknowledges a showing alarm (it hides); it re-arms only after its condition clears and returns (the sender decides; the bar just hides it).

**Hold progress ring:** on `InputRouter.hold_progress(name, f)` draw a 22 px ring filling clockwise on the box the action belongs to: `main_hoist_drop` → Main box (or main pill), `furl_hold_start` → Jib box, `anchor_hold` → anchor panel or speed box, `chart_open` → compass tape, `systems_overlay` → mode chip.

**Text size:** Settings `hud/text_scale` 1.0 / 1.25 / 1.5 scales fonts; boxes grow; the right column merges Reef into Main above 1.0. Minimum text 14 px at 1280 × 800 except chips (10 px) and dial ticks.

**Hide toggles** (Settings section `hud`, read now; the screen is ticket 52): wind rose, compass tape, trim bands, event messages on/off.

## 6. Steps

1. Theme and fonts (download Barlow and Barlow Semi Condensed from Google Fonts, OFL).
2. Frame: columns, top strip, slots; the layout test.
3. Speed, heel, sail dial boxes with collapse rules; wind rose; caption; compass tape; mode chip.
4. Engine pill and throttle box; anchor panel; event bar; hold ring.
5. Text scaling; screenshot comparison by eye against the two reference PNGs (render the game at 1280 × 800 and save `tests/reference/hud_v3_sailing.png` and `hud_v3_motoring.png` from the running game for the quality loop).

## 7. Tests

`tests/test_hud_layout.gd`: instance the HUD at 1280 × 800 with a stub boat in these states: sailing reef 0; main down; jib furled; engine running; anchor set; auto-sail on; each at text scale 1.0 and 1.5. For each: no two visible boxes overlap (rects from `box_rect`), every box is fully on screen, and no box other than the top strip and engine pill intersects the middle third (x 427–853, y 160–680).

`tests/test_event_bar.gd`: 5 messages in 1 s → 3 shown, newest on top; the same key twice within 6 s → shown once; after 4.3 s → gone; an alarm hides on the next input event.

Formatting tests: heel −14° → "14° P"; SOG 3.004 m/s (5.84 kn) shows "5.8"; caption for TWA 50° from starboard → "Close hauled · stbd tack"; VMG with no destination → "—".

## 8. Quality gates

`tools/quality.sh` arrives with ticket 68; until then skip workflow step 6. Ticket 68 adds a HUD screenshot check (I29): every board state above renders at 1280 × 800 at 100% and 150% text with no overlaps; rubric "Overall" for the HUD stills.

## 9. Out of scope

- Objective pill (21), clock and weather pills (13, 14), gust pill (17), round depth chart and shallow alarm (20), tide arrow (39), Learn lesson card and checklist (57), first-person head-lock panel (33), docking banner and trade modal (23), passage chip (55), collision warnings (36), help overlay (10), settings screen (52).

## 10. Done when

- [x] Tests pass; the HUD in the running game matches the two reference images in layout, colours and type, except the slots later tickets fill.
- [x] All boxes update live: trim, reef, furl, collapse to pills, engine, anchor, auto-sail status.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#11 HUD frame and core boxes".
