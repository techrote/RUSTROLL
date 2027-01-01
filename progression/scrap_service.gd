extends RefCounted
## One continuous fictional service task, observed from the actual player wheel
## and the real guide cart; no driving, physics mutation or autonomous routing.
## An off-center start cannot be credited. Return contacts must be ordered.
var stage := 0
var previous_x := 0.0
var positive_m := 0.0
var negative_m := 0.0
var armed := false
var last_tick := -1
var finish_frame := -1

func reset() -> void:
	stage = 0
	armed = false
	positive_m = 0.0
	negative_m = 0.0
	last_tick = -1
	finish_frame = -1

func _touches(yard: Node3D, contacts: Array, name: String) -> bool:
	var surface: Dictionary = yard.surfaces.get(name, {})
	return is_instance_valid(surface.get("body")) and surface.body in contacts

func observe(yard: Node3D, robot: Node3D, snapshot: Dictionary, frame: int) -> void:
	if not is_instance_valid(yard.scrap_shuttle) or not is_instance_valid(yard.scrap_shuttle.cart) or not is_instance_valid(robot.wheel):
		reset()
		return
	var cart: RigidBody3D = yard.scrap_shuttle.cart
	var x: float = yard.scrap_shuttle.displacement()
	if not is_finite(x) or absf(x) > 5.15 or not snapshot.get("active", false):
		reset()
		return
	if last_tick >= 0 and (snapshot.tick <= last_tick or snapshot.tick-last_tick > 2):
		reset()
	last_tick = snapshot.tick
	var contacts: Array = robot.wheel.get_colliding_bodies()
	if stage == 0:
		if absf(x) < 0.15:
			armed = true
			positive_m = 0.0
			negative_m = 0.0
		if armed and cart in contacts and not cart.freeze:
			var dx := x-previous_x
			if absf(dx) < 0.15:
				positive_m += maxf(dx,0.0)
				negative_m += maxf(-dx,0.0)
		if armed and ((x > 4.0 and positive_m >= 3.0) or (x < -4.0 and negative_m >= 3.0)):
			stage = 1
	elif stage == 1 and _touches(yard, contacts, "scrap_court_exit"):
		if absf(x) > 4.0:
			stage = 2
		else:
			reset()
	elif stage == 2 and _touches(yard, contacts, "scrap_return_link"):
		stage = 3
	elif stage == 3 and _touches(yard, contacts, "scrap_return"):
		stage = 4
		finish_frame = frame
	previous_x = x

func description() -> String:
	match stage:
		1: return "Shuttle cleared; cross green exit"
		2: return "Exit reached; follow west link"
		3: return "West link reached; return via service road"
		4: return "Service finish; checking durable bank"
	if not armed:
		return "Center shuttle to begin service"
	return "Push shuttle sideways >4 m; then return via west link"
