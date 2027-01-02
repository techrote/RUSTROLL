extends RefCounted
## Versioned, strict, bounded save; no in-flight score is ever persisted.
const VERSION := 2
const LEGACY_VERSION := 1
const ROUTES := ["west", "east"]
const LIFT_ID := "yard_freight_lift"
const SCRAP_SERVICE_ID := "yard_scrap_service"
const RECLAIMER_SERVICE_ID := "yard_reclaimer_service"
const COLLECTOR_SERVICE_ID := "yard_collector_service"
const HOMEWARD_SERVICE_ID := "yard_homeward_service"
const MAX_POINTS := 1000000000
const MAX_BYTES := 32768

static func fresh() -> Dictionary:
	return {"version": VERSION, "balance": 0, "summit_earned": false,
		"completed": {}, "bests": {}, "unlocks": []}

static func _integer(value: Variant, lower: int, upper: int) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	return is_finite(float(value)) and float(value) == floorf(float(value)) and value >= lower and value <= upper

static func normalize(data: Variant) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY or data.size() != 6:
		return {}
	if not _integer(data.get("version"), LEGACY_VERSION, VERSION) or not _integer(data.get("balance"), 0, MAX_POINTS):
		return {}
	if typeof(data.get("summit_earned")) != TYPE_BOOL or typeof(data.get("completed")) != TYPE_DICTIONARY or typeof(data.get("bests")) != TYPE_DICTIONARY or typeof(data.get("unlocks")) != TYPE_ARRAY:
		return {}
	var result := fresh()
	result.balance = int(data.balance)
	result.summit_earned = data.summit_earned
	for key in data.completed:
		if not key in ROUTES or not _integer(data.completed[key], 1, MAX_POINTS):
			return {}
		result.completed[key] = int(data.completed[key])
	for key in data.bests:
		if typeof(key) != TYPE_STRING:
			return {}
		var fields: PackedStringArray = key.split(":")
		# V1 did not record equipment identity. Keep its numeric PB in
		# an explicitly unclassified bucket; never claim it was bare.
		if fields.size() != 2 and (fields.size() != 3 or data.version != VERSION or fields[2] not in ["skid", "skid-serviced", "legacy"]):
			return {}
		if not fields[0] in ROUTES or not _integer(fields[1].to_int(), 0, 100) or str(fields[1].to_int()) != fields[1] or not result.completed.has(fields[0]):
			return {}
		if not _integer(data.bests[key], 1, MAX_POINTS):
			return {}
		var normalized_key: String = key + ":legacy" if data.version == LEGACY_VERSION else key
		result.bests[normalized_key] = int(data.bests[key])
	for key in data.unlocks:
		if key not in [LIFT_ID, SCRAP_SERVICE_ID, RECLAIMER_SERVICE_ID, COLLECTOR_SERVICE_ID, HOMEWARD_SERVICE_ID] or key in result.unlocks or result.completed.is_empty():
			return {}
		if key in [SCRAP_SERVICE_ID, RECLAIMER_SERVICE_ID, COLLECTOR_SERVICE_ID, HOMEWARD_SERVICE_ID] and data.version == LEGACY_VERSION:
			return {}
		result.unlocks.append(key)
	if (RECLAIMER_SERVICE_ID in result.unlocks and SCRAP_SERVICE_ID not in result.unlocks) or (COLLECTOR_SERVICE_ID in result.unlocks and RECLAIMER_SERVICE_ID not in result.unlocks):
		return {}
	if not result.summit_earned and (not result.completed.is_empty() or result.balance > 0 or not result.unlocks.is_empty()):
		return {}
	if result.balance > 0 and result.completed.is_empty():
		return {}
	return result

static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": true, "data": fresh(), "reason": "new"}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_BYTES:
		return {"ok": false, "reason": "unreadable or oversized save"}
	var raw := f.get_as_text()
	f.close()
	var parser := JSON.new()
	if parser.parse(raw) != OK:
		return {"ok": false, "reason": "invalid JSON save"}
	var clean := normalize(parser.data)
	return {"ok": not clean.is_empty(), "data": clean, "reason": "loaded" if not clean.is_empty() else "invalid or unsupported save"}

static func write(path: String, data: Dictionary) -> Error:
	var clean := normalize(data)
	if clean.is_empty():
		return ERR_INVALID_DATA
	var final := ProjectSettings.globalize_path(path)
	var temp := final + ".tmp"
	# Single owning session. Never delete the last valid save to make room.
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(clean))
	f.flush()
	var write_error := f.get_error()
	f.close()
	if write_error != OK:
		DirAccess.remove_absolute(temp)
		return write_error
	var err := DirAccess.rename_absolute(temp, final)
	if err != OK:
		DirAccess.remove_absolute(temp)
	return err
