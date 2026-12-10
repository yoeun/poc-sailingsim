class_name LessonChecker
extends SkillChecker
## Issue #89: helpers every lesson checker shares (learn/checkers/lessons/): the boat's parts from
## the World, wind and speeds in knots and degrees, and distances.

const KN: float = 0.514444


func boat() -> PlayerBoat:
	if world == null or not world.has_method(&"boat"):
		return null
	return world.call(&"boat") as PlayerBoat


func physics() -> BoatPhysics:
	var b: PlayerBoat = boat()
	return b.physics if b != null else null


## The lesson's runner (also during _setup(), before World.lesson_runner is assigned).
func runner() -> LessonRunner:
	if world == null:
		return null
	var r: LessonRunner = world.get(&"lesson_runner") as LessonRunner
	return r if r != null else world.get_node_or_null(^"LessonRunner") as LessonRunner


func stw_kn() -> float:
	var p: BoatPhysics = physics()
	return p.stw / KN if p != null else 0.0


func sog_kn() -> float:
	var p: BoatPhysics = physics()
	return p.sog / KN if p != null else 0.0


## True wind angle in degrees (+ = wind over starboard).
func twa_deg() -> float:
	var p: BoatPhysics = physics()
	return rad_to_deg(p.twa) if p != null else 0.0


func pos() -> Vector2:
	var p: BoatPhysics = physics()
	return p.pos if p != null else Vector2.ZERO


## Both sails trimmed (LearnMath.trim_ok).
func trim_held() -> bool:
	var p: BoatPhysics = physics()
	return p != null and LearnMath.trim_ok(p, &"main") and LearnMath.trim_ok(p, &"jib")


func show_hint(key: String) -> void:
	hint.emit(key)
