class_name ChannelChecker
extends SkillChecker
## Red right returning (ticket 37, spec 34.1 K6/C3). Watches the lateral marks (Channels): a
## mark is passed when the boat has come within PASS_M of it and its relative bearing then
## crosses the beam from forward to abaft; the side is Channels.pass_side at that moment and the
## direction (returning or leaving) the boat's velocity along the channel line. Every pass emits
## mark_passed.
## - Cruise (mode logbook; the Logbook, ticket 42, runs one): a wrong side while the player
##   steers (auto-sail off, or its helm handed over: HoveToChecker.by_hand) shows a warning; a
##   whole channel run by hand (every lateral mark of it passed in order, in one direction, each
##   on its correct side) ticks the logbook's "channel" skill. The checker keeps running after
##   the tick (the warnings go on).
## - Learn (K6, C3, ticket 64): channel_id names the channel; the first wrong side on it fails the
##   lesson, a correct run by hand completes channel_step.
## The boat comes from `physics` / `autopilot` when set, else from `world` (World.boat() or a
## PlayerBoat).

signal mark_passed(mark: MarkData, correct: bool)
signal channel_run(channel: StringName)  # a whole channel run correctly by hand

enum Near { AHEAD, ABAFT, DONE }

const SKILL_ID: StringName = &"channel"
const PASS_M: float = 60.0  # the mark counts once the boat has come this close
const RELEASE_M: float = 80.0  # ... and is forgotten (may be passed again) beyond this

var channel_id: StringName  # empty = watch every channel (Cruise)
var physics: BoatPhysics  # optional: set instead of a world
var autopilot: Autopilot  # null = always by hand
var channel_step: int = -1
## Every pass: { id, channel, correct, returning, by_hand, t } (tests, the quality report).
var passes: Array[Dictionary] = []
var wrong: int = 0
var runs: Array[StringName] = []  # channels run correctly by hand, in order

var _near: Dictionary = {}  # mark id -> Near
var _runs: Dictionary = {}  # channel id -> { returning, order, ids: Dictionary, good: bool }


func _setup() -> void:
	if channel_id != &"":
		channel_step = add_step("SKILL_CHANNEL_STEP", [channel_name(channel_id)])
	else:
		channel_step = add_step("SKILL_CHANNEL_ANY_STEP")


func _tick(_dt: float) -> void:
	var p: BoatPhysics = physics
	var ap: Autopilot = autopilot
	if p == null:
		var b: Node = _boat()
		if b == null:
			return
		p = b.get(&"physics") as BoatPhysics
		ap = b.get(&"autopilot") as Autopilot
		if p == null:
			return
	var fwd: Vector2 = p.forward()
	for m: MarkData in Channels.lateral_marks():
		var d: Vector2 = m.position - p.pos
		var d2: float = d.length_squared()
		if d2 > RELEASE_M * RELEASE_M:
			_near.erase(m.id)
			continue
		var ahead: bool = d.dot(fwd) > 0.0
		if not _near.has(m.id):
			if d2 <= PASS_M * PASS_M:
				_near[m.id] = Near.AHEAD if ahead else Near.ABAFT
			continue
		var st: int = int(_near[m.id])
		if st == Near.AHEAD and not ahead:
			_near[m.id] = Near.DONE
			_passed(m, p, ap)
		elif st == Near.ABAFT and ahead:
			_near[m.id] = Near.AHEAD


func _passed(m: MarkData, p: BoatPhysics, ap: Autopilot) -> void:
	var v: Vector2 = p.world_velocity()
	if v.length_squared() < 1e-4:
		v = p.forward()
	var returning: bool = v.dot(Channels.inward(m)) >= 0.0
	var side: int = Channels.pass_side(m.position, p.pos, p.heading)
	var correct: bool = side == Channels.correct_side(m, returning)
	var hand: bool = HoveToChecker.by_hand(ap)
	(
		passes
		. append(
			{
				"id": m.id,
				"channel": m.channel_id,
				"correct": correct,
				"returning": returning,
				"by_hand": hand,
				"t": elapsed,
			}
		)
	)
	if not correct:
		wrong += 1
	mark_passed.emit(m, correct)
	if not correct:
		if mode == &"logbook" and hand:
			Events.message.emit(wrong_side_text(m, returning), &"warning")
		elif mode != &"logbook" and channel_id != &"" and m.channel_id == channel_id:
			fail_now("SKILL_CHANNEL_FAIL", [mark_text(m), advice(m, returning)])
			return
	_track_run(m, returning, correct and hand)


## Follows one run per channel: it starts at the seaward pair (returning) or the innermost
## (leaving), goes on pair by pair, and counts when every lateral mark of the channel is in it.
func _track_run(m: MarkData, returning: bool, good: bool) -> void:
	var id: StringName = m.channel_id
	var marks: Array[MarkData] = Channels.channel_marks(id)
	if marks.is_empty():
		return
	var first: int = marks[0].channel_order if returning else marks[-1].channel_order
	var step: int = 1 if returning else -1
	var run: Dictionary = _runs.get(id, {})
	var goes_on: bool = (
		not run.is_empty()
		and bool(run["returning"]) == returning
		and not (run["ids"] as Dictionary).has(m.id)
	)
	if goes_on and m.channel_order != int(run["order"]):
		goes_on = m.channel_order == int(run["order"]) + step and _order_done(run, marks)
	if not goes_on:
		if m.channel_order != first:
			_runs.erase(id)
			return
		run = {"returning": returning, "order": first, "ids": {}, "good": true}
	(run["ids"] as Dictionary)[m.id] = true
	run["order"] = m.channel_order
	run["good"] = bool(run["good"]) and good
	_runs[id] = run
	if (run["ids"] as Dictionary).size() < marks.size():
		return
	_runs.erase(id)
	if bool(run["good"]):
		_run_done(id)


## Every mark of the run's current order is in the run.
static func _order_done(run: Dictionary, marks: Array[MarkData]) -> bool:
	for mk: MarkData in marks:
		if mk.channel_order == int(run["order"]) and not (run["ids"] as Dictionary).has(mk.id):
			return false
	return true


func _run_done(id: StringName) -> void:
	runs.append(id)
	channel_run.emit(id)
	if mode == &"logbook":
		LearnProgress.tick_skill(SKILL_ID)
	elif channel_id == &"" or id == channel_id:
		complete_step(channel_step)


## "Wrong side of the red nun 2: keep red to starboard when returning".
static func wrong_side_text(m: MarkData, returning: bool) -> String:
	return (
		TranslationServer.translate("MSG_CHANNEL_WRONG_SIDE") % [mark_text(m), advice(m, returning)]
	)


## "red nun 2" (the mark's name in running text).
static func mark_text(m: MarkData) -> String:
	return NavUtil.mark_name(m.kind, m.label).to_lower()


## "keep red to starboard when returning" and the other three.
static func advice(m: MarkData, returning: bool) -> String:
	var red: bool = m.kind == MarkData.Kind.RED_NUN
	var key: String = (
		"CHANNEL_KEEP_%s_%s" % ["RED" if red else "GREEN", "IN" if returning else "OUT"]
	)
	return TranslationServer.translate(key)


## "Blue Lagoon pass", "Port Calder entrance", "Palm Cay approach": the channel's island and
## kind (an id that is no "<island>_<kind>" of the region: the id itself).
static func channel_name(id: StringName) -> String:
	var r: RegionData = Seabed.region
	var s: String = String(id)
	for suffix: String in ["pass", "entrance", "approach"]:
		if s.ends_with("_" + suffix):
			var isl: IslandData = r.island(StringName(s.trim_suffix("_" + suffix))) if r else null
			if isl != null:
				return (
					TranslationServer.translate("CHANNEL_" + suffix.to_upper()) % isl.display_name
				)
	return s.capitalize()


func _boat() -> Node:
	if world == null:
		return null
	if world.get(&"physics") is BoatPhysics:  # a PlayerBoat (or a test's stand-in)
		return world
	if not world.has_method(&"boat"):
		return null
	return world.call(&"boat") as Node
