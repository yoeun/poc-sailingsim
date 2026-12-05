class_name InputSetup
extends RefCounted
## Builds the InputMap from InputMapTable (defaults), then applies the player's remapping from
## user://settings.cfg section [input] (key = action name, value = Array of InputEvent).

const OVERRIDE_SECTION := "input"


## Creates every action of the table with its default events; replaces any existing events.
static func apply_defaults() -> void:
	for r: Dictionary in InputMapTable.rows():
		var action: StringName = r["action"]
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
		else:
			InputMap.add_action(action)
		InputMap.action_set_deadzone(action, float(r["deadzone"]))
		for ev: InputEvent in r["pad"]:
			InputMap.action_add_event(action, ev)
		for ev: InputEvent in r["keys"]:
			InputMap.action_add_event(action, ev)


## Replaces the events of every remapped action. Unknown actions and non-event values are ignored.
static func apply_overrides() -> void:
	var cfg := ConfigFile.new()
	if Settings.cfg != null:
		cfg = Settings.cfg
	elif cfg.load(Settings.PATH) != OK:
		return
	if not cfg.has_section(OVERRIDE_SECTION):
		return
	for key: String in cfg.get_section_keys(OVERRIDE_SECTION):
		var action := StringName(key)
		if not InputMap.has_action(action):
			continue
		var events: Variant = cfg.get_value(OVERRIDE_SECTION, key, [])
		if not events is Array:
			continue
		InputMap.action_erase_events(action)
		for ev: Variant in events:
			if ev is InputEvent:
				InputMap.action_add_event(action, ev as InputEvent)
