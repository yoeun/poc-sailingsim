class_name ResourceEditor
extends VBoxContainer
## Debug (ticket 67): a generic live editor for any Resource, one row per exported script
## property. Edits write straight into the live instance the game systems hold, so a change
## takes effect on their next read (next physics step). Supported: float, int, bool, String,
## StringName, Array[float] / Array[int] / PackedFloat32Array / PackedInt32Array ("a, b, c"),
## Array[StringName] ("a, b"), PackedVector2Array ("x:y, x:y") and Array[Vector3]
## ("x:y:z, …"). Other types show read-only. Scripts (the quality loop, tests) can drive it
## without the UI through set_value(), set_text() and get_text().

signal changed(property: StringName, value: Variant)

const NAME_W: float = 190.0
const FIELD_W: float = 150.0
const FONT_SIZE: int = 12

var resource: Resource
var title: String = ""

var _rows: Dictionary = {}  # property -> Control (the field)
var _types: Dictionary = {}  # property -> Variant (a template value of the property's type)
var _building: bool = false


func _init() -> void:
	add_theme_constant_override(&"separation", 2)


## Builds one row per exported property of res; edits go to res itself.
func edit(res: Resource, new_title: String) -> void:
	resource = res
	title = new_title
	for c: Node in get_children():
		remove_child(c)
		c.queue_free()
	_rows.clear()
	_types.clear()
	if res == null:
		return
	var head := Label.new()
	head.name = "Title"
	head.text = new_title
	head.add_theme_font_size_override(&"font_size", FONT_SIZE + 2)
	add_child(head)
	_building = true
	for p: Dictionary in res.get_property_list():
		var usage: int = int(p["usage"])
		if usage & PROPERTY_USAGE_GROUP:
			_add_group(String(p["name"]))
			continue
		if not (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or not (usage & PROPERTY_USAGE_EDITOR):
			continue
		_add_row(StringName(p["name"]))
	_building = false


## The exported properties that have a row, in display order.
func properties() -> Array[StringName]:
	var out: Array[StringName] = []
	for k: StringName in _rows.keys():
		out.append(k)
	return out


## The field control of a property (LineEdit, SpinBox, CheckBox or Label), or null.
func field(property: StringName) -> Control:
	return _rows.get(property) as Control


## Writes value into the live resource, refreshes its row and emits changed.
func set_value(property: StringName, value: Variant) -> void:
	if resource == null:
		return
	resource.set(property, value)
	_refresh_row(property)
	changed.emit(property, resource.get(property))


## Parses text as the property's type and applies it; false (nothing changed) if it can't.
func set_text(property: StringName, text: String) -> bool:
	if resource == null or not _types.has(property):
		return false
	var v: Variant = from_text(text, resource.get(property))
	if v == null:
		_refresh_row(property)
		return false
	set_value(property, v)
	return true


## The text form of the property's live value.
func get_text(property: StringName) -> String:
	return to_text(resource.get(property)) if resource != null else ""


## ResourceSaver.save(res, res.resource_path). A .tres then gets every exported property
## written out, also those equal to the script default (ResourceSaver drops them), so the
## file keeps listing every tuning value and a later change of a script default can't
## silently change a tuned config.
func save_back() -> Error:
	if resource == null or resource.resource_path == "":
		return ERR_FILE_BAD_PATH
	var err: Error = ResourceSaver.save(resource, resource.resource_path)
	if err != OK or resource.resource_path.get_extension() != "tres":
		return err
	return _write_all_properties(resource.resource_path)


## Rewrites the [resource] section of the saved .tres with every exported property, in
## declaration order, after its other lines (script, metadata).
func _write_all_properties(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return FileAccess.get_open_error()
	var lines: PackedStringArray = f.get_as_text().split("\n")
	f.close()
	var props: PackedStringArray = PackedStringArray()
	for p: Dictionary in resource.get_property_list():
		var usage: int = int(p["usage"])
		if usage & PROPERTY_USAGE_SCRIPT_VARIABLE and usage & PROPERTY_USAGE_STORAGE:
			props.append(String(p["name"]))
	var out: PackedStringArray = PackedStringArray()
	var in_res: bool = false
	var skipping: bool = false  # inside a (possibly multi-line) value being rewritten
	for line: String in lines:
		if line.begins_with("["):
			in_res = line.strip_edges() == "[resource]"
			skipping = false
		var key: String = line.get_slice(" = ", 0) if line.contains(" = ") else ""
		if in_res and key != "" and not key.contains(" "):
			skipping = props.has(key)
		if not (in_res and skipping):
			out.append(line)
	while not out.is_empty() and out[out.size() - 1].strip_edges() == "":
		out.remove_at(out.size() - 1)
	for name: String in props:
		out.append("%s = %s" % [name, var_to_str(resource.get(name))])
	var w := FileAccess.open(path, FileAccess.WRITE)
	if w == null:
		return FileAccess.get_open_error()
	w.store_string("\n".join(out) + "\n")
	w.close()
	return OK


## Reloads the file from disk (bypassing the cache) and copies its values onto the live
## object; emits changed for every property whose value differs.
func revert() -> void:
	if resource == null or resource.resource_path == "":
		return
	var disk: Resource = ResourceLoader.load(
		resource.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE
	)
	if disk == null:
		return
	for property: StringName in _types.keys():
		var v: Variant = disk.get(property)
		if v == null:
			continue
		var before: Variant = resource.get(property)
		resource.set(property, v)
		_refresh_row(property)
		if before != resource.get(property):
			changed.emit(property, resource.get(property))


## Text form: numbers plain, arrays "a, b, c", Vector2 items "x:y", Vector3 items "x:y:z".
static func to_text(v: Variant) -> String:
	match typeof(v):
		TYPE_FLOAT:
			return _num(v)
		TYPE_INT, TYPE_STRING, TYPE_STRING_NAME:
			return str(v)
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_VECTOR2:
			return "%s:%s" % [_num(v.x), _num(v.y)]
		TYPE_VECTOR3:
			return "%s:%s:%s" % [_num(v.x), _num(v.y), _num(v.z)]
		TYPE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY:
			return _join(v)
		TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_STRING_ARRAY:
			return _join(v)
	return str(v)


## Parses text into a value of the same type as template (typed arrays keep their element
## type); null if the text does not parse.
static func from_text(text: String, template: Variant) -> Variant:
	var t: String = text.strip_edges()
	match typeof(template):
		TYPE_FLOAT:
			return float(t) if t.is_valid_float() or t.is_valid_int() else null
		TYPE_INT:
			return int(t) if t.is_valid_int() else null
		TYPE_BOOL:
			if t.to_lower() in ["true", "1", "on", "yes"]:
				return true
			return false if t.to_lower() in ["false", "0", "off", "no"] else null
		TYPE_STRING:
			return t
		TYPE_STRING_NAME:
			return StringName(t)
		TYPE_PACKED_FLOAT32_ARRAY:
			var f: Variant = _parse_list(t, TYPE_FLOAT)
			return PackedFloat32Array(f) if f != null else null
		TYPE_PACKED_FLOAT64_ARRAY:
			var d: Variant = _parse_list(t, TYPE_FLOAT)
			return PackedFloat64Array(d) if d != null else null
		TYPE_PACKED_INT32_ARRAY:
			var i: Variant = _parse_list(t, TYPE_INT)
			return PackedInt32Array(i) if i != null else null
		TYPE_PACKED_VECTOR2_ARRAY:
			var v2: Variant = _parse_list(t, TYPE_VECTOR2)
			return PackedVector2Array(v2) if v2 != null else null
		TYPE_ARRAY:
			return _typed_array(t, template as Array)
	return null


static func _typed_array(t: String, template: Array) -> Variant:
	var et: int = template.get_typed_builtin()
	if et == TYPE_NIL:
		et = typeof(template[0]) if not template.is_empty() else TYPE_FLOAT
	var items: Variant = _parse_list(t, et)
	if items == null:
		return null
	var out: Array = template.duplicate()
	out.clear()
	for x: Variant in items:
		out.append(x)
	return out


## Splits "a, b, c" and parses each item as element type et; null if any item fails.
static func _parse_list(t: String, et: int) -> Variant:
	var out: Array = []
	if t == "":
		return out
	for part: String in t.split(",", false):
		var s: String = part.strip_edges()
		var v: Variant = null
		match et:
			TYPE_FLOAT:
				v = float(s) if s.is_valid_float() or s.is_valid_int() else null
			TYPE_INT:
				v = int(s) if s.is_valid_int() else null
			TYPE_STRING_NAME:
				v = StringName(s)
			TYPE_STRING:
				v = s
			TYPE_VECTOR2:
				var c: PackedStringArray = s.split(":")
				if c.size() == 2 and _is_num(c[0]) and _is_num(c[1]):
					v = Vector2(float(c[0]), float(c[1]))
			TYPE_VECTOR3:
				var c3: PackedStringArray = s.split(":")
				if c3.size() == 3 and _is_num(c3[0]) and _is_num(c3[1]) and _is_num(c3[2]):
					v = Vector3(float(c3[0]), float(c3[1]), float(c3[2]))
		if v == null:
			return null
		out.append(v)
	return out


static func _is_num(s: String) -> bool:
	var x: String = s.strip_edges()
	return x.is_valid_float() or x.is_valid_int()


## About 7 significant digits (float32 arrays print 0.23, not 0.230000004), at least "n.0".
static func _num(x: float) -> String:
	var s: String = "0"
	if x != 0.0:
		var decimals: int = clampi(6 - floori(log(absf(x)) / log(10.0)), 0, 14)
		s = String.num(x, decimals)
	if not s.contains(".") and not s.contains("e"):
		s += ".0"
	return s


static func _join(arr: Variant) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for x: Variant in arr:
		parts.append(to_text(x))
	return ", ".join(parts)


func _add_group(group: String) -> void:
	if group == "" or group == "Resource":
		return  # "Resource" is the base class's own group (local to scene, name)
	var l := Label.new()
	l.text = "— %s —" % group
	l.add_theme_font_size_override(&"font_size", FONT_SIZE)
	l.modulate = Color(0.7, 0.85, 1.0)
	add_child(l)


func _add_row(property: StringName) -> void:
	var v: Variant = resource.get(property)
	var row := HBoxContainer.new()
	row.name = String(property)
	var name_l := Label.new()
	name_l.text = String(property)
	name_l.custom_minimum_size = Vector2(NAME_W, 0.0)
	name_l.clip_text = true
	name_l.tooltip_text = String(property)
	name_l.mouse_filter = Control.MOUSE_FILTER_PASS
	name_l.add_theme_font_size_override(&"font_size", FONT_SIZE)
	row.add_child(name_l)
	var f: Control = _make_field(property, v)
	f.custom_minimum_size = Vector2(FIELD_W, 0.0)
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f.add_theme_font_size_override(&"font_size", FONT_SIZE)
	row.add_child(f)
	add_child(row)
	_rows[property] = f
	_types[property] = v


func _make_field(property: StringName, v: Variant) -> Control:
	match typeof(v):
		TYPE_BOOL:
			var cb := CheckBox.new()
			cb.button_pressed = v
			cb.toggled.connect(func(on: bool) -> void: set_value(property, on))
			return cb
		TYPE_INT:
			var sb := SpinBox.new()
			sb.allow_greater = true
			sb.allow_lesser = true
			sb.step = 1.0
			sb.value = v
			sb.value_changed.connect(
				func(x: float) -> void:
					if not _building and int(x) != int(resource.get(property)):
						set_value(property, int(x))
			)
			return sb
	if from_text(to_text(v), v) == null:
		var ro := Label.new()
		ro.text = to_text(v)
		ro.clip_text = true
		ro.modulate = Color(1, 1, 1, 0.5)
		return ro
	var le := LineEdit.new()
	le.text = to_text(v)
	le.select_all_on_focus = true
	le.text_submitted.connect(func(s: String) -> void: set_text(property, s))
	le.focus_exited.connect(
		func() -> void:
			if le.text != get_text(property):
				set_text(property, le.text)
	)
	return le


func _refresh_row(property: StringName) -> void:
	var f: Control = _rows.get(property) as Control
	if f == null:
		return
	var v: Variant = resource.get(property)
	_building = true
	if f is CheckBox:
		(f as CheckBox).set_pressed_no_signal(v)
	elif f is SpinBox:
		(f as SpinBox).set_value_no_signal(v)
	elif f is LineEdit:
		(f as LineEdit).text = to_text(v)
	elif f is Label:
		(f as Label).text = to_text(v)
	_building = false
