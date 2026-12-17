class_name QualityTargets
extends Resource
## Issue #93: the quality loop's judge settings and behaviour targets. tools/quality/metrics.py
## computes each target's metric from the telemetry of its scenario (some also read the other
## scenarios listed in `uses`) and checks min <= value <= max. Tighten a target here when
## Yoeun disagrees with a result; never loosen one without a note in the ticket.

@export var judge_model: String = "claude-sonnet-5-5"
@export var min_line_score: int = 3
@export var min_issue_average: float = 4.0
## Rubric line -> the GitHub issue (an art pass) that owns it. Until that issue is done the line
## is scored and reported but does not gate.
@export var deferred_lines: Dictionary = {"First person": 6, "Telltale view": 6}
## The min_issue_average rule applies only once every issue here is done.
@export var average_rule_after: Array[int] = [6]
@export var max_judge_frames_per_scenario: int = 16
## { id, issue (GitHub issue number, 0 = none), scenario, metric, min, max, tolerance, unit,
## text, uses: Array (optional) }.
## tolerance: a baseline regression flag when the value moves more than this (5% of max - min).
@export var targets: Array[Dictionary] = []
