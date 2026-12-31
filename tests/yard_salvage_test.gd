extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/salvage_store.gd")
var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("SALVAGE ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _make_session(path: String) -> Dictionary:
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	progress.bind(yard, robot, path)
	robot.set_drive_input(0,0,0,false,true)
	return {"yard":yard,"robot":robot,"progress":progress,"salvage":progress.salvage}

func _free_session(s: Dictionary) -> void:
	s.progress.free()
	s.robot.free()
	s.yard.free()

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("SALVAGE_BACKEND ", JSON.stringify(backend))
	var path := "user://rustroll-salvage-test-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var custody := path + ".salvage.json"
	var s := _make_session(path)
	var robot: Node3D = s.robot
	var salvage: Node3D = s.salvage
	await _wait(100)
	_check(get_nodes_in_group("rustroll_salvage").size()==2 and salvage.body.get_meta("part_id")==Store.ID, "two stable loose parts, retained roller")
	_check(not salvage.collect() and salvage.data.state=="loose", "remote collect refused")
	var node_id: int = salvage.body.get_instance_id()
	# Explicit local fixture approach: recovery puts the player several metres
	# from the part; all subsequent approach is ordinary motor torque.
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(3.15,0.95,2.8)))
	await _wait(100)
	robot.set_drive_input(0.23,0,0,false,false)
	for i in 400:
		await physics_frame
		if robot.core.global_position.distance_to(salvage.body.global_position)<1.13:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(50)
	print("APPROACH ",robot.core.global_position," spare ",salvage.body.global_position)
	_check(salvage.collect() and salvage.data.state=="carried" and not salvage.body.visible, "native motor approach permits nearby collect")
	_check(salvage.body.get_instance_id()==node_id and salvage.body.freeze, "same physical body stowed")
	_check(not salvage.collect() and get_nodes_in_group("rustroll_salvage").size()==2, "repeated pickup cannot duplicate")
	# Real stationary obstruction at the attempted release position.
	var block := StaticBody3D.new()
	block.position = robot.core.global_position + robot.heading*1.30 + Vector3.UP*0.30
	block.collision_layer = 1
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.8,0.8,0.8)
	var col := CollisionShape3D.new()
	col.shape = shape
	block.add_child(col)
	root.add_child(block)
	await _wait(3)
	_check(not salvage.release_spare() and salvage.data.state=="carried", "blocked release refused without losing custody")
	block.free()
	await _wait(3)
	_check(salvage.release_spare() and salvage.data.state=="loose" and salvage.body.get_instance_id()==node_id and salvage.body.visible, "clear release exposes same live body")
	_check(not salvage.release_spare(), "duplicate release refused")
	var released_y: float = salvage.body.global_position.y
	await _wait(100)
	_check(salvage.body.global_position.y < released_y-0.35, "released part falls under native gravity")
	var landed: Vector3 = salvage.body.global_position
	var rotation: Quaternion = salvage.body.global_basis.get_rotation_quaternion()
	robot.spawn_at(robot.spawn_pose)
	await _wait(100)
	_check(salvage.body.get_instance_id()==node_id and salvage.body.global_position.distance_to(landed)<0.10, "ordinary retry leaves loose part at physical landing")
	salvage.checkpoint()
	var saved := Store.read(custody)
	_check(saved.ok and saved.data.state=="loose" and absf(saved.data.condition-0.83)<0.001 and Store.pose(saved.data).origin.distance_to(landed)<0.1, "loose pose and condition persisted")
	_free_session(s)
	await _wait(2)
	s = _make_session(path)
	salvage = s.salvage
	robot = s.robot
	var reopened_pose: Transform3D = salvage.body.global_transform
	_check(reopened_pose.origin.distance_to(landed)<0.10 and absf(reopened_pose.basis.get_rotation_quaternion().dot(rotation))>0.99 and get_nodes_in_group("rustroll_salvage").size()==2, "reload reconstructs exact roster and same roller ID at saved landing and orientation")
	await _wait(100)
	# Physical impulse is a deliberately isolated recovery stress fixture:
	# it ejects the actual loose body beyond the catch apron, not the actor.
	# East now contains the real freight shuttle/dock and catches the old
	# horizontal impulse. Eject toward the actual open south edge instead.
	salvage.body.apply_central_impulse(Vector3(0,8,36))
	for i in 500:
		await physics_frame
		if salvage.data.state=="tray":
			break
	await _wait(80)
	_check(salvage.data.state=="tray" and salvage.body.global_position.distance_to(Store.TRAY)<0.5 and get_nodes_in_group("rustroll_salvage").size()==2, "offworld body physically falls then returns to visible tray once")
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(Store.TRAY.x,0.95,Store.TRAY.z-0.8)))
	await _wait(100)
	_check(salvage.collect() and salvage.data.state=="carried" and get_nodes_in_group("rustroll_salvage").size()==2, "physical tray part reclaimable")
	_free_session(s)
	await _wait(2)
	s = _make_session(path)
	salvage = s.salvage
	_check(salvage.data.state=="carried" and salvage.body.freeze and not salvage.body.visible and not salvage.collect() and get_nodes_in_group("rustroll_salvage").size()==2, "carried reload has no duplicate world part")
	_check(s.progress.data.balance==0 and not s.progress.data.summit_earned and s.progress.data.completed.is_empty(), "salvage cannot mint progression")
	var invalid: Dictionary = salvage.data.duplicate(true)
	invalid.rotation = [0,0,0,0]
	_check(Store.write(custody,invalid)!=OK and Store.read(custody).data.state=="carried", "invalid pose cannot overwrite last valid custody")
	_free_session(s)
	var f := FileAccess.open(custody,FileAccess.WRITE)
	f.store_string("{broken")
	f.close()
	await _wait(2)
	s = _make_session(path)
	_check(not s.salvage.enabled and get_nodes_in_group("rustroll_salvage").is_empty() and not s.salvage.collect(), "corrupt record fails closed instead of respawning stock")
	_free_session(s)
	_check(FileAccess.get_file_as_string(custody)=="{broken", "corrupt input untouched")
	print("SALVAGE_RESULT ", JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier,"landing":str(landed)}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(custody))
	quit(0 if failures.is_empty() else 1)
