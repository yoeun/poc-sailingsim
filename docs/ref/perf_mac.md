# Frame times on the Mac (#117)

Target (Yoeun, 2026-12-16): 60 fps on the Apple M2 Pro at the High preset in a full-screen window, in any weather. Each scene must average 14 ms or less uncapped, with a 95th percentile of 16.7 ms or less.

## Before and after

Measured on 2026-12-16 with `tools/perf_probe.tscn`: Godot 4.7.2 editor binary, High preset, V-sync off, full screen (3600 x 2252 pixels), AI traffic on, weather locked. "Before" is commit e9e787c with the new probe, 12 or 20 s a scene; "after" is 60 s a scene. Frame times come from the probe, GPU times (median) from Metal's HUD log.

| Scene | Before: average / 95th | GPU | After: average / 95th | GPU |
|---|---|---|---|---|
| Calder Islands start, Sunny | 31.8 / 33.1 ms | 32.7 ms | 9.8 / 11.6 ms | 10.6 ms |
| Calder Islands start, Hurricane 60 kn, sea scale 7 | 34.0 / 35.4 ms | 35.3 ms | 10.6 / 12.3 ms | 11.6 ms |
| Port Calder entrance, Sunny | 37.9 / 45.6 ms | 36.1 ms | 11.2 / 14.5 ms | 11.7 ms |
| Port Calder entrance, Stormy with rain, sea scale 5.5 | 39.2 / 42.1 ms | 40.1 ms | 11.7 / 13.3 ms | 12.7 ms |
| Port Harlow, Stormy with rain, sea scale 5.5 | 36.4 / 37.5 ms | 37.8 ms | 11.5 / 12.9 ms | 12.5 ms |
| First person at sea, Sunny | 16.0 / 18.5 ms | 16.7 ms | 7.5 / 10.3 ms | 8.1 ms |

Conditions: the Mac was in use. Another session was rendering the game (one busy Godot process) during part of the runs of the Calder Hurricane, Port Calder Sunny, Port Calder Stormy (before) and first person scenes, so those numbers may be a little high. Runs during which the window was hidden (the user had switched to another space) were thrown away and repeated: Metal logs no frames then, and the probe reads long frames.

The storm scenes hold the sea at the size it settles to after some minutes (`--sea`); it would otherwise still be building.

## What each step gave

Calder Islands start, Sunny, 5 s runs, one step added at a time. GPU: median at 3024 x 1800. CPU-bound frame: average at 1280 x 800.

| Step | GPU | Frame at 1280 x 800 |
|---|---|---|
| Before | 23.3-24.6 ms | 11.1-12.5 ms |
| 3D resolution limit (1920 x 1200) | 12.9 ms | 12.2 ms |
| Buoys: one wave query, flat beyond 300 m | 13.1 ms | 6.2 ms |
| Ocean: no shadow casting, waves once per pixel | 11.5 ms | 5.8 ms |
| Sea floor (first version, see below) | 9.8 ms | (a) |
| HUD redraws only what changed | 9.7 ms | 4.4 ms (b) |
| Sun shadow filter High to Medium | 9.5 ms | (a) |

(a) Not usable: from here on the window system held the small window at 80 fps. (b) From an interleaved A/B run instead: 11.5 ms before, 4.4 ms after. In the same runs switching the HUD off saved 3.3 ms before and 0.1 ms after, and switching the buoys off 4.5 ms and 0.1 ms.

The shadow pass went from 323,788 to 3,788 triangles.

## With big seas (#118)

Measured on 2026-12-16 with the same probe, `--big-seas` added, 20 s a scene, while other sessions kept the Mac busy (load average about 8). The target holds.

| Scene | Average / 95th |
|---|---|
| Calder Islands start, Sunny | 11.6 / 13.3 ms |
| Calder Islands start, Hurricane 60 kn, sea scale 7 | 13.2 / 14.7 ms |
| Port Calder entrance, Sunny | 12.1 / 14.0 ms |
| Port Calder entrance, Stormy with rain, sea scale 5.5 | 13.2 / 14.8 ms |
| Port Harlow, Stormy with rain, sea scale 5.5 | 12.8 / 14.2 ms |
| First person at sea, Sunny | 8.8 / 11.1 ms |

## What we learned

- The sea floor's triangles under deep water must stay. A low view enters the water over the shallows and reaches the floor far out under the deep; leaving the triangles out showed as pale, hard-edged holes. The floor shader skips the bottom colours instead where the sea over the pixel is opaque.
- The sun shadow filter at Low (2) dithers the shadow edges on the deck and sails; Medium (3) looks as High (4) did.
- At 3D scales below 1 the thin rigging is drawn a little thicker and slightly dashed. The HUD stays sharp.

## Measuring again

```
MTL_HUD_ENABLED=1 MTL_HUD_LOG_ENABLED=1 godot --path . res://tools/perf_probe.tscn -- --preset=high --fs --secs=60 --kind=stormy --sea=5.5 --pos=-567.8,202.2 --heading=70 --hold > probe.txt 2>&1
python3 tools/perf_gpu.py probe.txt
```

| Scene | Options |
|---|---|
| Calder Islands start | `--kind=sunny`, or `--kind=hurricane --wind=60 --sea=7` |
| Port Calder entrance | `--pos=-567.8,202.2 --heading=70 --hold` with `--kind=sunny`, or `--kind=stormy --sea=5.5` |
| Port Harlow | `--region=northwest --pos=-300,570 --heading=28 --hold --kind=stormy --sea=5.5` |
| First person at sea | `--kind=sunny --view=first --pos=-2000,1500 --heading=300` |

`--ab=hud,marks_cpu` prints interleaved on/off medians; `--gpu=none,ocean,msaa` marks the log for `perf_gpu.py`. Keep the window in view: compare the number of frames `perf_gpu.py` prints with the probe's.
