extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
const Custody = preload("res://save/salvage_store.gd")

var checks := 0
var failures: Array[String] = []
var bank_events := 0
var reached := false

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("EQUIPMENT_PROFILE ", "PASS " if ok else "FAIL ", label)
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
	_check(progress.bind(yard, robot, path), "bind actual yard and robot")
	progress.banked.connect(func(_id: String, _points: int): bank_events += 1)
	yard.marker_reached.connect(func(id: String, _kind: String, _snapshot: Dictionary):
		if id == "yard_west_exit":
			reached = true)
	robot.set_drive_input(0,0,0,false,true)
	return {"yard": yard, "robot": robot, "progress": progress}

func _free_session(session: Dictionary) -> void:
	session.progress.free()
	session.robot.free()
	session.yard.free()

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("EQUIPMENT_PROFILE_BACKEND ", JSON.stringify(backend))
	var path := "user://rustroll-equipment-profile-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var custody_path := path + ".salvage.json"
	var legacy := {"version":1, "balance":17, "summit_earned":true, "completed":{"west":1}, "bests":{"west:100":77}, "unlocks":[]}
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(legacy))
	f.close()
	var migrated := Store.read(path)
	_check(migrated.ok and migrated.data.version == 2 and migrated.data.bests == {"west:100:legacy":77} and migrated.data.balance == 17, "legacy unknown-setup PB and balance migrate losslessly")
	var roster := Custody.fresh()
	roster.parts[1] = Custody.record("mounted",Transform3D(Basis.IDENTITY,Custody.SKID_MOUNT_OFFSET),0.67,Vector3.ZERO,Vector3.ZERO,Custody.SKID_ID)
	_check(Custody.write(custody_path,roster)==OK, "persist actual fitted skid state")
	var s := _session(path)
	var robot: Node3D = s.robot
	var progress: Node = s.progress
	await _wait(100)
	_check(is_instance_valid(robot.mounted_skid) and robot.get_motion_snapshot().mounted_skid and progress._profile()=="100:skid", "restored physical compound mount selects fitted setup")
	_check(progress.display_text().contains("PB Skid fitted / 100% assist") and progress.display_text().contains("West –"), "HUD does not inherit unclassified PB")
	robot.set_drive_input(1,0,0,false,false)
	for i in range(3000):
		await physics_frame
		if reached:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(10)
	_check(reached and bank_events==1 and robot.recoveries==0, "actual fitted robot climbs, descends, banks once")
	var skid_points: int = progress.data.bests.get("west:100:skid",0)
	_check(skid_points>0 and progress.data.balance==17+skid_points and progress.data.completed.get("west",0)==2 and progress.data.bests.get("west:100:legacy",0)==77 and not progress.data.bests.has("west:100"), "fitted result separate; original unclassified PB preserved")
	_check(Store.read(path).data==progress.data, "v2 setup result reopens exactly")
	_check(progress.display_text().contains("West "+str(skid_points)), "HUD shows matching fitted PB")
	var invalid: Dictionary = progress.data.duplicate(true)
	invalid.bests["west:100:unknown"]=8
	_check(Store.write(path,invalid)!=OK and Store.read(path).data==progress.data, "unknown equipped profile cannot enter save")
	invalid=legacy.duplicate(true)
	invalid.bests["west:100:skid"]=8
	_check(Store.normalize(invalid).is_empty(), "v1 cannot claim a v2 profile")
	var earned: Dictionary = progress.data.duplicate(true)
	_free_session(s)
	await _wait(3)
	s = _session(path)
	robot = s.robot
	progress = s.progress
	await _wait(100)
	# Isolated lifecycle fixture: seed a pending finish, then use real
	# custody detachment at rest to exercise the exact event-order boundary.
	progress._pending={"frame":Engine.get_physics_frames(),"route":"west","profile":"100:skid","points":999}
	var salvage: Node = progress.salvage
	var valid_custody: String = salvage.path
	salvage.path="user://missing-profile-test-dir/failed.json"
	_check(not salvage.toggle_skid() and not progress._pending.is_empty(), "failed custody transfer does not invalidate a finish")
	salvage.path=valid_custody
	_check(salvage.toggle_skid() and progress._pending.is_empty() and not is_instance_valid(robot.mounted_skid), "committed native detach invalidates same-tick finish")
	await _wait(3)
	_check(progress.data==earned and bank_events==1, "invalidated attempt banks nothing")
	_check(progress._profile()=="100" and progress.display_text().contains("Bare wheel") and progress.display_text().contains("West –") and progress.display_text().contains("Legacy setup W 77"), "bare PB remains unclaimed and legacy visible after detach")
	# Independent boundary fixture: although the marker checked setup when
	# creating a pending bank, a changed assist before settlement must veto.
	progress._pending={"frame":Engine.get_physics_frames(),"route":"west","profile":"100","points":999}
	robot.set_assist_profile(0.5)
	await _wait(3)
	_check(progress.data==earned and bank_events==1 and progress._pending.is_empty(), "assist change during pending finish cannot bank")
	_check(progress.display_text().contains("50% assist") and progress.display_text().contains("West –"), "HUD separates assistance profiles")
	_free_session(s)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(custody_path))
	print("EQUIPMENT_PROFILE_RESULT ", JSON.stringify({"checks":checks,"failures":failures,"fitted_points":skid_points,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)
