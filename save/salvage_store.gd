extends RefCounted
## Independent custody file, so a torn salvage save cannot overwrite earned points.
## No stock part is regenerated when a malformed existing file is encountered.
const VERSION := 1
const ID := "yard_spare_roller_001"
const MAX_BYTES := 8192
const START := Vector3(3.15, 0.75, -0.3)
const TRAY := Vector3(3.10, 0.45, 7.6)

static func record(state: String, pose: Transform3D, condition: float, velocity := Vector3.ZERO, spin := Vector3.ZERO) -> Dictionary:
	var q := pose.basis.get_rotation_quaternion().normalized()
	return {"version": VERSION, "id": ID, "state": state, "condition": condition,
		"position": [pose.origin.x, pose.origin.y, pose.origin.z],
		"rotation": [q.x, q.y, q.z, q.w],
		"velocity": [velocity.x, velocity.y, velocity.z],
		"spin": [spin.x, spin.y, spin.z]}

static func fresh() -> Dictionary:
	return record("loose", Transform3D(Basis.IDENTITY, START), 0.83)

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
	if typeof(raw.get("version")) not in [TYPE_INT, TYPE_FLOAT] or raw.version != VERSION or raw.get("id") != ID or raw.get("state") not in ["loose", "carried", "tray"]:
		return {}
	if typeof(raw.get("condition")) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(raw.condition)) or raw.condition < 0.0 or raw.condition > 1.0:
		return {}
	if not _finite_array(raw.get("position"), 3, 10000.0) or not _finite_array(raw.get("rotation"), 4, 1.01) or not _finite_array(raw.get("velocity"), 3, 500.0) or not _finite_array(raw.get("spin"), 3, 500.0):
		return {}
	var q := Quaternion(raw.rotation[0], raw.rotation[1], raw.rotation[2], raw.rotation[3])
	if absf(q.length_squared()-1.0) > 0.002:
		return {}
	var pose := Transform3D(Basis(q.normalized()), vector(raw.position))
	return record(raw.state, pose, float(raw.condition), vector(raw.velocity), vector(raw.spin))

static func vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])

static func pose(data: Dictionary) -> Transform3D:
	var q: Array = data.rotation
	return Transform3D(Basis(Quaternion(q[0], q[1], q[2], q[3])), vector(data.position))

static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": true, "data": fresh(), "reason": "new"}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_BYTES:
		return {"ok": false, "reason": "unreadable or oversized custody"}
	var parser := JSON.new()
	if parser.parse(f.get_as_text()) != OK:
		return {"ok": false, "reason": "invalid custody JSON"}
	var result := normalize(parser.data)
	return {"ok": not result.is_empty(), "data": result, "reason": "loaded" if not result.is_empty() else "invalid custody record"}

static func write(path: String, data: Dictionary) -> Error:
	var clean := normalize(data)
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
