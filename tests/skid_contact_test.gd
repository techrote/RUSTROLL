extends SceneTree
const Backend = preload("res://core/backend_probe.gd")
const Robot = preload("res://robot/roll_robot.tscn")
const Custody = preload("res://save/salvage_store.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("SKID_CONTACT ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _block(parent: Node3D, pos: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	body.position = pos
	parent.add_child(body)
	return body

func _fixture(mounted: bool) -> Dictionary:
	var stage := Node3D.new()
	root.add_child(stage)
	_block(stage, Vector3(0,-0.25,0), Vector3(30,0.5,30))
	var robot := Robot.instantiate()
	robot.position = Vector3(0,1.1,0)
	stage.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	# Isolated finite-body mount fixture, custody transfers covered in skid_mount_test.
	var item := RigidBody3D.new()
	item.mass = 1.2
	item.freeze = true
	item.collision_layer = 0
	item.collision_mask = 0
	item.set_meta("part_id", Custody.SKID_ID)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.68,0.24,0.42)
	collider.shape = shape
	item.add_child(collider)
	stage.add_child(item)
	if mounted:
		robot.fit_skid(item)
	return {"stage":stage,"robot":robot,"item":item,"shape":collider}

func _trial(deploy: bool) -> Dictionary:
	var f := _fixture(true)
	var robot: Node3D = f.robot
	await _wait(100)
	robot.set_skid_input(deploy)
	await _wait(5)
	_check(robot.skid_deployed==deploy, "requested deployment state")
	_check(f.shape.get_parent()==robot.core and is_equal_approx(robot.core.mass,11.2), "same native collider and mass")
	# A low rear obstacle touches the extended shoe ahead of the wheel.
	_block(f.stage,Vector3(0,0.20,2.0),Vector3(4,0.40,0.6))
	var contact_ticks := 0
	var first_contact_z := 999.0
	var max_z := -999.0
	robot.set_drive_input(-1,0,0,false,false)
	for i in 180:
		await physics_frame
		var snapshot: Dictionary = robot.get_motion_snapshot()
		max_z = maxf(max_z,robot.core.position.z)
		if snapshot.skid_contact:
			contact_ticks += 1
			first_contact_z = minf(first_contact_z,robot.core.position.z)
	var result := {"contact_ticks":contact_ticks,"first_contact_z":first_contact_z,"max_z":max_z}
	f.stage.free()
	await _wait(3)
	return result

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("SKID_CONTACT_BACKEND ",JSON.stringify(backend))
	var clear := _fixture(true)
	var robot: Node3D = clear.robot
	await _wait(100)
	var blocker := _block(clear.stage,robot.core.global_position+Vector3(0,0.15,0.79),Vector3(0.8,0.2,0.3))
	await _wait(2)
	robot.set_skid_input(true)
	await _wait(4)
	_check(robot.skid_blocked and not robot.skid_deployed, "blocked sweep retains stowed collider")
	blocker.free()
	await _wait(4)
	_check(robot.skid_deployed and not robot.skid_blocked, "deployment succeeds after obstruction removed")
	robot.set_skid_input(false)
	await _wait(4)
	_check(not robot.skid_deployed and not robot.get_motion_snapshot().skid_contact, "clear release stows")
	clear.stage.free()
	await _wait(3)
	var bare := _fixture(false)
	bare.robot.set_skid_input(true)
	await _wait(100)
	_check(not bare.robot.skid_deployed and not bare.robot.get_motion_snapshot().skid_contact, "no equipped item means no native shoe")
	bare.stage.free()
	await _wait(3)
	var stowed := await _trial(false)
	var deployed := await _trial(true)
	print("SKID_CONTACT_STOWED ",JSON.stringify(stowed))
	print("SKID_CONTACT_DEPLOYED ",JSON.stringify(deployed))
	_check(stowed.contact_ticks==0 and deployed.contact_ticks>0,"actual native contact owned by deployed shoe only")
	_check(deployed.first_contact_z<1.2,"shoe contacts obstacle before tyre reaches front edge")
	_check(stowed.max_z-deployed.max_z>0.25,"real collision limits reverse approach versus stowed control")
	print("SKID_CONTACT_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)
