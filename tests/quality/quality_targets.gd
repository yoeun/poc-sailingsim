class_name QualityTargets
extends Resource
## Ticket 68: the quality loop's judge settings and behaviour targets. tools/quality/metrics.py
## computes each target's metric from the telemetry of its scenario (some also read the other
## scenarios listed in `uses`) and checks min <= value <= max. Tighten a target here when
## Yoeun disagrees with a result; never loosen one without a note in the ticket.

@export var judge_model: String = "claude-sonnet-5-5"
@export var min_line_score: int = 3
@export var min_ticket_average: float = 4.0
## Ticket 68's revised gate (68 Decisions, ticket 71): rubric line -> the art-pass ticket that
## owns it. Until that ticket is done the line is scored and reported but does not gate.
@export var deferred_lines: Dictionary = {
	"Water": 72, "Wake and spray": 73, "Boat details": 73, "Wildlife": 74, "First person": 75
}
## The min_ticket_average rule applies only once every ticket here is done.
@export var average_rule_after: Array[int] = [72, 73, 74, 75]
@export var max_judge_frames_per_scenario: int = 16
## { id, ticket, scenario, metric, min, max, tolerance, unit, text, uses: Array (optional) }.
## tolerance: a baseline regression flag when the value moves more than this (5% of max - min).
@export var targets: Array[Dictionary] = []
