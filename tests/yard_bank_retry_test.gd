extends SceneTree
## One real ordinary descent, failed settlement save, then a retained receipt
## activates the existing native sorting table only after explicit retry.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool,label: String) -> void:
	checks += 1
	print("BANK_RETRY ", "PASS " if ok else "FAIL ",label)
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
	progress.bind(yard,robot,path)
	yard.bind_shortcut(robot,progress)
	robot.set_drive_input(0,0,0,false,true)
	return {"yard":yard,"robot":robot,"progress":progress}

func _free_session(s: Dictionary) -> void:
	s.progress.free()
	s.robot.free()
	s.yard.free()

func _finish(path: String, reference_only: bool) -> void:
	print("BANK_RETRY_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":reference_only}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	quit(0 if failures.is_empty() else 1)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("BANK_RETRY_BACKEND ",JSON.stringify(backend))
	var path := "user://rustroll-bank-retry-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var s := _session(path)
	var yard: Node3D = s.yard
	var robot: Node3D = s.robot
	var progress: Node = s.progress
	var table: StaticBody3D = yard.sorting_turntable
	var markers: Array[String] = []
	var receipts: Array = []
	var before_bytes := [""]
	progress.banked.connect(func(route: String, points: int): receipts.append([route,points]))
	yard.marker_reached.connect(func(id: String,_kind: String,_snapshot: Dictionary):
		markers.append(id)
		if id == "yard_west_exit":
			# Only after the genuine physical finish marker, before its deferred
			# next-frame settlement, redirect the test write to an absent folder.
			before_bytes[0] = FileAccess.get_file_as_string(path)
			progress.save_path = path+"-absent/blocked.json")
	await _wait(120)
	robot.set_drive_input(1,0,0,false,false)
	for i in range(3000):
		await physics_frame
		if "yard_west_exit" in markers:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(10)
	_check("yard_entry" in markers and "yard_summit" in markers and "yard_west_entry" in markers and "yard_west_exit" in markers and robot.recoveries==0,"actual ordinary ascent and west descent, no recovery")
	_check(before_bytes[0]!="" and FileAccess.get_file_as_string(path)==before_bytes[0] and Store.read(path).data.summit_earned,"exact saved summit retained at failed finish")
	_check(progress.data.balance==0 and progress.data.completed.is_empty() and receipts.is_empty(),"failed bank does not publish points, completion or signal")
	_check(not table.powered and table.constant_angular_velocity==Vector3.ZERO and not progress.salvage.service_available(),"first-earned physical table and skid service stay locked")
	if "--failure-only" in OS.get_cmdline_user_args():
		_free_session(s)
		_finish(path,not backend.verified_rapier)
		return
	var retained: Dictionary = progress._bank_retry.duplicate(true)
	_check(not retained.is_empty() and retained.route=="west" and retained.points>0 and progress.display_text().contains("U retry"),"one earned finish held with visible retry cue")
	_check(not progress.retry_pending_bank() and progress._bank_retry==retained and receipts.is_empty(),"failed retry retains exact accepted receipt, no duplicate")
	# Explicit post-finish recovery fixture to the real sorting disk, not a
	# claim of an ordinary completed return route or any additional scoring.
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(3.2,.95,36.7)))
	robot.set_drive_input(0,0,0,false,false)
	var parked_contacts := 0
	for i in 180:
		await physics_frame
		parked_contacts += int(robot.grounded and table in robot.wheel.get_colliding_bodies())
	var parked: Vector3 = robot.wheel.global_position
	var parked_theta := atan2(36.7-parked.z,parked.x)
	_check(robot.recoveries==1 and progress._bank_retry==retained and progress.display_text().contains("accepted finish retained"),"later recovery cannot erase a validated finish")
	_check(parked_contacts>100 and absf(parked_theta)<.035 and not table.powered,"actual rider contact on physically parked table before durable retry")
	progress.save_path = path
	# Deliver the ordinary game-local key handler a synthetic native U event;
	# no system keyboard hook or actual user input is claimed.
	var event := InputEventKey.new()
	event.physical_keycode = KEY_U
	event.pressed = true
	progress._unhandled_key_input(event)
	_check(progress._bank_retry.is_empty() and progress.data==retained.data and receipts==[["west",retained.award]],"U retry commits held receipt exactly once")
	_check(Store.read(path).data==progress.data and progress.save_notice.is_empty() and progress.salvage.service_available(),"exact saved first bank activates ordinary service access")
	_check(not progress.retry_pending_bank() and receipts.size()==1,"duplicate retry never scores again")
	var powered_contacts := 0
	for i in 180:
		await physics_frame
		powered_contacts += int(robot.grounded and table in robot.wheel.get_colliding_bodies())
	var powered_pos: Vector3 = robot.wheel.global_position
	var powered_theta := atan2(36.7-powered_pos.z,powered_pos.x)
	_check(table.powered and table.constant_angular_velocity.y>.4 and powered_contacts>100 and powered_theta-parked_theta>.15 and robot.last_drive_torque==0.0 and robot.recoveries==1,"durable first-power carries native rider with no extra drive or recovery")
	_check(progress.data==retained.data and receipts.size()==1,"physical transfer cannot award extra points")
	print("BANK_RETRY_NATIVE ",JSON.stringify({"award":retained.award,"parked_contacts":parked_contacts,"powered_contacts":powered_contacts,"parked_theta":parked_theta,"powered_theta":powered_theta,"position":str(powered_pos)}))
	_free_session(s)
	await _wait(3)
	s = _session(path)
	progress=s.progress
	yard=s.yard
	await _wait(5)
	_check(progress.data==retained.data and progress._bank_retry.is_empty() and yard.sorting_turntable.powered and not progress.retry_pending_bank(),"reopen exact committed bank and first-power, no replayable receipt")
	_free_session(s)
	_finish(path,not backend.verified_rapier)
