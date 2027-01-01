extends RefCounted
## A physical route passport: observes the existing authentic wheel/native bodies.
## No control, transform, force, or world mutation occurs here.
const SPANS := 11
var stage := 0
var next_span := 0
var last_tick := -1
var previous := Vector3.ZERO
var arrival_x := 0.0
var link_id := 0
var gap_ticks := 0
var finish_frame := -1

func reset() -> void:
	stage = 0
	next_span = 0
	last_tick = -1
	previous = Vector3.ZERO
	arrival_x = 0.0
	link_id = 0
	gap_ticks = 0
	finish_frame = -1

func _touches(yard: Node3D, bodies: Array, name_: String) -> bool:
	var surface: Dictionary = yard.surfaces.get(name_, {})
	return is_instance_valid(surface.get("body")) and surface.body in bodies

func observe(yard: Node3D, robot: Node3D, snapshot: Dictionary, frame: int) -> void:
	if finish_frame >= 0:
		return
	if not is_instance_valid(yard.banked_link) or not is_instance_valid(robot.wheel) or not snapshot.get("active", false):
		reset()
		return
	var link: Node3D = yard.banked_link
	var sections: Array = link.sections
	if sections.size() != SPANS or (link_id != 0 and link_id != link.get_instance_id()):
		reset()
		return
	var p: Vector3 = yard.to_local(robot.wheel.global_position)
	if not p.is_finite() or (last_tick >= 0 and (snapshot.tick <= last_tick or snapshot.tick - last_tick > 2 or p.distance_to(previous) > 2.0)):
		reset()
		return
	last_tick = snapshot.tick
	previous = p
	var bodies: Array = robot.wheel.get_colliding_bodies()
	if stage == 0:
		if not _touches(yard, bodies, "countergrade_crest"):
			return
		stage = 1
		link_id = link.get_instance_id()
	if stage == 1:
		# Shared adjacent triangles may both touch this frame. Require
		# actual native bodies in order, never inferred position or labels.
		var supported := false
		for b in sections:
			if is_instance_valid(b) and b in bodies:
				supported = true
		while next_span < SPANS and is_instance_valid(sections[next_span]) and sections[next_span] in bodies:
			next_span += 1
		if supported or (next_span == 0 and _touches(yard, bodies, "countergrade_crest")):
			gap_ticks = 0
		else:
			gap_ticks += 1
		if gap_ticks > 120:
			reset()
			return
		if next_span == SPANS:
			stage = 2
	if stage == 2 and _touches(yard, bodies, "reclaimer_return_turn"):
		stage = 3
		arrival_x = p.x
	if stage == 2 or stage == 3:
		if p.x < 72.0 or p.x > 92.0 or p.z < 49.0 or p.z > 64.0:
			reset()
			return
	if stage == 3 and snapshot.get("grounded", false) and snapshot.get("upright", 0.0) > .8 and _touches(yard, bodies, "reclaimer_return_turn") and p.x <= minf(81.0, arrival_x - 2.0):
		stage = 4
		finish_frame = frame

func description() -> String:
	match stage:
		1: return "Follow collector road: %d/%d spans" % [next_span, SPANS]
		2: return "Reach the original Reclaimer catch"
		3: return "Drive inward on the catch, upright and grounded"
		4: return "Collector finish; checking durable bank"
	return "Start at Countergrade crest and follow amber collector road"
