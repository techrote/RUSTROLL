extends SceneTree
const Robot = preload("res://robot/roll_robot.tscn")
const Backend = preload("res://core/backend_probe.gd")
var robot: Node3D
var rail: StaticBody3D
var catch_floor: StaticBody3D
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("RAIL_EXIT ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _box(name: String, size: Vector3, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = name
	body.position = pos
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	root.add_child(body)
	return body

func _trial(lean: float, reverse := false) -> Dictionary:
	if is_instance_valid(robot):
		robot.free()
		await _wait(2)
	robot = Robot.instantiate()
	robot.position = Vector3(0, 1.8, 0)
	robot.rotation.y = PI if reverse else 0.0
	root.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(90)
	robot.set_drive_input(1,0,0,false,false)
	await _wait(115)
	robot.set_slide_input(true)
	await _wait(15)
	var engaged: bool = robot.grinding
	var start: Vector3 = robot.wheel.global_position
	robot.set_drive_input(0,0,lean,false,false)
	var rail_ticks := 0
	var catch_ticks := 0
	var air_ticks := 0
	var bad_force_ticks := 0
	var force_peak := 0.0
	var low_guide := true
	var max_step := 0.0
	var prev := start
	for i in 180:
		await physics_frame
		var s: Dictionary = robot.get_motion_snapshot()
		var p: Vector3 = robot.wheel.global_position
		max_step = maxf(max_step, p.distance_to(prev))
		prev = p
		if s.grinding:
			rail_ticks += 1
			if absf(lean) == 1.0:
				low_guide = low_guide and absf(s.grind_guide_force) < 0.001
		if catch_floor in robot.wheel.get_colliding_bodies():
			catch_ticks += 1
		if robot.wheel.get_contact_count() == 0:
			air_ticks += 1
		if absf(s.grind_exit_force) > 0.001 and not s.grinding:
			bad_force_ticks += 1
		force_peak = maxf(force_peak,absf(s.grind_exit_force))
	var finish: Vector3 = robot.wheel.global_position
	var result := {"engaged":engaged,"rail_ticks":rail_ticks,"catch_ticks":catch_ticks,
		"air_ticks":air_ticks,"bad_force_ticks":bad_force_ticks,"force_peak":force_peak,
		"low_guide":low_guide,"dx":finish.x-start.x,"dy":finish.y-start.y,
		"dz":finish.z-start.z,"max_step":max_step,"recoveries":robot.recoveries,
		"end_grind":robot.grinding,"end_force":robot.grind_exit_force}
	print("RAIL_EXIT_TRIAL ",lean," reverse=",reverse," ",JSON.stringify(result))
	return result

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("RAIL_EXIT_BACKEND ", JSON.stringify(backend))
	catch_floor = _box("CatchDeck",Vector3(30,.3,60),Vector3(0,-.15,0))
	rail = _box("PracticeRail",Vector3(.75,.4,45),Vector3(0,1.0,0))
	rail.add_to_group("rustroll_grind_surface")
	rail.set_meta("surface_id","rail_exit_fixture")
	var neutral := await _trial(0)
	var partial := await _trial(.45)
	var right := await _trial(1)
	var left := await _trial(-1)
	var reverse := await _trial(1,true)
	_check(neutral.engaged and partial.engaged and right.engaged and left.engaged and reverse.engaged, "matched native rail entry")
	_check(neutral.rail_ticks>120 and neutral.catch_ticks==0 and neutral.force_peak==0 and absf(neutral.dx)<0.2, "no deliberate lean retains normal rail guide")
	_check(partial.force_peak==0 and partial.rail_ticks>120 and partial.catch_ticks==0, "partial lean preserves ordinary guide and does not force a dismount")
	_check(right.dx>0.7 and right.catch_ticks>30 and right.dy<-.9 and right.air_ticks>0 and not right.end_grind, "right exits real rail and lands on catch deck")
	_check(left.dx<-.7 and left.catch_ticks>30 and left.dy<-.9 and left.air_ticks>0 and not left.end_grind, "left exits real rail and lands on catch deck")
	_check(reverse.dx<-.7 and reverse.catch_ticks>30 and reverse.dy<-.9 and not reverse.end_grind, "reverse riding obeys rider-relative exit direction")
	for r in [right,left,reverse]:
		_check(r.low_guide and r.force_peak>20 and r.force_peak<=robot.GRIND_EXIT_FORCE+.001,"deliberate exit replaces centring with bounded lateral actuator")
		_check(r.bad_force_ticks==0 and r.end_force==0 and r.recoveries==0 and r.max_step<.25,"departure clears force, actual continuous motion, no reset")
	# Brake restores ordinary friction and prevents a held exit on ordinary floor.
	robot.set_drive_input(0,0,1,false,true)
	await _wait(3)
	_check(robot.grind_exit_force==0 and not robot.grinding and is_equal_approx(robot.tyre_material.friction,robot.ROLL_GRIP),"brake and nonrail contact refuse held exit")
	print("RAIL_EXIT_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)
