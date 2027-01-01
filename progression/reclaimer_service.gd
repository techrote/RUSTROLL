extends RefCounted
## Observes the actual loose roller and player's physical contact sequence.
## No transforms, impulses, or autonomous driving are issued by progression.
var stage := 0
var armed := false
var drum_id := 0
var last_tick := -1
var previous_x := 0.0
var pushed_m := 0.0
var peak_spin := 0.0
var finish_frame := -1

func reset() -> void:
	stage = 0
	armed = false
	drum_id = 0
	last_tick = -1
	previous_x = 0.0
	pushed_m = 0.0
	peak_spin = 0.0
	finish_frame = -1

func _touches(yard: Node3D, contacts: Array, name: String) -> bool:
	var surface: Dictionary = yard.surfaces.get(name, {})
	return is_instance_valid(surface.get("body")) and surface.body in contacts

func _inside_catch(p: Vector3) -> bool:
	return p.x >= 75.0 and p.x <= 81.0 and p.y < -.65 and p.y > -1.5 and absf(p.z-63.0) < 3.0

func _caught(yard: Node3D, drum: RigidBody3D, p: Vector3) -> bool:
	var contacts: Array = drum.get_colliding_bodies()
	return _inside_catch(p) and (_touches(yard, contacts, "reclaimer_bottom") or _touches(yard, contacts, "reclaimer_return_turn"))

func observe(yard: Node3D, robot: Node3D, snapshot: Dictionary, frame: int) -> void:
	if finish_frame >= 0:
		return
	if not is_instance_valid(yard.reclaimer_drum) or not is_instance_valid(robot.wheel) or not snapshot.get("active", false):
		reset()
		return
	var drum: RigidBody3D = yard.reclaimer_drum
	if armed and drum_id != drum.get_instance_id():
		reset()
		return
	var p: Vector3 = yard.to_local(drum.global_position)
	if not p.is_finite() or drum.freeze or not drum.angular_velocity.is_finite():
		reset()
		return
	if last_tick >= 0 and (snapshot.tick <= last_tick or snapshot.tick-last_tick > 2):
		reset()
	last_tick = snapshot.tick
	var contacts: Array = robot.wheel.get_colliding_bodies()
	var staged := absf(p.x-59.0) < .15 and absf(p.z-63.0) < .25 and absf(p.y-.56) < .16
	if stage == 0:
		if staged and not armed:
			armed = true
			drum_id = drum.get_instance_id()
			previous_x = p.x
		if armed and (absf(p.z-63.0) > 3.0 or p.x < 58.0):
			reset()
			return
		if armed and drum in contacts:
			var dx := p.x-previous_x
			if absf(dx) < .2:
				pushed_m += maxf(dx,0.0)
				peak_spin = maxf(peak_spin,drum.angular_velocity.length())
		if armed and p.x >= 63.0 and pushed_m >= 2.0 and peak_spin > 1.0:
			stage = 1
	elif stage == 1:
		if _caught(yard, drum, p):
			stage = 2
	elif stage == 2 or stage == 3:
		# Sleeping Rapier stock can report no colliding bodies. Capture was
		# already witnessed; require the same drum to stay in the catch.
		if not _inside_catch(p):
			reset()
			return
		if stage == 2 and _touches(yard, contacts, "reclaimer_return"):
			stage = 3
		elif stage == 3 and _touches(yard, contacts, "scrap_court_exit"):
			stage = 4
			finish_frame = frame
	previous_x = p.x

func description() -> String:
	match stage:
		1: return "Roller released; wait for lower catch"
		2: return "Roller caught; take rising return road"
		3: return "Return road reached; cross green court exit"
		4: return "Service finish; checking durable bank"
	if not armed:
		return "Start with roller on amber feed deck"
	return "Push the free roller into the gravity chute"
