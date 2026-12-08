# 65 Hull contact layer

Milestone: M2 Weather and sky (built after ticket 18) · Status: see README

## 1. Goal

The boat can touch and bump docks, pilings, pontoons, slip fingers, moored boats and other moving boats, in Cruise and Learn alike, even while auto-sail or automatic docking is driving. A gentle touch rides on the fenders and pushes the boats apart; a hard one says "Bump!" and, above a walking pace, damages the hull. There is no Godot physics engine involved: contact is a spring and damper computed in the boat's own step.

## 2. Depends on

- 04: `BoatPhysics.external_forces`, the sub-step loop, boat position, heading, velocities.
- 18: the island kit's docks, pilings, pontoons, slips and moored boats (this ticket adds contact shapes to those scenes).
- 01: `Events`.

## 3. Files

- `sim/contact_world.gd` (class `ContactWorld`, static registry with a spatial hash)
- `world/contact_shape.gd` (class `ContactShape`, Node3D: a box or a circle in the horizontal plane)
- `sim/hull_outline.gd` (class `HullOutline`: the 12-point outline, scalable for other boats)
- `sim/hull_contact.gd` (class `HullContact`: the external force Callable and contact episodes)
- `world/island/*` scenes from ticket 18: add `ContactShape` nodes to every dock edge, slip finger, piling, pontoon and moored boat
- `autoload/events.gd` (`signal hull_contact(speed_mps: float, hard: bool, damage_pct: float)`: already added by ticket 26, whose AudioDirector plays the soft and hard bump sounds on it; only emit it)
- `boat/boat_physics.gd` (add `var hull_damage: float = 0.0` (0–100) if ticket 19/56 hasn't yet; they reuse it)
- `data/text/en.csv`
- `tests/test_hull_contact.gd`

## 4. Interfaces

```gdscript
class_name ContactShape extends Node3D
enum Kind { BOX, CIRCLE }
@export var kind: Kind = Kind.BOX
@export var half_extents: Vector2 = Vector2(1, 1)   # x along the node's local X, y along local Z (metres)
@export var radius: float = 0.15                    # CIRCLE (pilings)
@export var top_height_m: float = 1.3               # above the water; a hull point only touches if the shape reaches the waterline
func _enter_tree() -> void                          # ContactWorld.add(self)
func _exit_tree() -> void                           # ContactWorld.remove(self)
```

```gdscript
class_name ContactWorld extends RefCounted
static func add(s: ContactShape) -> void
static func remove(s: ContactShape) -> void
static func query(aabb: Rect2) -> Array[ContactShape]   # 16 m spatial hash cells
static var moving: Array = []                           # outlines of moving boats (ticket 26): objects with pos, heading, vel, outline, mass
```

```gdscript
class_name HullOutline extends RefCounted
static func sloop32() -> PackedVector2Array   # 12 points (x forward, y starboard), metres
static func scaled(src: PackedVector2Array, length_m: float) -> PackedVector2Array
```

## 5. Behaviour

- **Hull outline** (boat frame, x forward of CoG, y to starboard), 12 points at the waterline: bow (4.87, 0); starboard (3.6, 0.95), (2.0, 1.55), (0.0, 1.78), (−2.4, 1.65), (−4.4, 1.35); stern (−4.87, 0); port mirror of the five starboard points. Other boats scale it to their length.
- **Each sub-step** (`HullContact` is a Callable in `physics.external_forces`): query shapes around the boat's AABB (+1 m); for each outline point in world space and each shape: BOX in the shape's local frame, a point inside gives penetration = distance to the nearest face and normal = that face's outward normal; CIRCLE gives penetration = radius − distance. For each penetrating point: normal force `F_n = 60,000 × pen + 8,000 × max(closing speed, 0)` N (closing speed = −(point velocity · normal); point velocity includes yaw rate), pushing along the normal; friction (fenders rubbing) `0.3 × F_n` opposing the point's tangential velocity. Convert to boat frame and add the yaw moment `x·F_w − y·F_u` at that point.
- **Moving boats** (ticket 26 fills `ContactWorld.moving`): test each boat's outline points against the other's outline polygon both ways; equal and opposite forces with the same spring and damper; the other boat's response uses its own mass.
- **Episodes and speed:** a contact episode starts when any point first penetrates and ends 0.5 s after none do. Its impact speed is the largest closing speed in its first 0.1 s.
- **Hard touch:** impact speed above 0.3 m/s → `Events.hull_contact(speed, true, dmg)`: in Cruise a "Bump!" message (warning); in Learn a fail signal (ticket 57/58 listens to the event). Above 0.5 m/s also hull damage: `dmg = (speed − 0.5) × 10` percentage points (10% per m/s above 0.5 m/s), added to `physics.hull_damage` (clamped to 100) and the message "Hard bump! Hull damage 3%". Soft touches emit `hull_contact(speed, false, 0)` (for sounds, ticket 26).
- **Always on:** in Cruise and Learn, under auto-sail, automatic docking and casting off. Auto-sail paths and docking curves keep 1 m clear of shapes (tickets 08 and 23), so contact there means a bug or a player nudge; the triangle and smoke tests fail on any contact.
- **Shapes added to ticket 18's scenes:** dock decks and T-heads (boxes along each edge, 0.6 m deep, top 1.3 m), pilings (circles r 0.15 m), floating pontoons and slip fingers (boxes, top 0.5 m), breakwater faces (boxes), moored boats (a box 9 × 3 m per boat, or their scaled outline once 26 lands), the freighter at the cargo quay (box). Land and reefs are not here: they come from the seabed (ticket 19).

## 6. Steps

1. `HullOutline`, `ContactShape`, `ContactWorld` with the spatial hash.
2. `HullContact` forces and episodes; events and messages.
3. Shapes in the island kit scenes; a debug draw (F3 toggle shows shapes and outline in yellow).
4. Tests.

## 7. Tests (`tests/test_hull_contact.gd`)

- A boat drifting broadside into a dock edge at 0.2 m/s: stops, bounces off at under 0.1 m/s, no "Bump!", no damage, max penetration under 0.05 m.
- Bow into a piling at 1.0 m/s: one hard event, damage (1.0 − 0.5) × 10 = 5% ± 0.1.
- At 0.4 m/s: hard event, no damage.
- Glancing along a dock at 1 m/s and 10°: the boat is deflected, keeps most of its speed (friction 0.3), yaws away from the dock.
- Two boats (a second outline in `moving`) meeting head-on at 0.5 m/s each: they push apart; forces equal and opposite.
- 1,000 random approaches in a marina layout: no NaN, no point ends inside a shape by more than 0.2 m.
- Performance: 200 shapes registered, a sub-step's contact query takes under 0.05 ms (measure over 10,000 sub-steps).

## 8. Quality gates

None of section 36's targets; contact feel is judged in the docking tickets (23, 58).

## 9. Out of scope

- Grounding on land and reefs: 19. Damage effects (leak, pump, tow): 56. AI boat motion: 26. Manual docking "Secure": 58. Contact sounds: 26.

## 10. Done when

- [ ] Tests pass; in play the boat bumps and rides off docks and pilings with the right messages.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#65 Hull contact layer".
