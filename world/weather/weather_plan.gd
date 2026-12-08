class_name WeatherPlan
extends RefCounted
## The weather of the next game day (ticket 13), rolled ahead from the seed so the forecast
## (ticket 40) can show it and a save reproduces it. Each step is one TimeConfig
## weather_step_game_h block: { "at_game_time": float, "kind": StringName,
## "wind_from_deg": float }.
##
## Markov roll from the previous kind: a jump (p_jump) to a kind drawn from the mix; otherwise a
## move of one rung up or down the ladder (sunny ... hurricane) or a stay. The rung move is a
## Metropolis-Hastings step towards the mix: up or down half each (the one way at an end of the
## ladder), accepted with min(1, mix ratio x proposal ratio), else a stay. The share of rolls
## that try a rung move is set so that the stay rate is p_stay over the long run, and the long
## run frequency of each kind is the mix. (A plain 50/50 walk would settle near 16/27/21/17/13/6
## percent whatever the mix: hurricanes six times too often and sunny half as often.)

const ORDER: Array[StringName] = [
	&"sunny", &"partly_cloudy", &"cloudy", &"rain", &"stormy", &"hurricane"
]
const HURRICANE: StringName = &"hurricane"
const STORMY: StringName = &"stormy"
const CONFIG_PATH := "res://data/weather/weather_config.tres"  # tuning; regions set mix, wind
const DAY_S: float = 86400.0

## The next steps, earliest first (Weather keeps config.plan_steps of them).
var steps: Array[Dictionary] = []
var rng: RandomNumberGenerator
var config: WeatherConfig
var seed_value: int = 0
var mix: PackedFloat32Array = PackedFloat32Array()  # by ORDER index, sums to 1
var prevailing_from_deg: float = 75.0
var stay_p: float = 0.6  # a roll that is neither a jump nor a rung attempt
var rung_p: float = 0.35  # a roll that tries a rung move
## Ticket 41: Learn never has hurricanes (a rolled one becomes Stormy, as in the first days).
var no_hurricanes: bool = false


func _init(seed_in: int) -> void:
	seed_value = seed_in
	rng = RandomNumberGenerator.new()
	rng.seed = seed_in
	configure(load(CONFIG_PATH) as WeatherConfig)


## Sets the tuning; a non-empty region_mix (RegionData.weather_mix) replaces the config's mix,
## a finite prevailing_deg its prevailing direction.
func configure(
	cfg: WeatherConfig, region_mix: Dictionary = {}, prevailing_deg: float = NAN
) -> void:
	config = cfg if cfg != null else WeatherConfig.new()
	var m: Dictionary = region_mix if not region_mix.is_empty() else config.mix
	prevailing_from_deg = (
		prevailing_deg if is_finite(prevailing_deg) else config.prevailing_from_deg
	)
	mix.resize(ORDER.size())
	var total: float = 0.0
	for i in ORDER.size():
		var w: float = maxf(0.0, float(m.get(ORDER[i], m.get(String(ORDER[i]), 0.0))))
		mix[i] = w
		total += w
	for i in ORDER.size():
		mix[i] = mix[i] / total if total > 0.0 else 1.0 / float(ORDER.size())
	var sq: float = 0.0
	for w: float in mix:
		sq += w * w
	var acc: float = _mean_acceptance()
	var want_moves: float = 1.0 - config.p_stay - config.p_jump * (1.0 - sq)
	rung_p = clampf(want_moves / acc, 0.0, 1.0 - config.p_jump) if acc > 0.0 else 0.0
	stay_p = 1.0 - config.p_jump - rung_p


static func index_of(kind: StringName) -> int:
	return maxi(0, ORDER.find(kind))


static func day_of(game_time: float) -> int:
	return int(game_time / DAY_S) + 1


## One Markov step from prev_kind for the block starting at at_game_time (in game day `day`).
func roll_next(prev_kind: StringName, at_game_time: float, day: int) -> Dictionary:
	var i: int = index_of(prev_kind)
	var j: int = i
	var r: float = rng.randf()
	if r < config.p_jump:
		j = _pick_by_mix()
	elif r < config.p_jump + rung_p:
		var to: int = _propose(i)
		if rng.randf() < _acceptance(i, to):
			j = to
	var kind: StringName = ORDER[j]
	if kind == HURRICANE and (no_hurricanes or day <= config.no_hurricane_days):
		kind = STORMY
	var drift: float = rng.randf_range(-config.dir_drift_deg, config.dir_drift_deg)
	return {
		"at_game_time": at_game_time,
		"kind": kind,
		"wind_from_deg": fposmod(prevailing_from_deg + drift, 360.0),
	}


## Rolls config.plan_steps steps after prev_kind, the first at first_at (game s).
func fill(prev_kind: StringName, first_at: float, step_s: float) -> void:
	steps.clear()
	var prev: StringName = prev_kind
	for k in config.plan_steps:
		var at: float = first_at + float(k) * step_s
		var s: Dictionary = roll_next(prev, at, day_of(at))
		steps.append(s)
		prev = s["kind"]


## Rolls one more step after the last one and returns it.
func append_next(step_s: float, fallback_kind: StringName, fallback_at: float) -> Dictionary:
	var prev: StringName = fallback_kind
	var at: float = fallback_at
	if not steps.is_empty():
		prev = steps[-1]["kind"]
		at = float(steps[-1]["at_game_time"]) + step_s
	var s: Dictionary = roll_next(prev, at, day_of(at))
	steps.append(s)
	return s


## What ticket 40 shows: the plan from from_step on, where each block has a seeded
## forecast_off_chance of showing one rung off (never a hurricane: those are always forecast
## right, and never a false one).
func forecast(from_step: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in range(maxi(0, from_step), steps.size()):
		out.append(forecast_step(steps[k]))
	return out


## The forecast of one plan step (a copy): one rung off with the seeded forecast_off_chance,
## the roll keyed on the seed and the step's game time, so a block always shows the same.
func forecast_step(step: Dictionary) -> Dictionary:
	var s: Dictionary = step.duplicate()
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed_value, roundi(float(s["at_game_time"]))])
	var i: int = index_of(s["kind"])
	if r.randf() < config.forecast_off_chance and s["kind"] != HURRICANE:
		var up: bool = i == 0 or (r.randf() < 0.5 and i < ORDER.size() - 2)
		s["kind"] = ORDER[i + 1 if up else i - 1]
	return s


func to_dict() -> Dictionary:
	var out: Array = []
	for s: Dictionary in steps:
		out.append(
			{
				"at_game_time": s["at_game_time"],
				"kind": String(s["kind"]),
				"wind_from_deg": s["wind_from_deg"]
			}
		)
	# The state as text: a 64-bit integer does not survive JSON as a number.
	return {"seed": str(seed_value), "rng_state": str(rng.state), "steps": out}


func from_dict(d: Dictionary) -> void:
	seed_value = int(str(d.get("seed", seed_value)))
	rng.seed = seed_value
	rng.state = int(str(d.get("rng_state", rng.state)))
	steps.clear()
	for s: Dictionary in d.get("steps", []):
		(
			steps
			. append(
				{
					"at_game_time": float(s["at_game_time"]),
					"kind": StringName(str(s["kind"])),
					"wind_from_deg": float(s["wind_from_deg"]),
				}
			)
		)


func _pick_by_mix() -> int:
	var r: float = rng.randf()
	var acc: float = 0.0
	for i in mix.size():
		acc += mix[i]
		if r < acc:
			return i
	return mix.size() - 1


## The rung a move from i proposes: one way at an end of the ladder, else up or down.
func _propose(i: int) -> int:
	if i == 0:
		return 1
	if i == ORDER.size() - 1:
		return i - 1
	return i + 1 if rng.randf() < 0.5 else i - 1


static func _proposal(i: int, j: int) -> float:
	if absi(i - j) != 1:
		return 0.0
	return 1.0 if i == 0 or i == ORDER.size() - 1 else 0.5


func _acceptance(i: int, j: int) -> float:
	var forward: float = mix[i] * _proposal(i, j)
	if forward <= 0.0:
		return 1.0
	return minf(1.0, mix[j] * _proposal(j, i) / forward)


## Share of rung attempts accepted over the long run (kinds weighted by the mix).
func _mean_acceptance() -> float:
	var acc: float = 0.0
	for i in ORDER.size():
		for j: int in [i - 1, i + 1]:
			if j >= 0 and j < ORDER.size():
				acc += mix[i] * _proposal(i, j) * _acceptance(i, j)
	return acc
