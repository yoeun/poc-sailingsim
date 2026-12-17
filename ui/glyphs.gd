class_name Glyphs
extends RefCounted
## Pad type detection and button glyphs. Glyphs are looked up from the action's current
## InputMap events (never hard-coded per action), so remapping changes them too.

const DIR := "res://ui/glyphs/"
const DEVICE_KEYBOARD := &"keyboard"
const DEVICE_XBOX := &"xbox"
const DEVICE_PLAYSTATION := &"playstation"
const DEVICE_DECK := &"deck"
const PS_WORDS: Array[String] = [
	"dualsense", "ps5", "ps4", "dualshock", "playstation", "wireless controller"
]

## Mouse buttons without a glyph picture (#77 lets them be bound).
const MOUSE_TEXT: Dictionary = {
	"mouse_left": "LMB", "mouse_middle": "MMB", "mouse_4": "M4", "mouse_5": "M5"
}
## Punctuation keys as their symbol, not their name (#135: the warp chip's "-" and "=").
const KEY_TEXT: Dictionary = {
	"key_minus": "-", "key_equal": "=", "key_comma": ",", "key_period": ".", "key_slash": "/"
}

static var _cache: Dictionary = {}


## &"deck", &"playstation" or &"xbox" from Input.get_joy_name(). On a Steam Deck every pad
## shows Deck glyphs, since Steam Input passes it through as one. Elsewhere (a Mac running
## Steam) Steam's virtual gamepad is an Xbox-style pad, not a Deck.
static func pad_kind(joy_name: String) -> StringName:
	var n: String = joy_name.to_lower()
	if FirstLaunchCard.is_deck() or n.contains("steam deck"):
		return DEVICE_DECK
	if n.contains("steam virtual"):
		return DEVICE_XBOX
	if n.contains("xbox"):  # "Xbox Wireless Controller" must not match "wireless controller"
		return DEVICE_XBOX
	for w: String in PS_WORDS:
		if n.contains(w):
			return DEVICE_PLAYSTATION
	return DEVICE_XBOX


## Glyph names for an action on a device kind (pad events for pads, key/mouse events for the
## keyboard), without duplicates.
static func names_for_action(action: StringName, device: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	if not InputMap.has_action(action):
		return out
	for ev: InputEvent in InputMap.action_get_events(action):
		var n: StringName = glyph_name(ev, device)
		if n != &"" and not out.has(n):
			out.append(n)
	return out


## The glyph name of one event for a device kind, or &"" when the event does not belong to
## that kind of device.
static func glyph_name(ev: InputEvent, device: StringName) -> StringName:
	var pad: bool = device != DEVICE_KEYBOARD
	if ev is InputEventJoypadButton:
		return _pad_button(ev as InputEventJoypadButton, device) if pad else &""
	if ev is InputEventJoypadMotion:
		return _pad_axis(ev as InputEventJoypadMotion, device) if pad else &""
	if pad:
		return &""
	if ev is InputEventKey:
		var k := ev as InputEventKey
		var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		return StringName("key_" + OS.get_keycode_string(code).to_lower().replace(" ", "_"))
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			return &"mouse_right"
		if mb.button_index == MOUSE_BUTTON_LEFT:
			return &"mouse_left"
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			return &"mouse_middle"
		if mb.button_index == MOUSE_BUTTON_XBUTTON1:
			return &"mouse_4"
		if mb.button_index == MOUSE_BUTTON_XBUTTON2:
			return &"mouse_5"
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			return &"mouse_wheel"
	return &""


## Text shown on a chip when there is no texture (e.g. a remapped key with no SVG).
static func fallback_text(glyph: StringName) -> String:
	var s: String = String(glyph)
	if MOUSE_TEXT.has(s):
		return MOUSE_TEXT[s]
	if KEY_TEXT.has(s):
		return KEY_TEXT[s]
	for p: String in ["key_", "xbox_", "deck_", "ps_"]:
		if s.begins_with(p):
			return s.substr(p.length()).to_upper()
	return s.to_upper()


## The texture for a glyph name, or null if there is none.
static func texture(glyph: StringName) -> Texture2D:
	if _cache.has(glyph):
		return _cache[glyph]
	var path: String = DIR + String(glyph) + ".svg"
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_cache[glyph] = tex
	return tex


static func _prefix(device: StringName) -> String:
	match device:
		DEVICE_PLAYSTATION:
			return "ps_"
		DEVICE_DECK:
			return "deck_"
	return "xbox_"


static func _pad_button(ev: InputEventJoypadButton, device: StringName) -> StringName:
	var ps: bool = device == DEVICE_PLAYSTATION
	var n: String = ""
	match ev.button_index:
		JOY_BUTTON_A:
			n = "cross" if ps else "a"
		JOY_BUTTON_B:
			n = "circle" if ps else "b"
		JOY_BUTTON_X:
			n = "square" if ps else "x"
		JOY_BUTTON_Y:
			n = "triangle" if ps else "y"
		JOY_BUTTON_LEFT_SHOULDER:
			n = "lb"
		JOY_BUTTON_RIGHT_SHOULDER:
			n = "rb"
		JOY_BUTTON_LEFT_STICK:
			n = "l3"
		JOY_BUTTON_RIGHT_STICK:
			n = "r3"
		JOY_BUTTON_BACK:
			n = "view"
		JOY_BUTTON_START:
			n = "menu"
		JOY_BUTTON_DPAD_UP:
			n = "dpad_up"
		JOY_BUTTON_DPAD_DOWN:
			n = "dpad_down"
		JOY_BUTTON_DPAD_LEFT:
			n = "dpad_left"
		JOY_BUTTON_DPAD_RIGHT:
			n = "dpad_right"
		_:
			return &""
	return StringName(_prefix(device) + n)


static func _pad_axis(ev: InputEventJoypadMotion, device: StringName) -> StringName:
	var n: String = ""
	match ev.axis:
		JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y:
			n = "lstick"
		JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y:
			n = "rstick"
		JOY_AXIS_TRIGGER_LEFT:
			n = "lt"
		JOY_AXIS_TRIGGER_RIGHT:
			n = "rt"
		_:
			return &""
	return StringName(_prefix(device) + n)
