extends Node
## Polar probe (issue #7): sails a boat type's BoatPhysics with the ideal trimmer and a PD helm in
## flat water and steady wind, over a grid of true wind speeds and angles, and prints the steady
## speed (mean of the last 60 s of 240 s) and heel. The numbers are the raw material of the type's
## polar table (data/boats/<id>_polar.tres), which is then smoothed by hand. Not part of check.sh:
##   godot --headless --path . res://tools/polar_probe.tscn -- --type=daysailer26 [--reef1=14 --reef2=19]
## --reef1/--reef2: the TWS (kn) from which the probe reefs once / twice (default: the type's auto
## settings). --tws=6,12 and --twa=48,90: only these rows and angles.
## Prints a CSV-like table: tws, twa, speed_kn, heel_deg, helm_deg.

const Trimmer = preload("res://tests/helpers/test_trimmer.gd")
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const RUN_S: float = 240.0
const TAIL_S: float = 60.0
const TWS_KN: Array[float] = [6.0, 8.0, 10.0, 12.0, 16.0, 20.0]
const TWA_DEG: Array[float] = [
	36.0, 40.0, 44.0, 48.0, 52.0, 56.0, 60.0, 90.0, 120.0, 135.0, 150.0, 165.0, 180.0
]


func _ready() -> void:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var type: BoatType = BoatTypes.get_type(StringName(String(args.get("type", "sloop32"))))
	var auto: AutoConfig = type.auto_config(load(Autopilot.CONFIG_PATH) as AutoConfig)
	var reef1: float = float(args.get("reef1", auto.reef1_kn))
	var reef2: float = float(args.get("reef2", auto.reef2_kn))
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	print("type %s reef1 %.1f reef2 %.1f" % [type.id, reef1, reef2])
	print("tws,twa,speed_kn,heel_deg,helm_deg,reef")
	var tws_list: Array[float] = _list(args, "tws", TWS_KN)
	var twa_list: Array[float] = _list(args, "twa", TWA_DEG)
	for tws: float in tws_list:
		var reef: int = 2 if tws >= reef2 else (1 if tws >= reef1 else 0)
		for twa: float in twa_list:
			var r: Array[float] = _run(type, tws, twa, reef)
			print("%.0f,%.0f,%.2f,%.1f,%.1f,%d" % [tws, twa, r[0], r[1], r[2], reef])
	get_tree().quit(0)


func _list(args: Dictionary, key: String, all: Array[float]) -> Array[float]:
	if not args.has(key):
		return all
	var out: Array[float] = []
	for x: String in String(args[key]).split(","):
		out.append(float(x))
	return out


func _run(type: BoatType, tws: float, twa: float, reef: int) -> Array[float]:
	Wind.main = Wind.new(7, 0.0, tws * KN, 0.0)
	var bp := BoatPhysics.new(type.physics)
	bp.boat_type = type
	var tr := Trimmer.new()
	tr.target_heading = Trimmer.heading_for_twa(0.0, twa)
	tr.attach(bp)
	bp.heading = tr.target_heading
	bp.reef = reef
	bp.u = 0.8 * type.polar.speed_kn(tws, twa) * KN
	var n: int = roundi(RUN_S / DT)
	var tail: int = roundi(TAIL_S / DT)
	var sp: float = 0.0
	var heel: float = 0.0
	var helm: float = 0.0
	for i in n:
		bp.step(DT)
		if i >= n - tail:
			sp += bp.sog / KN
			heel += rad_to_deg(bp.heel)
			helm += rad_to_deg(bp.rudder)
	var f: float = 1.0 / float(tail)
	return [sp * f, absf(heel * f), -helm * f]
