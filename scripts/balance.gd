class_name BalanceData
extends RefCounted

const DEFAULT_PATH := "res://data/balance.json"

var data: Dictionary = {}


static func load_from_file(path: String = DEFAULT_PATH) -> BalanceData:
	var inst := BalanceData.new()
	if not FileAccess.file_exists(path):
		push_error("Balance file not found: %s" % path)
		return inst
	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		inst.data = parsed
	else:
		push_error("Failed to parse balance JSON: %s" % path)
	return inst


func get_value(section: String, key: String, fallback: Variant = null) -> Variant:
	if data.has(section) and data[section] is Dictionary:
		var sec: Dictionary = data[section]
		if sec.has(key):
			return sec[key]
	return fallback
