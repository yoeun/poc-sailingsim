extends RefCounted
## Test helper: an ideal sail trimmer and a PD helm, run every sub-step through
## BoatPhysics.external_forces (it adds no force).

const MAIN_AOA_DEG: float = 15.0
const JIB_AOA_DEG: float = 14.0
const HELM_P: float = 1.3
const HELM_D: float = 1.6

var target_heading: float = 0.0
var trim_sheets: bool = true
var helm: bool = true


func attach(bp: BoatPhysics) -> void:
	bp.set_meta("test_trimmer", self)  # the Callable alone does not keep the trimmer alive
	bp.external_forces.append(_apply)


## Heading (rad) that puts the true wind at twa_deg (+ = from starboard) for wind from `from`.
static func heading_for_twa(from: float, twa_deg: float) -> float:
	return wrapf(from - deg_to_rad(twa_deg), 0.0, TAU)


func _apply(bp: BoatPhysics, _water: Vector2) -> Vector4:
	if trim_sheets:
		var b: float = absf(rad_to_deg(bp.awa))
		var cfg: BoatConfig = bp.cfg
		bp.main_sheet = clampf(
			(b - MAIN_AOA_DEG - cfg.main_sheet_min_deg) / cfg.main_sheet_range_deg, 0.0, 1.0
		)
		bp.jib_sheet = clampf(
			(b - JIB_AOA_DEG - cfg.jib_sheet_min_deg) / cfg.jib_sheet_range_deg, 0.0, 1.0
		)
	if helm:
		var err: float = angle_difference(target_heading, bp.heading)
		var lim: float = deg_to_rad(bp.cfg.rudder_max_deg)
		bp.rudder_target = clampf(-HELM_P * err - HELM_D * bp.yaw_rate, -lim, lim)
	return Vector4.ZERO
