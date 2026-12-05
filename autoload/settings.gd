extends Node
## Player settings stored in user://settings.cfg; every change is saved at once.

const PATH := "user://settings.cfg"

var cfg: ConfigFile


func _ready() -> void:
	cfg = ConfigFile.new()
	var err: Error = cfg.load(PATH)
	if err != OK:
		cfg = ConfigFile.new()
		cfg.save(PATH)


func get_value(section: String, key: String, default: Variant) -> Variant:
	return cfg.get_value(section, key, default)


func set_value(section: String, key: String, value: Variant) -> void:
	cfg.set_value(section, key, value)
	cfg.save(PATH)
