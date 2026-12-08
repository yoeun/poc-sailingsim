class_name InputSetup
extends RefCounted
## Builds the InputMap from InputMapTable (defaults), then applies the player's rebinding from
## user://settings.cfg section [controls] (ticket 52): key "pad/<action>" or "keys/<action>",
## value an event description (Remap.to_dict). A rebinding replaces that list's default events
## of the action (gamepad: buttons, triggers, D-pad; keyboard: keys and mouse buttons).

const OVERRIDE_SECTION := "controls"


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


## Replaces the events of every rebound action. Unknown actions and malformed values are ignored.
static func apply_overrides() -> void:
	var cfg := ConfigFile.new()
	if Settings.cfg != null:
		cfg = Settings.cfg
	elif cfg.load(Settings.PATH) != OK:
		return
	if not cfg.has_section(OVERRIDE_SECTION):
		return
	for r: Dictionary in InputMapTable.rows():
		var action: StringName = r["action"]
		if not InputMap.has_action(action):
			continue
		var pad: InputEvent = _override(cfg, action, &"pad")
		var keys: InputEvent = _override(cfg, action, &"keys")
		if pad == null and keys == null:
			continue
		InputMap.action_erase_events(action)
		if pad != null:
			InputMap.action_add_event(action, pad)
		else:
			for ev: InputEvent in r["pad"]:
				InputMap.action_add_event(action, ev)
		if keys != null:
			InputMap.action_add_event(action, keys)
		else:
			for ev: InputEvent in r["keys"]:
				InputMap.action_add_event(action, ev)


## Defaults plus overrides: the whole InputMap as the player has it.
static func apply_all() -> void:
	apply_defaults()
	apply_overrides()


static func _override(cfg: ConfigFile, action: StringName, list: StringName) -> InputEvent:
	var key: String = String(list) + "/" + String(action)
	if not cfg.has_section_key(OVERRIDE_SECTION, key):
		return null
	return Remap.from_dict(cfg.get_value(OVERRIDE_SECTION, key, {}))
