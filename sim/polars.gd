class_name Polars
extends RefCounted
## Target boat speeds (kn) by true wind speed and angle of the default boat type (ticket 86:
## the table lives in the type's PolarTable, data/boats/<id>_polar.tres). Never used by the
## physics; used by the HUD, traffic and tests. Auto-sail reads its own boat's table.


## The default boat type's polar table.
static func table() -> PolarTable:
	return BoatTypes.default_type().polar


static func speed_kn(tws_kn: float, twa_deg: float) -> float:
	return table().speed_kn(tws_kn, twa_deg)


## Degrees; the angle of best speed x cos(twa) over 30..90 in 1 degree steps.
static func best_upwind_twa(tws_kn: float) -> float:
	return table().best_upwind_twa(tws_kn)


## Degrees; the angle of best -speed x cos(twa) over 90..180 in 1 degree steps.
static func best_downwind_twa(tws_kn: float) -> float:
	return table().best_downwind_twa(tws_kn)
