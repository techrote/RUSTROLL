extends SceneTree
## Native game-local lift consequence of a durable transaction. The prior
## bank is a synthetic valid ledger fixture, not a claimed new driven run.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("PURCHASE ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _session(path: String) -> Dictionary:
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
	robot.set_drive_input(0,0,0,false,true)
	return {"yard":yard,"robot":robot,"progress":progress}

func _free_session(s: Dictionary) -> void:
	s.progress.free()
	s.robot.free()
	s.yard.free()

func _board(s: Dictionary) -> void:
	# Explicit test spawn at the lower dock: no forged marker or paid event.
	# The native robot/wheel settles onto the actual authored collision deck.
	var lift: AnimatableBody3D = s.yard.freight_lift
	s.robot.spawn_at(Transform3D(Basis.IDENTITY,lift.LOWER+Vector3(0,0.95,0)))
	s.robot.set_drive_input(0,0,0,false,true)
	await _wait(100)

func _finish(path: String, reference_only: bool) -> void:
	print("PURCHASE_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":reference_only}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	quit(0 if failures.is_empty() else 1)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("PURCHASE_BACKEND ", JSON.stringify(backend))
	var path := "user://rustroll-purchase-test-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var prior := Store.fresh()
	prior.summit_earned = true
	prior.completed = {"west":1}
	prior.bests = {"west:100":55}
	prior.balance = 55
	_check(Store.write(path,prior)==OK,"synthetic existing bank fixture persisted")
	var disk_before := FileAccess.get_file_as_string(path)
	var s := _session(path)
	var progress: Node = s.progress
	var robot: Node3D = s.robot
	var lift: AnimatableBody3D = s.yard.freight_lift
	var turntable: StaticBody3D = s.yard.sorting_turntable
	var signals := []
	progress.shortcut_unlocked.connect(func(id: String): signals.append(id))
	await _board(s)
	_check(lift._aboard() and robot.grounded and robot.core.linear_velocity.length()<0.8,"actual settled native contact at lower dock")
	_check(turntable.powered and turntable.constant_angular_velocity.length()>0.1,"separate previously earned turntable stays powered")
	var original: Vector3 = lift.position
	var original_pose: Vector3 = robot.wheel.global_position
	# Unwritable temporary destination: the established earned state remains
	# in this session but the new purchase must not escape durable custody.
	progress.save_path = path+"-absent-directory/blocked.json"
	_check(not lift.interact(),"real aboard lift refuses undurable purchase")
	_check(progress.data==prior and signals.is_empty() and lift.trip==0,"failed purchase preserves balance, unlocks, signals and trip")
	_check(progress.save_notice.contains("balance and lift unchanged") and FileAccess.get_file_as_string(path)==disk_before,"retry notice and exact prior durable bytes")
	await _wait(60)
	_check(lift.position.distance_to(original)<0.001 and robot.wheel.global_position.distance_to(original_pose)<0.15 and turntable.powered,"native deck remains parked while independent turntable stays enabled")
	if "--failure-only" in OS.get_cmdline_user_args():
		_free_session(s)
		_finish(path,not backend.verified_rapier)
		return
	progress.save_path = path
	progress.save_ok = false # Synthetic loaded-session-unavailable guard control.
	_check(not lift.interact() and progress.data==prior and lift.trip==0 and signals.is_empty(),"unavailable session refuses paid mechanism")
	progress.save_ok = true
	_check(lift.interact() and lift.trip==1,"same real contact can retry after save is writable")
	_check(progress.data.balance==55-Progress.LIFT_PRICE and progress.data.unlocks==[Store.LIFT_ID] and signals==[Store.LIFT_ID],"one committed spend and unlock signal")
	_check(Store.read(path).data==progress.data and progress.save_notice.is_empty(),"exact durable transaction and notice cleared")
	var aboard_ticks := 0
	var recoveries_before: int = robot.recoveries
	for i in 180:
		await physics_frame
		aboard_ticks += int(lift._aboard())
	_check(lift.position.z < original.z-3.0 and robot.wheel.global_position.z < original_pose.z-2.0 and aboard_ticks>100,"actual contact-carried departure after durable purchase")
	_check(robot.recoveries==recoveries_before,"ride introduces no recovery beyond explicit board fixture")
	_check(not lift.interact() and progress.data.balance==25 and signals.size()==1,"moving lift cannot spend twice")
	var bank_after: Dictionary = progress.data.duplicate(true)
	print("PURCHASE_RIDE ",JSON.stringify({"aboard_ticks":aboard_ticks,"lift":str(lift.position),"wheel":str(robot.wheel.global_position),"recoveries":robot.recoveries}))
	_free_session(s)
	await _wait(3)
	s = _session(path)
	progress=s.progress
	robot=s.robot
	lift=s.yard.freight_lift
	signals.clear()
	progress.shortcut_unlocked.connect(func(id: String): signals.append(id))
	await _board(s)
	_check(lift._aboard() and progress.data==bank_after and s.yard.sorting_turntable.powered,"reopened durable restoration and independent earned transport")
	_check(lift.interact() and lift.trip==1 and progress.data==bank_after and signals.is_empty(),"already purchased mechanism usable without another spend or unlock")
	_check(Store.read(path).data==bank_after,"reopened use preserves exact ledger")
	_free_session(s)
	_finish(path,not backend.verified_rapier)
