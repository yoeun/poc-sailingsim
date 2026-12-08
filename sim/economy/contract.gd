class_name Contract
extends RefCounted
## A delivery contract (ticket 24): carry `qty` units of `good` from one dock to another by the
## deadline. Offered at a market dock (rolled once per game day), accepted into Economy.active.

var id: StringName
var from_dock: StringName
var to_dock: StringName
var good: StringName
var qty: int = 0
var pay: float = 0.0  # whole dollars
var distance_m: float = 0.0
## The time allowed (game s) from accepting: the trip at contract_speed_kn × contract_slack.
var allowed_game_s: float = 0.0
var before_dark: bool = false
var sunset_game_time: float = 0.0  # before-dark contracts: the deadline (that day's sunset)
var day_rolled: int = 0
var deadline: float = -1.0  # game time; set on accept


## The deadline if accepted at game time `now`.
func deadline_if_accepted(now: float) -> float:
	return sunset_game_time if before_dark else now + allowed_game_s


func to_dict() -> Dictionary:
	return {
		"id": String(id),
		"from": String(from_dock),
		"to": String(to_dock),
		"good": String(good),
		"qty": qty,
		"pay": pay,
		"distance_m": distance_m,
		"allowed_game_s": allowed_game_s,
		"before_dark": before_dark,
		"sunset_game_time": sunset_game_time,
		"day_rolled": day_rolled,
		"deadline": deadline,
	}


static func from_dict(d: Dictionary) -> Contract:
	var c := Contract.new()
	c.id = StringName(str(d.get("id", "")))
	c.from_dock = StringName(str(d.get("from", "")))
	c.to_dock = StringName(str(d.get("to", "")))
	c.good = StringName(str(d.get("good", "")))
	c.qty = int(d.get("qty", 0))
	c.pay = float(d.get("pay", 0.0))
	c.distance_m = float(d.get("distance_m", 0.0))
	c.allowed_game_s = float(d.get("allowed_game_s", 0.0))
	c.before_dark = bool(d.get("before_dark", false))
	c.sunset_game_time = float(d.get("sunset_game_time", 0.0))
	c.day_rolled = int(d.get("day_rolled", 0))
	c.deadline = float(d.get("deadline", -1.0))
	return c
