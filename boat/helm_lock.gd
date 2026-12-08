class_name HelmLock
extends RefCounted
## The helm lock (ticket 34; D-pad right, keyboard L): holds the rudder at the angle it had when
## locked; BoatControls ignores the stick and keys while it is on. Grabbing the wheel (the stick
## or a key past GRAB_STICK for GRAB_S) unlocks it, as does the button again. Owned by
## BoatControls, which shows the messages. is_hove_to() is the "Hove to" test the HUD, the logbook
## and Learn C7 share.

signal changed(locked: bool, angle_rad: float)

const KN: float = 0.514444
const GRAB_STICK: float = 0.6  # stick (or key) deflection that counts as grabbing the wheel
const GRAB_S: float = 0.3  # held this long
const HOVE_TO_RUDDER_DEG: float = 10.0  # locked at least this far to windward
const HOVE_TO_STW_KN: float = 2.0  # and slower than this through the water

var locked: bool = false
var angle: float = 0.0  # rudder angle held, radians (+ starboard)

var _grab_t: float = 0.0
var _armed: bool = false  # the stick has been back under GRAB_STICK since the lock


func toggle(current_rudder: float) -> void:
	if locked:
		release()
		return
	locked = true
	angle = current_rudder
	_grab_t = 0.0
	_armed = false
	changed.emit(true, angle)


func release() -> void:
	if not locked:
		return
	locked = false
	_grab_t = 0.0
	changed.emit(false, angle)


## One tick of the helm input while locked (stick -1..1, a key as +-1): a grab held GRAB_S
## unlocks. A stick still held over from before the lock (the helm put hard over, then locked)
## is no grab until it has come back under GRAB_STICK. Returns true when it unlocked.
func feel(stick: float, dt: float) -> bool:
	if not locked:
		return false
	var over: bool = absf(stick) > GRAB_STICK
	if not over:
		_armed = true
	_grab_t = _grab_t + dt if over and _armed else 0.0
	if _grab_t >= GRAB_S - 1e-6:
		release()
		return true
	return false


## Hove to: the jib backed (held on the windward side, not poled out), the helm locked with the
## rudder 10 degrees or more to windward (turning the bow up), and under 2 kn through the water.
static func is_hove_to(controls: BoatControls, physics: BoatPhysics) -> bool:
	if controls == null or physics == null or not controls.helm_lock.locked:
		return false
	if physics.jib_side_mode == 0 or physics.jib_poled:
		return false
	var windward: float = signf(physics.twa)
	if windward == 0.0 or physics.rudder * windward < deg_to_rad(HOVE_TO_RUDDER_DEG) - 1e-4:
		return false
	return physics.stw < HOVE_TO_STW_KN * KN
