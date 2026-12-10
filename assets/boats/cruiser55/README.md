# Cruiser 55 (low poly boat model)

A 55 ft cruising sloop for the sailing sim, shaped after the Jeanneau Yachts 55 on the page Yoeun linked.
In the game it uses a generic name (working name **Cruiser 55**), with no maker name or logos (Yoeun, 2026-12-10).

It is hand built from the published specs. It is not photogrammetry: marketing photos can't be turned into a mesh.
The photo host (app.jeanneau.com) is blocked from the build machine, so the look follows the specs and review
descriptions: plumb bow with a short sprit, hard chine aft, beam carried to a wide transom, a long low coachroof
with a dark window band and a narrow pointed nose, one long hull port forward and a small lower one aft, twin wheels under a mainsheet arch, twin spade rudders, an
L-shaped bulb keel and a fold-down swim platform. Compare it against the photos and say what to change.

## Files

- `cruiser55.glb`: the model with a canvas sprayhood and a mainsheet arch over the helms, about 3,350 triangles, flat shaded, one material per colour, no textures.
- `cruiser55_hardtop.glb`: the hard top version, matched to Yoeun's photos. It has a raked clear windscreen standing on the coachroof, and a dark, nearly flat bimini roof with three windows across the top. Side skirts with one trapezoid window each (long at the top, short at the bottom) run down only to coachroof height, and the sides are open below them. A white arc has legs that are wide at the side decks and narrow toward the roof, plus a band over the roof's aft edge that carries the mainsheet. A dark sunshade runs aft over the helms. Glass uses material `glass` (alpha blended). Node `Hardtop` replaces `Dodger` and `Arch`. Previews start with `ht_`.
- `previews/` (Godot-ignored): renders (three.js, same file). `6_moving_parts.png` shows the boom out, wheels and rudders turned and the platform down.
- `source/build_cruiser55.py`: generates the .glb (`python3 build_cruiser55.py out.glb [stations.json] [--hardtop]`, numpy only). All dimensions are constants at the top.
- `source/render.js`, `source/viewer.html`, `source/views.json`, `source/views_ht.json`: preview renderer (Playwright + three.js).

## Axes and scale

Metres. +Y up, waterline at y = 0, bow toward -Z, stern +Z, starboard +X. These are the game's hull axes
(`boat/hull_mesh.gd`), so the model drops in with no rotation.

## Nodes

Every part that moves is its own node, placed at its pivot, so it can turn with no crew on board.

| Node | Pivot (translation) | Motion |
|---|---|---|
| `Boom` | gooseneck (0, 3.75, -1.54) | swings about Y. `Mainsail` is its child and swings with it |
| `Mainsail` | child of `Boom` | follows the boom (replace with the game's SailMesh if preferred) |
| `Jib` | tack (0, 1.95, -8.25) | swing about the forestay axis (tack to hounds at (0, 23.0, -1.7)) |
| `RudderPort` / `RudderStbd` | stocks (±1.2, 0, 6.3) | turn about Y |
| `WheelPort` / `WheelStbd` | hubs (±1.3, 1.78, 4.55) | turn about Z |
| `SwimPlatform` | hinge (0, 0.25, 8.108) | the middle of the transom is a gate, 2 m wide, from the hinge up to deck level. Rotate about +X by 90° to lower it into a 1.2 m teak swim platform. Behind it, the cockpit sole runs aft to a step (y 0.62) down to the platform. The aft deck is two corner wings either side of the gate |

Static nodes: `Hull`, `Deck` (teak side decks at least 0.62 m wide from cockpit to bow, foredeck and aft deck), `Coachroof`, `Dodger` or `Hardtop`, `Cockpit` (aft dinette booths with tables), `Arch` (not in the hard top version), `Keel`, `Bowsprit`, `Rails`, `Mast`, `StandingRigging`.
Each moving node carries a `motion` note in glTF extras (Godot imports it as metadata).

## Particulars used

| | Model | Published |
|---|---|---|
| LOA (with sprit) | 16.95 m | 16.93 m |
| Hull length | 16.4 m | |
| LWL | ~16.0 m | 16.05 m |
| Beam | 4.99 m | 4.99 m |
| Draft | 2.55 m (bulb bottom) | 2.55 m (2.45 m on some sheets, shoal 1.91 m) |
| Displacement | | 18,542 kg, ballast 4,900 kg |
| Mast top above water | 26.0 m | not published |
| Main | ~89 m² square top, E 6.4 m | 82 m² full batten, 72 m² furling |
| Jib | ~67 m², self-tacking | 59 m² |
| Engine | | 110 hp diesel, 230 L fuel, 760 L water |

## BoatType numbers (ticket 86 fields)

For a `data/boats/cruiser55.tres`, in the same axes:

- `stations` (Vector4 z, half beam, deck y, keel y):
  (-8.2, 0, 1.76, -0.28), (-6.56, 1.03, 1.66, -0.4), (-4.92, 1.61, 1.58, -0.5), (-3.28, 2.01, 1.52, -0.57),
  (-1.64, 2.28, 1.47, -0.62), (0, 2.44, 1.43, -0.6), (1.64, 2.49, 1.41, -0.52), (3.28, 2.5, 1.39, -0.39),
  (4.92, 2.48, 1.39, -0.23), (6.56, 2.43, 1.39, -0.04), (8.2, 2.35, 1.4, 0.18)
- `rake` all 0 (plumb stem), `flare` about 0.02 forward, 0 aft. The game's hull builder has no chine; the .glb does.
- `outline` (z, half beam): (-8.2, 0), (-6.15, 1.2), (-4.1, 1.83), (-2.05, 2.22), (0, 2.44), (2.05, 2.5), (4.1, 2.49), (6.15, 2.44), (8.2, 2.35); `bow_x` 8.2.
- `mast_z` -1.7, `mast_top_y` 26.0, hounds (forestay) 23.0, `boom_above_deck` 1.6 (boom y 3.75 over a 2.16 m roof), `boom_length` 6.4
- `jib_tack` (0, 1.95, -8.25), jib clew about (0, 2.75, -1.25), `backstay_foot` split to (±1.6, 1.45, 7.95)
- `chainplate` (±2.32, 1.43, -0.2); spreaders at y 9.2, 15.6, 20.6, swept aft
- `traveller` on the arch at z 4.34, y 3.0; cockpit z 0.7 to 7.55, sole y 0.95; wheels (±1.3, 1.78, 4.55), radius 0.58
- Twin rudders at (±1.2, z 6.3), blade 1.9 m deep; keel fin z -1.55 to 0.05, bulb bottom y -2.55
- Physics: `loa_m` 16.93, `lwl_m` 16.05, `beam_m` 4.99, `draft_m` 2.55, `mass_kg` 18,542
