extends SceneTree
const Robot = preload("res://robot/roll_robot.tscn")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Backend = preload("res://core/backend_probe.gd")
var yard: Node3D
var robot: Node3D
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("RAIL ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _new_trial(pos: Vector3, rotation_y: float = 0.0) -> void:
	if is_instance_valid(robot):
		robot.free()
		await _wait(2)
	robot = Robot.instantiate()
	robot.position = pos
	robot.rotation.y = rotation_y
	root.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(90)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("RAIL_BACKEND ",JSON.stringify(backend))
	yard = Yard.instantiate()
	root.add_child(yard)
	var rail: StaticBody3D = yard.surfaces["west_rail"].body
	await _new_trial(Vector3(-6.1,4.46,-62.0))
	robot.set_slide_input(true)
	await _wait(5)
	_check(not robot.grinding, "braked wheel on actual yard rail cannot grind")
	robot.set_slide_input(false)
	robot.set_drive_input(1,0,0,false,false)
	await _wait(105)
	print("RAIL_APPROACH ",robot.get_motion_snapshot(), " bodies ", robot.wheel.get_colliding_bodies())
	_check(not robot.grinding and robot.grounded and robot.get_motion_snapshot().speed > 1.6, "untoggled drive on rail remains normal contact")
	robot.set_slide_input(true)
	var grind_ticks := 0
	var max_force := 0.0
	var start: Vector3 = robot.core.global_position
	var max_offset := 0.0
	var end := start
	var matching := true
	for i in range(100):
		await physics_frame
		var s: Dictionary = robot.get_motion_snapshot()
		if s.grinding:
			grind_ticks += 1
			matching = matching and s.grind_surface == "yard_west_rail" and s.grounded and absf(s.tyre_friction-robot.GRIND_GRIP) < 0.001
			max_force = maxf(max_force, absf(s.grind_guide_force))
		max_offset = maxf(max_offset,absf(robot.wheel.global_position.x+6.1))
		end = robot.core.global_position
	print("RAIL_TRAVERSE ",JSON.stringify({"ticks":grind_ticks,"max_guide_n":max_force,"max_offset":max_offset,"travel":start.distance_to(end),"end":str(end)}))
	_check(grind_ticks > 60 and matching, "deliberate hold engages genuine yard rail contact and lower friction")
	_check(max_force <= robot.GRIND_GUIDE_LIMIT and start.distance_to(end)>2.0, "bounded guide and continuous native travel")
	robot.set_slide_input(false)
	await _wait(3)
	_check(not robot.grinding and robot.grind_surface=="" and robot.grind_guide_force==0.0 and absf(robot.tyre_material.friction-robot.ROLL_GRIP)<0.001,"release clears rail guide and restores ordinary grip")
	robot.set_slide_input(true)
	await _wait(4)
	_check(robot.grinding, "reengages on continuing rail contact")
	var pass_end := false
	for i in range(600):
		await physics_frame
		if robot.core.global_position.z < -78.55:
			pass_end = true
			break
	_check(pass_end and not robot.grinding and robot.grind_surface=="","unassisted departure clears rail at real end")
	robot.set_drive_input(0,0,0,false,true)
	# Wrong direction on a tagged rail; torque attempts transverse traversal,
	# never hard-snaps to axis. Use ordinary explicit spawn for the fixture.
	await _new_trial(Vector3(-6.1,4.46,-62.0),PI/2)
	robot.set_slide_input(true)
	robot.set_drive_input(1,0,0,false,false)
	var wrong_ticks := 0
	for i in 150:
		await physics_frame
		if robot.grinding:
			wrong_ticks += 1
	_check(wrong_ticks==0,"crosswise approach is refused; no rail teleport")
	# Immediately adjacent chute underneath, no local rail contact.
	await _new_trial(Vector3(-4.4,4.01,-63.0))
	robot.set_drive_input(1,0,0,false,false)
	await _wait(110)
	robot.set_slide_input(true)
	await _wait(20)
	_check(robot.grounded and robot.sliding and not robot.grinding and robot.grind_guide_force==0.0,"adjacent ordinary chute slides but cannot magnetize to rail")
	# An actual solid crossbeam blocks the rail, placed beyond the approach.
	# Verify the constraint cannot guide through the collider.
	await _new_trial(Vector3(-6.1,4.46,-62.0))
	var obstacle := StaticBody3D.new()
	obstacle.position = Vector3(-6.1,4.20,-71.0)
	var obstacle_col := CollisionShape3D.new()
	var obstacle_shape := BoxShape3D.new()
	obstacle_shape.size = Vector3(2.4,2.9,0.55)
	obstacle_col.shape = obstacle_shape
	obstacle.add_child(obstacle_col)
	root.add_child(obstacle)
	robot.set_drive_input(1,0,0,false,false)
	await _wait(105)
	robot.set_slide_input(true)
	var blocked_grind_ticks := 0
	var min_z: float = robot.core.global_position.z
	for i in 250:
		await physics_frame
		if robot.grinding:
			blocked_grind_ticks += 1
		min_z = minf(min_z,robot.core.global_position.z)
	_check(blocked_grind_ticks > 15 and min_z > -70.75, "real crossbeam interrupts grind without penetrating blocker")
	print("RAIL_BLOCKED ",JSON.stringify({"grind_ticks":blocked_grind_ticks,"min_z":min_z}))
	print("RAIL_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)
