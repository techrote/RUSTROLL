extends SceneTree
const RobotScene = preload("res://robot/roll_robot.tscn")
const Backend = preload("res://core/backend_probe.gd")
var robot: Node3D
var failures: Array[String] = []
var checks := 0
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

func _run() -> void:
	var backend := Backend.inspect()
	var ref := "--reference-only" in OS.get_cmdline_user_args()
	var missing := "--expect-missing" in OS.get_cmdline_user_args()
	print("RUSTROLL_BACKEND ", JSON.stringify(backend))
	if missing:
		_check(not backend.verified_rapier, "missing backend correctly not admitted")
		quit(0 if failures.is_empty() else 1)
		return
	if not backend.verified_rapier and not ref:
		push_error("RUSTROLL test refused: actual Rapier required (or explicit reference-only)")
		quit(2)
		return
	var room := Node3D.new()
	root.add_child(room)
	var ground := StaticBody3D.new()
	ground.position = Vector3(0, -0.25, 0)
	room.add_child(ground)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(80, 0.5, 80)
	collider.shape = shape
	ground.add_child(collider)
	robot = RobotScene.instantiate()
	robot.position = Vector3(0, 0.92, 3)
	room.add_child(robot)
	robot.set_drive_input(0, 0, 0, false, false)
	await _wait_frames(100)
	_check(robot.grounded, "wheel contacts floor")
	_check(robot.core.is_in_group("rustroll_player_core") and not robot.wheel.is_in_group("rustroll_player_core"), "only physical core is score marker eligible")
	_check(robot.core.global_position.distance_to(robot.wheel.global_position) < 0.22, "hinge holds axle bodies")
	var start: Vector3 = robot.core.global_position
	robot.set_drive_input(1, 0, 0, false, false)
	await _wait_frames(110)
	var driven: Dictionary = robot.get_motion_snapshot()
	print("RUSTROLL_DRIVE ", JSON.stringify(driven))
	_check(robot.core.global_position.z < start.z - 0.6, "drive torque causes forward translation")
	_check(absf(driven.wheel_rate) > 1.0 and absf(driven.power) <= robot.MAX_DRIVE_TORQUE, "native axle rotates with bounded motor")
	var speed: float = driven.speed
	robot.set_drive_input(0, 0, 0, false, true)
	await _wait_frames(110)
	_check(robot.core.linear_velocity.length() < speed * 0.8, "active brake reduces physical speed")
	robot.set_drive_input(0, 0, 0, true, true)
	await _wait_frames(45)
	robot.set_drive_input(0, 0, 0, false, true)
	await _wait_frames(3)
	_check(robot.hops == 1 and robot.last_hop_impulse > 0.0, "charged ground hop emits one finite impulse")
	_check(robot.core.linear_velocity.y > 0.4, "hop raises measured native velocity")
	robot.set_drive_input(0, 0, 0, true, false)
	await _wait_frames(2)
	robot.set_drive_input(0, 0, 0, false, false)
	await _wait_frames(2)
	_check(robot.hops == 1, "immediate airborne repeat does not award hop")
	robot.spawn_at(Transform3D(Basis.IDENTITY, Vector3(0, 0.92, 3)))
	await _wait_frames(4)
	_check(robot.recoveries == 1 and robot.core.global_position.distance_to(Vector3(0, 0.92, 3)) < 0.25, "explicit recovery restores assembly")
	await _wait_frames(80)
	var origin: Vector3 = robot.core.global_position
	var original_forward: Vector3 = -robot.core.global_basis.z
	robot.set_drive_input(1, 0.65, 0.20, false, false)
	await _wait_frames(150)
	var turning: Dictionary = robot.get_motion_snapshot()
	print("RUSTROLL_TURN ", JSON.stringify(turning))
	_check(absf(robot.core.global_position.x - origin.x) > 0.25 and (-robot.core.global_basis.z).dot(original_forward) < 0.94,
		"steer changes native physical chassis heading and path")
	_check(turning.upright > 0.6, "assisted turn retains a broadly upright body")
	print("RUSTROLL_TEST_RESULT ", JSON.stringify({"reference_only": ref and not backend.verified_rapier,
		"backend": backend, "checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)
