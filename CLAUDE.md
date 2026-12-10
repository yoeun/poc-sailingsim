# Sailing sim
Godot 4.7 + GDScript. All work is driven by tickets: GitHub issues, named only by their issue number `#N` (titles are plain words with no number prefix; the old `T<NN>` ticket numbers are retired; labels P0/P1/P2 for priority, native blocked-by links for dependencies); each issue's body is its full spec and the source of truth. Files in plans/issues/ are drafts and history.
To build: read plans/issues/README.md and follow "How to build a ticket" exactly.
Each ticket is built in its own git worktree under ../poc-sailingsim-wt/ and the worktree and branch are removed after the squash merge (README steps 3 and 9). Run tools/check.sh before every merge. Never edit poc/ (old proof of concept, read only).
Never leave uncommitted changes in main. Any change, plan and ticket files included, is made in its own worktree and branch under ../poc-sailingsim-wt/ and committed there.
Glyph SVGs: no `<text>` elements; Godot drops them. Convert with tools/glyphs/svg_text_to_paths.py
