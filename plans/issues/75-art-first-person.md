# 75 Art pass: first-person helm view

Milestone: M7 First person (quality fix) · Status: see README

## 1. Goal

The 68 judge scores **First person** 2 (`68-quality-loop.md`, `## Blocked`): the telltale view is a washed-out sail filling the screen with tiny telltales (the judge still classified all 3 jib trims correctly). Ticket 33 also noted the jib is seen at a shallow angle. Make the helm view read well so First person averages at least 4.

## 2. Depends on

- 33 (first person), 68, 71.

## 3. Files

- `camera/first_person_rig.gd`, `boat/close_lod/`, `shaders/sail_close.gdshader`, `boat/sail_rig.gd` (telltales)

## 4. Interfaces

None new; look knobs as exports.

## 5. Behaviour

- **Exposure:** the close sail is not washed out: sail shading with visible cloth tone, seams or panel lines, and a contrasty luff where the telltales sit.
- **Telltales:** clearly visible and readable in the R3-hold telltale view (size, colour contrast, length; ticket 33 already made them 1.5× wide and 0.30 m).
- **Framing:** the telltale look shows the jib's luff at a readable angle with some sea and horizon, not just a wall of sail (field of view, eye height, look target).
- Keep ticket 33's rules (windward eye, crossing after a tack, R3 tap/hold).

## 6. Steps

1. Reproduce with `tools/quality.sh first_person`. 2. Exposure and sail shading. 3. Telltales and framing. 4. Re-run the gate.

## 7. Tests

- `tests/test_first_person.gd` still passes.

## 8. Quality gates

`tools/quality.sh first_person`: **First person** scores at least 3 and averages at least 4 over the scenario's shots; the judge's jib trim classification stays 3/3. Up to 5 fix rounds, then `## Blocked`.

## 9. Out of scope

- Lesson framing (57). Chase camera.

## 10. Done when

- [ ] First person averages ≥ 4, none under 3; trim classification 3/3.
- [ ] `tools/check.sh` prints `CHECK PASSED`; baseline re-accepted; status done; squash-merged as "#75 Art pass: first-person helm view".

## Blocked

2026-12-05, after more than 5 fix rounds on `tools/quality.sh first_person` (scenario runs at 10:06, daylight, partly cloudy). Best runs: **First person 3** (never 4), **Overall 3**, trim classification flaky: it passed 3/3 in one run and failed (2 of 3 swapped) in most others, even on identical images. Work is kept, unmerged and untested by `tools/check.sh`, on branch `issue/75-art-first-person` (commit 1a1e61e). Baseline not re-accepted.

What was tried (all on that branch):
- `shaders/sail_close.gdshader`: cloth tone 0.74, panel seams, draft shade, darker luff tape. This fixed the washed-out look; the judge no longer complains about exposure.
- R3 hold aims at the 25% jib telltale pair (`TELLTALE_INDEX` 0), 12 deg yaw bias so sea and horizon show on the right, field of view eased from 60 to 34 (`FirstPersonRig.fov()`, used by `CameraRig`).
- Close telltales 0.6 m long, 3x wide (tests updated), through-cloth blend 0.12, close telltale ribbons turned to face the camera.

Why it stays at 3: the judge's reasons are always the same. The telltales are "tiny" / "crude flat slabs", the leeward one is barely visible, and in the telltale shots the frame is a wall of mainsail beside a mast, with the jib only a narrow strip right of the mast seen edge-on (eye 1.0 m off the centreline looking along the sail plane). Streaming (right) telltales point at the camera, so they foreshorten and look like the lifted (under-trimmed) state. Zooming further (FOV 24, 0.9 m x 5x wide) made them bigger but crude and did not stabilise the classification. What may help, outside this ticket's files: a bigger change in what the telltale view shows (e.g. hide or fade the mainsail and mast in that view, or move the telltale eye position further out and forward), a distinct leeward droop pose, or telltale tails that stay readable foreshortened. The `judge_notes` could also say which face colour is windward (green, starboard tack).
