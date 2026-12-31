extends SceneTree
## Local native impact chamber: physically fit once through persisted custody.
## Controlled approach velocities isolate impact mechanics; not a route run.
const Backend = preload("res://core/backend_probe.gd")
const Robot = preload("res://robot/roll_robot.tscn")
const Salvage = preload("res://inventory/yard_salvage.gd")
const Store = preload("res://save/salvage_store.gd")
var checks := 0
var failures: Array[String] = []
var events := []
var path: String

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("IMPACT ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _block(parent: Node3D, pos: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	body.position = pos
	parent.add_child(body)
	return body

func _session(create: bool) -> Dictionary:
	var stage := Node3D.new()
	root.add_child(stage)
	_block(stage,Vector3(0,-0.25,0),Vector3(30,.5,30))
	var robot := Robot.instantiate()
	robot.position = Vector3(0,1.1,0)
	stage.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	if create:
		var roster := Store.fresh()
		roster.parts[1] = Store.record("mounted",Transform3D(Basis.IDENTITY,Store.SKID_MOUNT_OFFSET),1.0,Vector3.ZERO,Vector3.ZERO,Store.SKID_ID)
		_check(Store.write(path,roster)==OK,"seed installed serviced skid")
	var salvage := Salvage.new()
	stage.add_child(salvage)
	_check(salvage.bind(robot,path,func(): return true),"bind exact finite roster")
	robot.part_detached.connect(func(id: String, pose: Transform3D, impulse: Vector3): events.append({"id":id,"position":pose.origin,"impulse":impulse}))
	return {"stage":stage,"robot":robot,"salvage":salvage,"skid":salvage.bodies[Store.SKID_ID]}

func _trial(speed: float, deploy: bool, obstacle: bool, fail_write := false) -> Dictionary:
	events.clear()
	var f := _session(true)
	var robot: Node3D = f.robot
	var salvage: Node3D = f.salvage
	await _wait(100)
	robot.set_skid_input(deploy)
	await _wait(5)
	if obstacle:
		_block(f.stage,Vector3(0,.20,2.5),Vector3(4,.40,.6))
	if fail_write:
		salvage.path = path + "/missing-directory/save.json"
	robot.set_drive_input(-1,0,0,false,false)
	robot.core.linear_velocity = Vector3(0,0,speed)
	robot.wheel.linear_velocity = Vector3(0,0,speed)
	var contact_ticks := 0
	var max_speed := 0.0
	var last_pose := Vector3.ZERO
	for i in 80:
		await physics_frame
		max_speed = maxf(max_speed,robot.core.linear_velocity.length())
		if robot.get_motion_snapshot().skid_contact:
			contact_ticks += 1
		if not events.is_empty():
			last_pose = robot.core.global_position
			break
	var result := {"contact_ticks":contact_ticks,"max_speed":max_speed,"state":salvage.roster.parts[1].state,"condition":salvage.roster.parts[1].condition,"event_count":events.size()}
	if not events.is_empty():
		_check(events[0].id==Store.SKID_ID and events[0].position.distance_to(last_pose)<1.7,"same ID released adjacent to strike")
		_check(robot.mounted_skid==null and f.skid.visible and not f.skid.freeze and f.skid.get_node("Shape").shape.size==salvage.SKID_SIZE and is_equal_approx(robot.core.mass,10.0),"real compound loses mass/collider; damaged shoe is physical")
		_check(Store.read(path).roster.parts[1].state=="loose","damage transaction already persisted")
		await _wait(60)
		_check(events.size()==1 and salvage.roster.parts.size()==2,"no duplicate release or new identity")
	if fail_write:
		_check(salvage.notice.contains("write failed") and Store.read(path).roster.parts[1].state=="mounted" and robot.mounted_skid==f.skid and is_equal_approx(robot.core.mass,11.2),"failed durable write retains original installed collider, identity, and record")
	f.stage.free()
	await _wait(3)
	return result

func _approach(robot: Node3D, point: Vector3) -> void:
	# Local station fixtures only; the released part remains where physics left it.
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(point.x,0.95,point.z+1.05)))
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("IMPACT_BACKEND ",JSON.stringify(backend))
	path="user://rustroll-impact-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var no_obstacle := await _trial(7.0,true,false)
	var stowed := await _trial(7.0,false,true)
	var minor := await _trial(1.4,true,true)
	var failed_write := await _trial(7.0,true,true,true)
	var severe := await _trial(7.0,true,true)
	print("IMPACT_RESULTS ",JSON.stringify({"clear":no_obstacle,"stowed":stowed,"minor":minor,"failed_write":failed_write,"severe":severe}))
	_check(no_obstacle.state=="mounted" and no_obstacle.event_count==0,"fast clear travel retains pad")
	_check(stowed.state=="mounted" and stowed.event_count==0,"non-shoe contact retains pad")
	_check(minor.state=="mounted" and minor.event_count==0,"minor scrape retains pad")
	_check(failed_write.state=="mounted" and failed_write.condition==1.0 and failed_write.event_count==0 and failed_write.contact_ticks>0,"same severe physical strike on failed write emits no event")
	_check(severe.state=="loose" and is_equal_approx(severe.condition,.67) and severe.event_count==1,"severe owned-shoe strike sheds serviced pad")
	var reopened := _session(false)
	_check(reopened.robot.mounted_skid==null and reopened.salvage.roster.parts[1].condition==.67 and reopened.skid.visible and reopened.skid.get_node("Shape").shape.size==reopened.salvage.SKID_SIZE,"reopen restores same damaged loose shoe")
	await _wait(100)
	var reopened_robot: Node3D = reopened.robot
	var reopened_salvage: Node3D = reopened.salvage
	await _approach(reopened_robot,reopened.skid.global_position)
	_check(reopened_salvage.collect(Store.SKID_ID),"collect the actual loose damaged body after reopening")
	await _approach(reopened_robot,Store.workshop_slot(Store.SKID_ID))
	_check(reopened_salvage.store_at_workshop(),"store recovered shoe at matching workshop")
	_check(reopened_salvage.service_stored_skid() and reopened_salvage.skid_serviced(),"existing earned access repairs lost material again")
	_check(reopened_salvage.collect(Store.SKID_ID) and reopened_salvage.toggle_skid() and reopened_robot.mounted_skid==reopened.skid,"same ID refits with restored collider and mass")
	reopened.stage.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("IMPACT_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)
