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
