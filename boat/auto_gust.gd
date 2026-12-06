class_name AutoGust
extends RefCounted
## Auto-sail gust rules (ticket 71): when a gust heels the boat past gust_heel_deg, ease the main
## first (as a crew dumps the traveller and mainsheet), reef if the gust lasts, then recover:
## the ease comes back in once the heel is under gust_recover_deg. Autopilot adds `ease` to its
## main sheet target and asks want_reef() in its reef rules; the knobs are in AutoConfig.

var ease: float = 0.0  # extra main sheet (0..gust_ease_max)
var over_s: float = 0.0  # how long the heel has stayed over gust_heel_deg


## One tick at the boat's |heel| (deg).
func tick(dt: float, heel_deg: float, cfg: AutoConfig) -> void:
	if heel_deg > cfg.gust_heel_deg:
		var x: float = (heel_deg - cfg.gust_heel_deg) / maxf(cfg.gust_full_over_deg, 1e-3)
		ease = minf(ease + dt * cfg.gust_ease_rate * clampf(x, 0.25, 1.0), cfg.gust_ease_max)
		over_s += dt
	elif heel_deg < cfg.gust_recover_deg:
		ease = maxf(ease - dt * cfg.gust_recover_rate, 0.0)
		over_s = 0.0


## True when the gust has lasted long enough to reef.
func want_reef(cfg: AutoConfig) -> bool:
	return over_s >= cfg.gust_reef_s


## The reef a squall ahead calls for (0, 1 or 2), tuck it in before the front arrives (ticket 17):
## a cell about to reach the boat (Squalls.incoming_boost) would push the TWS to `tws_kn` x
## (1 + its boost); that against the reef thresholds. The main's normal reef-in interval is skipped.
func squall_reef(physics: BoatPhysics, tws_kn: float, cfg: AutoConfig) -> int:
	var sq: Squalls = Squalls.main
	if sq == null or sq.cells.is_empty():
		return 0
	var boost: float = sq.incoming_boost(physics.pos, physics.heading, sq.config.reef_distance_m)
	if boost <= 0.0:
		return 0
	var peak: float = tws_kn * (1.0 + boost)
	if peak >= cfg.reef2_kn:
		return 2
	return 1 if peak >= cfg.reef1_kn else 0


## After a reef change: the next reef needs a new, full gust_reef_s.
func reefed() -> void:
	over_s = 0.0


func reset() -> void:
	ease = 0.0
	over_s = 0.0


func to_dict() -> Dictionary:
	return {"ease": ease, "over_s": over_s}


func from_dict(d: Dictionary) -> void:
	ease = float(d.get("ease", 0.0))
	over_s = float(d.get("over_s", 0.0))
