# Sailing sim
Godot 4.7 + GDScript. All work is driven by tickets: GitHub issues, named only by their issue number `#N` (titles are plain words with no number prefix; the old `T<NN>` ticket numbers are retired; labels P0/P1/P2 for priority, native blocked-by links for dependencies); each issue's body is its full spec and the source of truth.
To build: read docs/building.md and follow "How to build a ticket" exactly.
Each ticket is built in its own git worktree under ../poc-sailingsim-wt/ and the worktree and branch are removed after the squash merge (docs/building.md steps 3 and 9). Run tools/check.sh (it checks only what the branch changed) before every merge; `--full` is rare. Never edit poc/ (old proof of concept, read only).
Never leave uncommitted changes in main. Any change, plan and ticket files included, is made in its own worktree and branch under ../poc-sailingsim-wt/ and committed there.
Glyph SVGs: no `<text>` elements; Godot drops them. Convert with tools/glyphs/svg_text_to_paths.py
Tests: split by kind. (The icebergs, #18, added 280 tests; never again.)
- Unit tests (one piece of logic, no World and no simulated time, well under a second each): no fixed number, but each must check something no other test does.
- Simulation and World tests (anything that steps the sim forward or builds a World): at most 3 new ones per ticket, together adding no more than about 20 s to the check. More needs Yoeun's OK. Never split one into many small unit tests to get around this.
- For every kind: extend an existing test before adding one, and never test the same thing twice. A test must catch something that matters: a break a player would notice, a corrupted save, or wrong sailing, docking or weather. No tests that only repeat a setting, price or text.
- This applies when writing specs too, and it wins over a spec that asks for more. Tests used while building are fine, but delete the extra ones before merging.
