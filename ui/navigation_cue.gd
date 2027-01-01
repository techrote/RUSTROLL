extends RefCounted
## Read-only heading-relative bearing. This is not an obstacle-aware pathfinder.
static func target(origin: Vector3, heading: Vector3, destination: Vector3) -> String:
	var delta := destination - origin
	var flat := delta.slide(Vector3.UP)
	var forward := heading.slide(Vector3.UP).normalized()
	if forward.length_squared() < 0.01:
		forward = Vector3.FORWARD
	var directions := ["ahead","front-right","right","back-right","behind","back-left","left","front-left"]
	var direction := "here"
	if flat.length() >= 0.15:
		var sector := posmod(roundi(atan2(flat.dot(forward.cross(Vector3.UP)),flat.dot(forward))/(PI/4.0)),8)
		direction = directions[sector]
	if absf(delta.y) > 1.0:
		direction += " above" if delta.y > 0.0 else " below"
	return "%.1f m %s" % [delta.length(),direction]
