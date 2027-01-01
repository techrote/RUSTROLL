extends SceneTree
const RobotScene = preload("res://robot/roll_robot.tscn")
const Backend = preload("res://core/backend_probe.gd")
var robot: Node3D
var room: Node3D
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(value: bool, label: String) -> void:
	checks += 1
	print("RUSTROLL ", "PASS " if value else "FAIL ", label)
	if not value:
		failures.append(label)

func _wait_frames(count: int) -> void:
	for _i in count:
		await physics_frame

func _new_trial() -> void:
	if is_instance_valid(robot):
		robot.queue_free()
		await _wait_frames(3)
	robot = RobotScene.instantiate()
	robot.position = Vector3(0, 0.92, 3)
	room.add_child(robot)
	robot.set_drive_input(0, 0, 0, false, false)
	await _wait_frames(100)

func _turn_trial(slide: bool) -> Dictionary:
	await _new_trial()
	robot.set_slide_input(true)
	await _wait_frames(5)
	_check(not robot.sliding, "stationary wheel refuses slide")
	robot.set_slide_input(false)
	robot.set_drive_input(1.0, 0, 0, false, false)
	await _wait_frames(115)
	var start: Vector3 = robot.core.global_position
	var start_speed: float = robot.get_motion_snapshot().speed
	robot.set_drive_input(1.0, 0.82, 0.10, false, false)
	robot.set_slide_input(slide)
	var slide_ticks := 0
	var slip_sum := 0.0
	var max_slip := 0.0
	var friction_floor := 1.0
	for _i in range(80):
		await physics_frame
		var snap: Dictionary = robot.get_motion_snapshot()
		if snap.sliding:
			slide_ticks += 1
		var slip: float = absf(robot.core.linear_velocity.dot(robot.core.global_basis.x))
		slip_sum += slip
		max_slip = maxf(max_slip, slip)
		friction_floor = minf(friction_floor, snap.tyre_friction)
	var end_snap: Dictionary = robot.get_motion_snapshot()
	var result := {"start_speed": start_speed, "end_speed": end_snap.speed,
		"start": start, "end": robot.core.global_position, "travel": robot.core.global_position.distance_to(start),
		"slide_ticks": slide_ticks, "mean_lateral_slip": slip_sum / 80.0,
		"max_lateral_slip": max_slip, "minimum_friction": friction_floor}
	if slide:
		robot.set_slide_input(false)
		await _wait_frames(3)
		_check(not robot.sliding and is_equal_approx(robot.get_motion_snapshot().tyre_friction, robot.ROLL_GRIP), "key release restores native tyre material")
		robot.set_slide_input(true)
		await _wait_frames(3)
		_check(robot.sliding, "moving grounded wheel can reengage slide")
	robot.set_drive_input(0, 0, 0, false, true)
	await _wait_frames(4)
	_check(not robot.sliding and is_equal_approx(robot.get_motion_snapshot().tyre_friction, robot.ROLL_GRIP), "brake overrides held slide and restores grip")
	robot.set_slide_input(false)
	await _wait_frames(80)
	robot.set_drive_input(0, 0, 0, false, false)
	return result

func _run() -> void:
	var backend := Backend.inspect()
	var ref := "--reference-only" in OS.get_cmdline_user_args()
	if not backend.verified_rapier and not ref:
		push_error("RUSTROLL test refused: actual Rapier required (or explicit reference-only)")
		quit(2)
		return
	room = Node3D.new()
	root.add_child(room)
	var ground := StaticBody3D.new()
	ground.position = Vector3(0, -0.25, 0)
	room.add_child(ground)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(100, 0.5, 100)
	collider.shape = shape
	ground.add_child(collider)
	var grip := await _turn_trial(false)
	var slide := await _turn_trial(true)
	print("RUSTROLL_SLIDE_MATCHED ", JSON.stringify({"grip": grip, "slide": slide}))
	_check(grip.slide_ticks == 0 and is_equal_approx(grip.minimum_friction, 0.78), "ordinary driving retains native grip")
	_check(slide.slide_ticks > 40 and slide.minimum_friction < 0.10, "moving grounded wheel engages reduced native tyre friction")
	_check(grip.start_speed > 1.6 and absf(grip.start_speed - slide.start_speed) < 0.3, "matched physical approach speeds")
	_check(slide.mean_lateral_slip > grip.mean_lateral_slip * 1.20, "reduced grip produces greater actual lateral chassis slip")
	_check(slide.travel > 0.5 and slide.end_speed > 0.5, "slide remains physical moving travel")
	await _new_trial()
	robot.set_drive_input(1, 0, 0, false, false)
	await _wait_frames(115)
	robot.set_slide_input(true)
	robot.set_drive_input(1, 0, 0, true, false)
	await _wait_frames(45)
	_check(robot.sliding and robot.grounded and robot.charge > 0.8, "charged moving contact slide before hop")
	robot.set_drive_input(1, 0, 0, false, false)
	await _wait_frames(11)
	_check(not robot.grounded and not robot.sliding and is_equal_approx(robot.get_motion_snapshot().tyre_friction, robot.ROLL_GRIP), "airborne hold cannot enter slide")
	await _wait_frames(60)
	robot.set_drive_input(1, 0, 0, false, false)
	await _wait_frames(40)
	_check(robot.sliding, "held slide reengages only after real contact")
	robot.spawn_at(Transform3D(Basis.IDENTITY, Vector3(0, 0.92, 3)))
	await _wait_frames(4)
	_check(not robot.sliding and not robot.command_slide and robot.recoveries == 1, "explicit recovery clears slide and preserves physical restoration")
	print("RUSTROLL_SLIDE_RESULT ", JSON.stringify({"backend": backend, "reference_only": ref and not backend.verified_rapier,
		"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)
