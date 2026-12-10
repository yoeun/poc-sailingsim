class_name LogbookRow
extends Resource
## One row of the Cruise skills logbook (#72): a coastal-cruising skill, its one-line
## description, the checker that notices it in Cruise and the Learn lesson that teaches it. Rows
## live in data/logbook.tres (LogbookData).

@export var id: StringName  # the LearnProgress skill id, e.g. &"heave_to"
@export var title_key: String  # tr key, e.g. "LOGBOOK_HEAVE_TO"
@export var description_key: String  # tr key of the one-line description
## extends SkillChecker; Logbook runs it in Cruise (mode logbook). Null when another system runs
## the rule (the crew-overboard practice, MobPractice) or the row is not available yet.
@export var checker: Script
@export var lesson_id: StringName  # the Learn lesson "Practise in Learn" opens, e.g. &"C7"
## false: the feature is not built yet; the row shows greyed with "Coming later" (#85 and #86
## flip boat_checks and emergencies).
@export var available: bool = true
