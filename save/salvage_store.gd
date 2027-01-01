extends RefCounted
## Atomic finite roster. V1's one roller migrates once; a corrupt or incomplete
## V2 never regenerates parts. Item records retain the original pose encoding.
const VERSION := 2
const ITEM_VERSION := 1
const ID := "yard_spare_roller_001"
const SKID_ID := "yard_spare_skid_001"
const SKID_MOUNT := "rear_skid"
const SKID_MOUNT_OFFSET := Vector3(0, 0.91, 0.60)
const IDS := [ID, SKID_ID]
const MAX_BYTES := 8192
const START := Vector3(3.15, 0.75, -0.3)
const TRAY := Vector3(3.10, 0.45, 7.6)
const SKID_START := Vector3(-3.15, 0.75, -0.3)
const SKID_TRAY := Vector3(-3.10, 0.45, 7.6)

static func start_slot(id: String) -> Vector3:
	return START if id == ID else SKID_START

static func tray_slot(id: String) -> Vector3:
	return TRAY if id == ID else SKID_TRAY

static func workshop_slot(id: String) -> Vector3:
	return Vector3(3.1 if id == ID else -3.1, 0.28, 5.5)

static func record(state: String, pose: Transform3D, condition: float, velocity := Vector3.ZERO, spin := Vector3.ZERO, id := ID) -> Dictionary:
	var q := pose.basis.get_rotation_quaternion().normalized()
	return {"version": ITEM_VERSION, "id": id, "state": state, "condition": condition,
		"position": [pose.origin.x, pose.origin.y, pose.origin.z],
		"rotation": [q.x, q.y, q.z, q.w],
		"velocity": [velocity.x, velocity.y, velocity.z], "spin": [spin.x, spin.y, spin.z]}

static func fresh() -> Dictionary:
	return {"version":VERSION, "parts":[record("loose", Transform3D(Basis.IDENTITY, START), 0.83),
		record("loose", Transform3D(Basis.IDENTITY, SKID_START), 0.67, Vector3.ZERO, Vector3.ZERO, SKID_ID)]}

static func _finite_array(value: Variant, count: int, limit: float) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != count:
		return false
	for item in value:
		if typeof(item) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(item)) or absf(float(item)) > limit:
			return false
	return true

static func normalize(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY or raw.size() != 8:
		return {}
	if typeof(raw.get("version")) not in [TYPE_INT, TYPE_FLOAT] or raw.version != ITEM_VERSION or raw.get("id") not in IDS or raw.get("state") not in ["loose", "carried", "tray", "stored", "mounted", "recovery_pending"]:
		return {}
	if typeof(raw.get("condition")) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(raw.condition)) or raw.condition < 0.0 or raw.condition > 1.0:
		return {}
	if not _finite_array(raw.get("position"), 3, 10000.0) or not _finite_array(raw.get("rotation"), 4, 1.01) or not _finite_array(raw.get("velocity"), 3, 500.0) or not _finite_array(raw.get("spin"), 3, 500.0):
		return {}
	var q := Quaternion(raw.rotation[0], raw.rotation[1], raw.rotation[2], raw.rotation[3])
	if absf(q.length_squared()-1.0) > 0.002:
		return {}
	var pose := Transform3D(Basis(q.normalized()), vector(raw.position))
	if raw.state == "stored" and (pose.origin.distance_to(workshop_slot(raw.id)) > 0.001 or absf(q.dot(Quaternion.IDENTITY)) < 0.999 or vector(raw.velocity).length() > 0.001 or vector(raw.spin).length() > 0.001):
		return {}
	if raw.state == "mounted" and (raw.id != SKID_ID or pose.origin.distance_to(SKID_MOUNT_OFFSET) > 0.001 or absf(q.dot(Quaternion.IDENTITY)) < 0.999 or vector(raw.velocity).length() > 0.001 or vector(raw.spin).length() > 0.001):
		return {}
	if raw.state == "recovery_pending" and (pose.origin.distance_to(tray_slot(raw.id)) > 0.001 or absf(q.dot(Quaternion.IDENTITY)) < 0.999 or vector(raw.velocity).length() > 0.001 or vector(raw.spin).length() > 0.001):
		return {}
	if raw.state == "carried" and (vector(raw.velocity).length() > 0.001 or vector(raw.spin).length() > 0.001):
		return {}
	return record(raw.state, pose, float(raw.condition), vector(raw.velocity), vector(raw.spin), raw.id)

static func normalize_roster(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY or raw.size() != 2 or raw.get("version") != VERSION or typeof(raw.get("parts")) != TYPE_ARRAY or raw.parts.size() != IDS.size():
		return {}
	var by_id := {}
	var carried := 0
	for item in raw.parts:
		var clean := normalize(item)
		if clean.is_empty() or by_id.has(clean.id):
			return {}
		by_id[clean.id] = clean
		if clean.state == "carried":
			carried += 1
	if carried > 1:
		return {}
	return {"version":VERSION, "parts":[by_id[ID], by_id[SKID_ID]]}

static func migrate_v1(raw: Variant) -> Dictionary:
	var old := normalize(raw)
	if old.is_empty() or old.id != ID or old.state in ["stored","mounted","recovery_pending"]:
		return {}
	var roster := fresh()
	roster.parts[0] = old
	return normalize_roster(roster)

static func vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])

static func pose(data: Dictionary) -> Transform3D:
	var q: Array = data.rotation
	return Transform3D(Basis(Quaternion(q[0], q[1], q[2], q[3])), vector(data.position))

static func _result(roster: Dictionary, reason: String) -> Dictionary:
	return {"ok":not roster.is_empty(), "roster":roster, "data":roster.parts[0] if not roster.is_empty() else {}, "reason":reason}

static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _result(fresh(), "new")
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_BYTES:
		return {"ok": false, "reason": "unreadable or oversized custody"}
	var parser := JSON.new()
	if parser.parse(f.get_as_text()) != OK:
		return {"ok": false, "reason": "invalid custody JSON"}
	var result := normalize_roster(parser.data)
	if not result.is_empty():
		return _result(result, "loaded")
	result = migrate_v1(parser.data)
	return _result(result, "migrate_v1" if not result.is_empty() else "invalid custody record")

static func write(path: String, data: Dictionary) -> Error:
	var clean := normalize_roster(data)
	if clean.is_empty():
		return ERR_INVALID_DATA
	var final := ProjectSettings.globalize_path(path)
	var temp := final + ".tmp"
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(clean))
	f.flush()
	var err := f.get_error()
	f.close()
	if err == OK:
		err = DirAccess.rename_absolute(temp, final)
	if err != OK:
		DirAccess.remove_absolute(temp)
	return err
