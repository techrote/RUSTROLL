extends RefCounted
## Read-only service waypoint bearings. The route authority remains in the
## physical observers; these cues never steer, authorize, or score a run.
const NavigationCue = preload("res://ui/navigation_cue.gd")
const MODES := ["Auto", "Scrap", "Reclaimer", "Collector", "Freight", "Homeward"]
const HomewardService=preload("res://progression/homeward_service.gd")
const UNAVAILABLE := Vector3(INF, INF, INF)

static func _live(node: Variant) -> bool:
	return is_instance_valid(node) and node is Node3D and node.is_inside_tree() and not node.is_queued_for_deletion()

static func _node_target(node: Variant) -> Vector3:
	return node.global_position if _live(node) else UNAVAILABLE

static func surface_target(yard: Node3D, id: String) -> Vector3:
	if not _live(yard):
		return UNAVAILABLE
	var surface: Dictionary = yard.surfaces.get(id, {})
	var body: Variant = surface.get("body")
	if not _live(body) or body.collision_layer == 0:
		return UNAVAILABLE
	# Authored deck body is centred 0.22 m below its rolling surface.
	# Use the actual current native transform, not a duplicated map position.
	return body.to_global(Vector3.UP * .22)

static func span_target(yard: Node3D, index: int) -> Vector3:
	if not _live(yard) or not _live(yard.banked_link):
		return UNAVAILABLE
	var sections: Array = yard.banked_link.sections
	if index < 0 or index >= sections.size():
		return UNAVAILABLE
	var body: Variant = sections[index]
	if not _live(body) or body.collision_layer == 0:
		return UNAVAILABLE
	# Section body origins coincide at the link origin. Derive the target
	# from the real top triangles of its two native ConvexPolygon prisms.
	var total := Vector3.ZERO
	var points := 0
	for child in body.get_children():
		if child is CollisionShape3D and not child.disabled and child.shape is ConvexPolygonShape3D:
			var prism: PackedVector3Array = child.shape.points
			if prism.size() != 6:
				return UNAVAILABLE
			# Native section shape is [top triangle, matching lower triangle].
			for i in 3:
				total += child.to_global(prism[i])
				points += 1
	# Missing or replaced prism means there is no supported target.
	return total / float(points) if points == 6 else UNAVAILABLE

static func _bearing(robot: Node3D, point: Vector3, name_: String) -> String:
	if not _live(robot) or not _live(robot.core) or not point.is_finite() or not robot.core.global_position.is_finite() or not robot.heading.is_finite():
		return name_ + " â€¢ bearing unavailable"
	return name_ + " â€¢ " + NavigationCue.target(robot.core.global_position, robot.heading, point)

static func waypoint(yard: Node3D, robot: Node3D, service: String, stage: int, next_span := 0) -> String:
	if not _live(yard):
		return "Bearing unavailable"
	match service:
		"Scrap":
			match stage:
				0:
					var cart: Variant = yard.scrap_shuttle.cart if _live(yard.scrap_shuttle) else null
					return _bearing(robot, _node_target(cart), "Shuttle (center, then push sideways)")
				1: return _bearing(robot, surface_target(yard, "scrap_court_exit"), "Green exit")
				2: return _bearing(robot, surface_target(yard, "scrap_return_link"), "West link")
				3: return _bearing(robot, surface_target(yard, "scrap_return"), "Service return")
		"Reclaimer":
			match stage:
				0: return _bearing(robot, _node_target(yard.reclaimer_drum), "Roller on feed deck")
				1: return _bearing(robot, surface_target(yard, "reclaimer_bottom"), "Lower catch (wait for roller)")
				2: return _bearing(robot, surface_target(yard, "reclaimer_return"), "Rising return road")
				3: return _bearing(robot, surface_target(yard, "scrap_court_exit"), "Green court exit")
		"Collector":
			match stage:
				0: return _bearing(robot, surface_target(yard, "countergrade_crest"), "Countergrade crest")
				1: return _bearing(robot, span_target(yard, next_span), "Collector span %d" % (next_span + 1))
				2, 3: return _bearing(robot, surface_target(yard, "reclaimer_return_turn"), "Catch (drive inward upright)" if stage == 3 else "Original Reclaimer catch")
		"Homeward":
			var name_:String=HomewardService.DECKS[mini(stage,HomewardService.DECKS.size()-1)]
			return _bearing(robot,surface_target(yard,name_),name_.replace("_"," ").capitalize())
		"Freight":
			return _bearing(robot, surface_target(yard, "freight_lower_dock"), "Freight lower dock (F)")
	return "Checking durable bank" if stage == 4 else "Bearing unavailable"
