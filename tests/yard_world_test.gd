extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const YardScene = preload("res://districts/dismantling_yard.tscn")
const RobotScene = preload("res://robot/roll_robot.tscn")
var failures: Array[String] = []
var checks := 0
var reached: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(value: bool, label: String) -> void:
	checks += 1
	print("YARD ", "PASS " if value else "FAIL ", label)
	if not value:
		failures.append(label)

func _wait_frames(count: int) -> void:
	for _i in count:
		await physics_frame

func _run() -> void:
	var backend := Backend.inspect()
	var reference := "--reference-only" in OS.get_cmdline_user_args()
	print("YARD_BACKEND ", JSON.stringify(backend))
	if not backend.verified_rapier and not reference:
		push_error("Yard test refused: verified Rapier or explicit reference-only required")
		quit(2)
		return
	var yard := YardScene.instantiate()
	root.add_child(yard)
	var robot := RobotScene.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	yard.marker_reached.connect(func(id: String, _kind: String, _snapshot: Dictionary):
		reached.append(id)
		print("YARD_REACHED ", id))
	# Real scrap uses the same collision layer to prove identity check, not layer-only filtering.
	var scrap := RigidBody3D.new()
	scrap.position = Vector3(-3.3, 2.2, -103)
	scrap.collision_layer = 2
	scrap.collision_mask = 1
	var ball := SphereShape3D.new()
	ball.radius = 0.25
	var col := CollisionShape3D.new()
	col.shape = ball
	scrap.add_child(col)
	root.add_child(scrap)
	robot.set_drive_input(0, 0, 0, false, false)
	await _wait_frames(100)
	_check(robot.grounded, "real wheel contacts opening")
	_check(reached.is_empty(), "nonplayer rigid body at exit cannot activate marker")
	# A real physical fall to the outer catch; no teleport or custody claim.
	var falling := RigidBody3D.new()
	falling.position = Vector3(-10.0, 2.0, -85)
	falling.collision_mask = 1
	var scrap_col := CollisionShape3D.new()
	scrap_col.shape = ball
	falling.add_child(scrap_col)
	root.add_child(falling)
	await _wait_frames(160)
	_check(absf(falling.global_position.y - (-1.65)) < 0.12, "loose physical scrap settles on catch apron")
	# Ordinary forward torque from actual initial start, no pose writes.
	robot.set_drive_input(1, 0, 0, false, false)
	var highest := -100.0
	var east := "--east" in OS.get_cmdline_user_args()
	for i in range(2600):
		await physics_frame
		highest = maxf(highest, robot.core.global_position.y)
		if i % 300 == 0:
			print("YARD_DRIVE ", i, " ", robot.core.global_position, " speed ", robot.core.linear_velocity.length())
		if east and robot.core.global_position.z < -44:
			var current: Vector3 = robot.core.global_position
			var desired_x := 6.0
			var aim := Vector3(desired_x, 0, current.z - 14.0)
			var difference := aim - current
			var actual_heading: Vector3 = robot.heading
			var error := wrapf(atan2(difference.x, -difference.z) - atan2(actual_heading.x, -actual_heading.z), -PI, PI)
			robot.set_drive_input(0.65, clampf(error * 1.1, -0.65, 0.65), 0, false, robot.core.linear_velocity.length() > 4.3)
		if ("yard_east_exit" if east else "yard_west_exit") in reached:
			break
	robot.set_drive_input(0, 0, 0, false, true)
	_check("yard_entry" in reached, "actual entry overlap")
	_check("yard_summit" in reached, "ordinary ascent reaches summit physically")
	var route := "east" if east else "west"
	var other := "west" if east else "east"
	_check("yard_" + route + "_entry" in reached and "yard_" + route + "_exit" in reached, route + " line reaches actual exit")
	_check("yard_" + other + "_exit" not in reached, route + " run does not falsely grant other exit")
	_check(robot.recoveries == 0, "no recovery or teleport during traversal")
	print("YARD_RESULT ", JSON.stringify({"reference_only":reference and not backend.verified_rapier,"highest":highest,"markers":reached,"checks":checks,"failures":failures}))
	quit(0 if failures.is_empty() else 1)
