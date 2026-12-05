class_name SkipTimePage
extends MenuList
## Pause menu > Skip time (ticket 14): one row per TimeConfig.skip_targets with its computed
## time ("Sunset (18:11)"); choosing one closes the menu and runs the skip (World.start_skip).

const LABEL_KEYS: Dictionary = {
	&"sunrise": "SKIP_SUNRISE",
	&"midday": "SKIP_MIDDAY",
	&"sunset": "SKIP_SUNSET",
	&"nightfall": "SKIP_NIGHTFALL",
	&"dawn": "SKIP_DAWN",
}

var world: Node  # World: start_skip(kind)


func _init(w: Node = null) -> void:
	super()
	world = w
	name = "SkipTimePage"


func title_key() -> String:
	return "PAUSE_SKIP_TIME"


func build() -> void:
	clear()
	var targets: Array[StringName] = Clock.config.skip_targets
	for kind: StringName in targets:
		var action: Callable = Callable()
		if world != null:
			action = Callable(world, &"start_skip").bind(kind)
		add_button(kind, label_for(kind, Clock.game_time), action)


## "Sunset (18:11)": the row's text for the next event of this kind after game time now.
static func label_for(kind: StringName, now: float) -> String:
	var t: float = SunCalc.next_event_game_time(now, kind)
	var key: String = String(LABEL_KEYS.get(kind, "SKIP_MIDDAY"))
	return TranslationServer.translate(key) % ClockPill.hhmm(fposmod(t / 3600.0, 24.0))
