class_name WindConfig
extends Resource
## Wind tuning: noise layer amplitudes and frequencies, ramp time, sail height.

@export var shift_amp_deg: float = 12.0  # persistent shift
@export var shift_freq_hz: float = 0.004
@export var osc_amp_deg: float = 5.0  # oscillation
@export var osc_freq_hz: float = 0.05
@export var swell_amp: float = 0.15  # speed swell, fraction
@export var swell_freq_hz: float = 0.006
@export var gust_amp: float = 0.35  # gusts, fraction, positive half only
@export var gust_freq_hz: float = 0.07  # tuning knob 0.02-0.10
@export var ramp_time_s: float = 90.0  # real seconds to move to a new target
@export var sail_height_m: float = 6.0

# Wind pattern (#120): drifting curl noise that varies the wind across the map.
@export var pattern_drift: float = 0.05  # drift speed, fraction of base speed
@export var pattern_small_size: float = 0.4  # small layer size, fraction of the large one
@export var pattern_weights: Vector2 = Vector2(0.88, 0.48)  # large, small layer
@export var pattern_small_drift: float = 1.7  # small layer drift, times the large one
@export var pattern_small_evolve: float = 2.1  # small layer evolution rate, times the large one
@export var pattern_phase_per_life: float = 0.62  # noise phase moved in one pattern life
@export var pattern_min_factor: float = 0.5  # lowest speed factor the pattern gives
@export var pattern_fade_s: float = 300.0  # crossfade between patterns, wind seconds

# Islands (#120): the flow around the shores and the swirls behind them (IslandFlow).
@export var shore_strength: float = 0.55  # bend at a high shore, fraction of the local wind
@export var shore_radius_k: float = 1.15  # radius the air flows around, times the island's
@export var shore_reach: float = 5.0  # the bend ends at this many of those radii
@export var shore_ease_from: float = 4.0  # and eases to nothing from this many
@export var island_full_height_m: float = 70.0  # peak height that gives an island full weight
@export var island_min_weight: float = 0.2  # weight of the lowest islands
@export var island_small_radius_m: float = 200.0  # islands up to this radius weigh less:
@export var island_small_factor: float = 0.6  # their weight factor
@export var island_fade_from_m: float = 200.0  # no island flow within this distance of a harbour
@export var island_fade_to_m: float = 400.0  # full island flow from this distance
## #120: the same for an anchorage, smaller (the boat swings on its rode), so a lee's swirls show.
@export var anchorage_fade_from_m: float = 80.0
@export var anchorage_fade_to_m: float = 200.0
@export var swirl_strength: float = 0.62  # top speed of a swirl, fraction of base speed
@export var swirl_min_weight: float = 0.25  # lighter islands shed no swirls
@export var swirl_along: float = 1.75  # distance downwind, island radii
@export var swirl_across: float = 0.62  # distance from the centre line, island radii
@export var swirl_core_k: float = 0.55  # radius of the top speed, island radii
@export var swirl_core_min_m: float = 110.0  # and at least this
@export var swirl_vary: float = 0.6  # the strength varies by this fraction
@export var swirl_along_wander: float = 0.45  # the place wanders by this, island radii
@export var swirl_across_wander: float = 0.18
@export var swirl_strength_period_s: float = 1500.0  # wind seconds
@export var swirl_along_period_s: float = 2160.0
@export var swirl_across_period_s: float = 1500.0
@export var swirl_turn_deg_s: float = 0.15  # the swirls follow the main wind's direction at this rate
@export var wind_limit_gain: float = 0.6  # top speed of all this: 1 + this × along
