extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
var failed: Array[String] = []
var checks := 0
var reached := false
var summit_count := 0
var entry_count := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("LIFT ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failed.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("LIFT_BACKEND ", JSON.stringify(backend))
	var path := "user://rustroll-lift-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	progress.bind(yard, robot, path)
	yard.bind_shortcut(robot, progress)
	var lift: AnimatableBody3D = yard.freight_lift
	yard.marker_reached.connect(func(id: String, _kind: String, _snapshot: Dictionary):
		if id == "yard_west_exit":
			reached = true
		if id == "yard_summit":
			summit_count += 1
		if id == "yard_entry":
			entry_count += 1)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	_check(not lift.interact() and progress.data.balance == 0, "remote unearned lift refused")
	# Explicit recovery fixture, not claimed as a traversed approach or score.
	robot.spawn_at(Transform3D(Basis.IDENTITY, lift.LOWER+Vector3(0,0.95,0)))
	await _wait(90)
	_check(lift._aboard(), "real wheel contact with stationary freight deck")
	_check(not lift.interact() and lift.trip == 0 and progress.data.unlocks.is_empty(), "unearned physical board cannot start lift")
	robot.spawn_at(robot.spawn_pose)
	await _wait(90)
	robot.set_drive_input(1,0,0,false,false)
	for i in 2600:
		await physics_frame
		if reached:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(30)
	_check(reached and summit_count == 1 and progress.data.balance >= 30, "actual ascent and descent earn bank")
	var balance: int = progress.data.balance
	_check(not lift.interact() and progress.data.balance == balance, "earned bank cannot spend remotely")
	# A separate physical boarding witness uses the explicit recovery API to
	# start at the dock; no score awarded and no scripted motion on the lift.
	# Return to the opening (normal recovery after bank), then navigate from
	# the start physically. The simpler fixture remains available for diagnosing
	# a real lift contact test separately from the dock navigation.
	var full_approach := "--full-approach" in OS.get_cmdline_user_args()
	if full_approach:
		robot.spawn_at(robot.spawn_pose)
		await _wait(90)
		robot.set_drive_input(0.22,0,0,false,false)
		for i in 500:
			await physics_frame
			if robot.wheel.global_position.z < -1.5:
				break
		robot.set_drive_input(0,0,0,false,true)
		await _wait(250)
		print("APPROACH_ENTRY ",robot.wheel.global_position," entries ",entry_count)
		_check(entry_count == 2,"second approach crosses real entry")
		for i in 240:
			await physics_frame
			var err := wrapf(PI*0.5-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
			robot.set_drive_input(0,clampf(err*1.6,-1.0,1.0),0,false,true)
			if absf(err) < 0.025:
				break
		await _wait(90)
		print("APPROACH_TURN ",robot.wheel.global_position," heading ",robot.heading)
		# Hold a gentle eastward steering correction along the boarding dock.
		for i in 1000:
			await physics_frame
			var err := wrapf(PI*0.5-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
			robot.set_drive_input(0.28,clampf(err*1.6,-0.5,0.5),0,false,false)
			if robot.wheel.global_position.x > 12.2:
				break
	else:
		robot.spawn_at(Transform3D(Basis(Vector3.UP, -PI/2), lift.LOWER+Vector3(-6.0,0.95,0)))
		await _wait(90)
	robot.set_drive_input(0.28,0,0,false,false)
	for i in 400:
		await physics_frame
		if robot.wheel.global_position.x > 12.2:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(270)
	_check(lift._aboard(), "ordinary motor crosses lower dock onto freight deck after bank")
	print("BOARD ",robot.core.linear_velocity.length()," ",robot.wheel.global_position, " ", progress.data)
	_check(lift.interact() and lift.trip == 1, "physical eligible interaction purchases and starts lift")
	_check(progress.data.balance == balance-Progress.LIFT_PRICE and Store.LIFT_ID in progress.data.unlocks, "exact single spend")
	var start: Vector3 = robot.wheel.global_position
	var aboard_ticks := 0
	var ticks := 0
	for i in 1600:
		await physics_frame
		ticks += 1
		aboard_ticks += int(lift._aboard())
		if i % 200 == 0:
			print("RIDE ", i," upright ",robot.core.global_basis.y.dot(Vector3.UP)," ", robot.wheel.global_position, " deck ",lift.position," onboard ",lift._aboard())
		if lift.trip == 2:
			break
	_check(lift.trip == 2 and lift.position.distance_to(lift.UPPER)<0.1, "shuttle physically reaches upper dock")
	_check(lift._aboard() and robot.wheel.global_position.y > 3.6 and robot.wheel.global_position.z < -46 and robot.core.global_basis.y.dot(Vector3.UP) > 0.7, "contact-carried rider travels up and along shuttle without pose driving")
	_check(aboard_ticks > ticks * 0.8 and progress.data.balance == balance-Progress.LIFT_PRICE and summit_count == 1, "ride stays mostly in contact, no fake score")
	_check(Store.read(path).data == progress.data, "purchase persisted exactly")
	# De-board under normal motor torque after lift is stationary. Facing east,
	# reverse exits onto the west dock; no hidden carrier.
	await _wait(30)
	robot.set_drive_input(-0.28,0,0,false,false)
	for i in 500:
		await physics_frame
		if robot.wheel.global_position.x < 9.6:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(220)
	_check(robot.wheel.global_position.x < 10.5 and robot.wheel.global_position.y > 3.5 and not lift._aboard(), "ordinary motor exits west onto upper dock")
	await _wait(160)
	_check(lift.trip == -1 or lift.trip == 0, "empty shuttle returns after rider leaves")
	_check(robot.wheel.global_position.y > 3.5 and robot.grounded, "dismounted rider remains supported on receiving dock")
	if full_approach:
		for i in 240:
			await physics_frame
			var err := wrapf(-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
			robot.set_drive_input(0,clampf(err*1.6,-1.0,1.0),0,false,true)
			if absf(err)<0.025:
				break
		robot.set_drive_input(0,0,0,false,true)
		await _wait(120)
		print("POST_LIFT ",robot.wheel.global_position," heading ",robot.heading)
		robot.set_drive_input(0.28,0,0,false,false)
		for i in 500:
			await physics_frame
			if summit_count > 1:
				break
		_check(summit_count == 2 and progress.state.begins_with("Summit earned"), "powered board-to-summit continuation reaches ordinary summit marker")
		_check(progress.data.balance == balance-Progress.LIFT_PRICE, "shortcut arrival alone cannot bank")
	print("LIFT_RESULT ",JSON.stringify({"checks":checks,"failed":failed,"ride_ticks":ticks,"contact_ticks":aboard_ticks,"start":str(start),"end":str(robot.wheel.global_position),"bank":progress.data.balance,"reference_only":not backend.verified_rapier}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	quit(0 if failed.is_empty() else 1)
