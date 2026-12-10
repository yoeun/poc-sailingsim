# 114 Period HUD skin: paper charts and brass instruments for the 1950s game

Milestone: M15 Two eras · Status: see README

## 1. Goal

The HUD and charts stay as game conveniences in the 1950s game (110), but they should look like the period: charts like a printed paper chart, instrument faces like brass and enamel, and panels in a dark varnished-wood tone instead of today's blue-black glass. Layout, sizes, information and controls are identical in both eras. Only colours, a few fonts and the instrument faces change. The modern game looks exactly as it does today.

## 2. Depends on

- 110 (`Era.hud_skin`), 11 (HUD frame, `HudStyle`, `HudBox`), 76 (night style), 93 (label placement), 20 and 21 (chart renderer, depth chart, full chart), 38 (plotting tools on the chart), 112 (baro box), 52 (settings: text size), 68 (quality, image checks).

## 3. Files

- New `ui/hud/hud_skin.gd` (`class_name HudSkin`, Resource) and `data/hud_skins/modern.tres` (today's values, copied from `HudStyle`) and `data/hud_skins/1950s.tres`
- `ui/hud/hud_style.gd`: its colour constants become `static var`s with the same names, filled from `Game.era.hud_skin` (or `modern.tres` when null) once at boot, before any HUD node is created. Callers keep writing `HudStyle.TEXT` etc. Any `const` elsewhere that is initialised from a `HudStyle` colour becomes a `var` or reads it at use (grep `const .*HudStyle\.` and fix each)
- Chart renderer (20, 21): its colours (land, shallow and deep water, depth figures, contour lines, marks' label ink, compass rose) come from the skin
- Compass rose / compass tape / heel box / dials (11): face, bezel and tick colours from the skin
- Fonts: `HudStyle.font(kind)` maps kinds through `HudSkin.fonts` (kind -> font file). The 1950s skin adds one OFL serif for chart labels and box titles: **Libre Baskerville** (regular and italic) in `ui/fonts/`, with its licence and a line in `CREDITS.md`. Numbers keep today's numeric fonts in both skins for readability
- `data/eras/postwar.tres`: `hud_skin` = `1950s.tres`
- `tests/test_hud_skin.gd` (shard list and check map)

## 4. Interfaces

```gdscript
class_name HudSkin extends Resource
@export var id: StringName
@export var colors: Dictionary = {}   # HudStyle colour name -> Color; every name HudStyle defines must be present
@export var chart: Dictionary = {}    # chart colour name -> Color (land, shallow, deep, contour, depth_ink, label_ink, rose)
@export var fonts: Dictionary = {}    # font kind -> res:// path; missing kinds use HudStyle's defaults
@export var paper_grain: float = 0.0  # 0..1 strength of a faint paper texture on chart backgrounds
```

## 5. Behaviour

### 1950s skin (starting values; tune to the quality gate)

- **Panels:** dark varnished wood, `PANEL` about rgba(38, 25, 15, 0.66). Edges a thin brass line (#b08d57 at 60%).
- **Text:** warm off-white #f3ead2, muted #c9b99a.
- **Instruments:** compass rose and dial faces cream enamel #f1e6c8 with a brass bezel #a8834a and dark brown ticks #4a3a28. Wind arrows keep their roles but in period inks: true wind deep blue #2b4f8a, apparent wind ochre #b9821e. Main and jib trim colours keep their hues but are slightly desaturated. Warning red stays clearly red (#c0392b) and amber stays clearly amber.
- **Charts:** land buff #e8d9b0, shallow water pale blue #d6e6ea, deep water near-white #f7f4ea, contours thin sepia, depth figures and labels dark sepia ink #3b2f22 in Libre Baskerville italic for water names and regular for land names, compass rose in faded red-brown. `paper_grain` 0.15 on the full chart's background only.
- **Night (76):** the night style still applies on top of the skin: panels darker, text and needles keep their contrast rules.

### Rules

- Every colour pair the HUD's contrast checks (76, 93) test must pass in both skins. Text size settings (52) work the same in both.
- No layout, size, position or content changes. A box shows exactly the same information in both eras.
- The modern skin reproduces today's values exactly: modern screenshots must match the current baselines.

## 6. Steps

1. `HudSkin` and `modern.tres` copied from today's constants; `HudStyle` reads the skin; full check and the modern baselines unchanged. 2. Chart colours through the skin. 3. Fonts mapping and Libre Baskerville. 4. The 1950s skin values. 5. Tests and quality.

## 7. Tests

- Modern skin: every `HudStyle` colour equals today's constant (a table test).
- Both skins define every colour name `HudStyle` uses; a missing name fails the test.
- The contrast checks pass for both skins, day and night.
- A world started with `--era=postwar` builds the HUD and charts with the 1950s skin.

## 8. Quality gates

Run the existing HUD and chart scenarios in the modern era: no change beyond the baseline tolerance. New scenario `hud_1950s` (postwar era, Classic 30 sailing at midday, then dusk, full chart open, depth chart near a reef): judge **HUD** at least 4, and the rubric reads the HUD as period-styled (paper chart, brass and enamel) while every value stays readable at 1280 × 800; no image check fails. Up to 5 fix rounds, then `## Blocked`. Never run `--accept`.

## 9. Out of scope

- Menus and title screen styling. Learn mode screens (Learn is modern only). New HUD content.

## 10. Done when

- [ ] The 1950s game shows paper charts and brass instruments with identical layout and readable values; the modern HUD is unchanged.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#114 Period HUD skin".
