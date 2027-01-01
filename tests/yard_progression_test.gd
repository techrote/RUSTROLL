extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")

var failures: Array[String] = []
var count := 0
var route_reached := false
var bank_events := 0
var path := ""

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	count += 1
	print("PROGRESS ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait_frames(n: int) -> void:
	for i in n:
		await physics_frame

func _run() -> void:
	var backend := Backend.inspect()
	var reference := "--reference-only" in OS.get_cmdline_user_args()
	if not backend.verified_rapier and not reference:
		push_error("Progression test requires Rapier or explicit --reference-only")
		quit(2)
		return
	print("PROGRESS_BACKEND ", JSON.stringify(backend))
	path = "user://rustroll-progression-test-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	var veto_first := "--veto-first" in OS.get_cmdline_user_args()
	var veto := "--veto" in OS.get_cmdline_user_args() or veto_first
	var east := "--east" in OS.get_cmdline_user_args()
	var skip_ascent := "--skip-ascent" in OS.get_cmdline_user_args()
	var route := "east" if east else "west"
	if veto_first:
		yard.marker_reached.connect(func(id: String, _kind: String, _snapshot: Dictionary):
			if id == "yard_" + route + "_exit":
				robot.spawn_at(robot.spawn_pose))
	_check(progress.bind(yard, robot, path), "bind exact world and robot signals")
	progress.banked.connect(func(_route: String, _points: int): bank_events += 1)
	yard.marker_reached.connect(func(id: String, _kind: String, _snapshot: Dictionary):
		print("PROGRESS_MARKER ", id)
		if id == "yard_" + route + "_exit":
			route_reached = true
			# Real recovery begins inside actual exit overlap callback after
			# progression observed the finish: exact same physics tick.
			if veto and not veto_first:
				robot.spawn_at(robot.spawn_pose))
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
	await _wait_frames(120)
	_check(progress.data.balance == 0 and not route_reached and not progress.data.summit_earned, "nonplayer scrap cannot win")
	if skip_ascent:
		# Deliberately use the real recovery method to start on the chute
		# without actual entry/summit; no debug/spawn eligibility.
		robot.spawn_at(Transform3D(Basis.IDENTITY, Vector3(-3.3, 4.1, -60)))
		await _wait_frames(50)
	robot.set_drive_input(1, 0, 0, false, false)
	for i in range(2600):
		await physics_frame
		if east and robot.core.global_position.z < -44:
			var current: Vector3 = robot.core.global_position
			var difference := Vector3(6.0, 0, current.z - 14.0) - current
			var actual_heading: Vector3 = robot.heading
			var error := wrapf(atan2(difference.x, -difference.z) - atan2(actual_heading.x, -actual_heading.z), -PI, PI)
			robot.set_drive_input(0.65, clampf(error * 1.1, -0.65, 0.65), 0, false, robot.core.linear_velocity.length() > 4.3)
		if route_reached:
			break
	robot.set_drive_input(0, 0, 0, false, true)
	await _wait_frames(10)
	_check(route_reached, "actual motor reaches route exit")
	if skip_ascent:
		_check(not progress.data.summit_earned and bank_events == 0 and progress.data.balance == 0, "explicit spawn skips ascent but cannot bank")
	else:
		_check(progress.data.summit_earned, "real ascent awarded summit")
	if skip_ascent:
		_check(robot.recoveries == 1 and progress.data.completed.is_empty(), "no successful run from recovery-only chute")
	elif veto:
		_check(robot.recoveries == 1 and bank_events == 0 and progress.data.balance == 0 and progress.data.completed.is_empty(), "exact tick recovery vetoes bank")
	else:
		_check(robot.recoveries == 0 and bank_events == 1 and progress.data.balance >= 30 and progress.data.completed.get(route, 0) == 1, "legitimate run banks once")
		_check(progress.data.bests.get(route + ":100", 0) == progress.data.balance, "route/profile best")
		_check(not progress.buy_available_shortcut(Store.LIFT_ID, false), "unprovisioned lift cannot charge")
		var before: int = progress.data.balance
		# Synthetic world availability flag exercises only ledger semantics.
		_check(progress.buy_available_shortcut(Store.LIFT_ID, true), "synthetic available lift purchase once")
		_check(not progress.buy_available_shortcut(Store.LIFT_ID, true) and progress.data.balance == before - Progress.LIFT_PRICE, "duplicate purchase does not double spend")
	_check(progress.save_notice.is_empty(), "save succeeded")
	var reopened := Store.read(path)
	_check(reopened.ok and reopened.data == progress.data, "reopen exact bank, summit, best and unlock data")
	if skip_ascent:
		_check(not FileAccess.file_exists(path), "no save minted by unearned exit")
	var copy_data: Dictionary = reopened.data.duplicate(true)
	copy_data.version = 99
	_check(Store.write(path, copy_data) != OK and Store.read(path).data == progress.data, "unsupported save rejected without destroying valid disk")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{broken")
	f.close()
	_check(not Store.read(path).ok, "corrupt disk save is refused")
	print("PROGRESS_RESULT ", JSON.stringify({"reference_only": reference and not backend.verified_rapier, "route": route,"veto": veto, "veto_first": veto_first, "skip_ascent": skip_ascent, "bank_events": bank_events, "data": progress.data, "checks": count, "failures": failures}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	quit(0 if failures.is_empty() else 1)
