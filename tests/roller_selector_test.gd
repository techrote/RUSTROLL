extends SceneTree
## Existing finite roller, real bay custody, game-local selector and native
## contact-field reversal. Prior bank fixture is synthetic and labeled.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
const Store = preload("res://save/progression_store.gd")
const SalvageStore = preload("res://save/salvage_store.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool,label: String) -> void:
	checks+=1
	print("ROLLER_SELECTOR ","PASS " if ok else "FAIL ",label)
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
	return {"yard":yard,"robot":robot,"progress":progress,"salvage":progress.salvage,"table":yard.sorting_turntable}
func _free_session(s: Dictionary) -> void:
	s.progress.free()
	s.robot.free()
	s.yard.free()
func _approach(robot: Node3D, point: Vector3, offset := 1.05) -> void:
	# Explicit local native fixtures separate custody/station checks from
	# a full route; no position changes during a contact witness.
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(point.x,.95,point.z+offset)))
	robot.set_drive_input(0,0,0,false,true)
	await _wait(120)
func _contact(s: Dictionary) -> Dictionary:
	var robot: Node3D=s.robot
	var table: StaticBody3D=s.table
	robot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(3.2,.95,36.7)))
	robot.set_drive_input(0,0,0,false,false)
	var ticks:=0
	var max_speed:=0.0
	var recoveries:int=robot.recoveries
	var original:Transform3D=table.global_transform
	for i in 180:
		await physics_frame
		ticks+=int(robot.grounded and table in robot.wheel.get_colliding_bodies())
		max_speed=maxf(max_speed,robot.wheel.linear_velocity.length())
	var p:Vector3=robot.wheel.global_position
	var result:Dictionary={"theta":atan2(36.7-p.z,p.x),"contacts":ticks,"peak":max_speed,
		"end":str(p),"rate":table.constant_angular_velocity.y,"no_resets":robot.recoveries==recoveries+1,
		"static":table.global_transform==original,"drive_torque":robot.last_drive_torque}
	print("ROLLER_SELECTOR_CONTACT ",JSON.stringify(result))
	return result
func _run() -> void:
	var backend:=Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("ROLLER_SELECTOR_BACKEND ",JSON.stringify(backend))
	var earned:bool="--earned" in OS.get_cmdline_user_args()
	var path:="user://rustroll-roller-selector-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	var custody:=path+".salvage.json"
	if earned:
		var seed:=Store.fresh()
		seed.summit_earned=true
		seed.completed={"west":1}
		seed.balance=55
		seed.bests={"west:100":55}
		_check(Store.write(path,seed)==OK,"valid prior bank fixture, not a new earned run")
	var s:=_session(path)
	var robot:Node3D=s.robot
	var salvage:Node3D=s.salvage
	var table:StaticBody3D=s.table
	var before:Dictionary=s.progress.data.duplicate(true)
	await _approach(robot,Vector3(0,0,30.1),0)
	_check(robot.grounded and not table.interact_reverse() and not s.progress.sorting_reverse_available(),"actual stopped dock refuses absent roller stock")
	var roller:RigidBody3D=salvage.bodies[SalvageStore.ID]
	var original_id:=roller.get_instance_id()
	await _approach(robot,roller.global_position)
	_check(salvage.collect(SalvageStore.ID) and salvage.carried_id()==SalvageStore.ID and not roller.visible,"actual reachable finite roller collected")
	await _approach(robot,SalvageStore.workshop_slot(SalvageStore.ID))
	salvage.path=path+"-absent/blocked.json"
	_check(not salvage.store_at_workshop() and salvage.carried_id()==SalvageStore.ID and not salvage.roller_parked() and not table.reverse_available(),"failed durable bay write cannot enable reverse or lose carried stock")
	salvage.path=custody
	_check(salvage.store_at_workshop() and salvage.roller_parked() and roller.get_instance_id()==original_id and SalvageStore.read(custody).roster.parts[0].state=="stored","same finite roller physically parked and durably stored")
	await _wait(4)
	_check(table.reverse_available()==earned and not table.interact_reverse(),"stored stock alone cannot enable unpaid table; remote selector refused even if earned")
	if earned:
		var forward:=await _contact(s)
		_check(forward.contacts>100 and forward.theta>.18 and forward.rate>.4 and forward.drive_torque==0 and forward.static and forward.no_resets,"default native forward field carries rider")
		_check(not table.interact_reverse() and not table.reverse_selected,"rider on disk cannot switch")
		await _approach(robot,Vector3(0,0,30.1),0)
		_check(robot.grounded and table.interact_reverse(),"actual stopped dock enables reverse with durable stock")
		await _wait(4)
		_check(table.reverse_selected and table.constant_angular_velocity.y<-.4 and table.status_text().contains("REVERSE"),"selection updates actual native field and display")
		var reverse:=await _contact(s)
		_check(reverse.contacts>100 and reverse.theta<-.18 and reverse.rate<-.4 and reverse.drive_torque==0 and reverse.static and reverse.no_resets,"opposite native angular movement without drive or pose writes")
		_check(not table.interact_reverse() and table.reverse_selected,"on-disk switch refused with reverse active")
	else:
		await _approach(robot,Vector3(0,0,30.1),0)
		_check(not table.interact_reverse() and not table.powered and table.constant_angular_velocity==Vector3.ZERO,"stored stock without bank leaves physical table parked")
	_check(s.progress.data==before,"selector never awards or consumes points")
	_free_session(s)
	await _wait(3)
	s=_session(path)
	robot=s.robot
	salvage=s.salvage
	table=s.table
	await _wait(4)
	_check(salvage.roller_parked() and table.reverse_available()==earned and not table.reverse_selected and is_equal_approx(table.constant_angular_velocity.y,.42 if earned else 0.0),"reopen preserves exact stock access but direction defaults forward")
	if earned:
		await _approach(robot,Vector3(0,0,30.1),0)
		var n := InputEventKey.new()
		n.physical_keycode=KEY_N
		n.pressed=true
		table._unhandled_key_input(n)
		await _wait(2)
		_check(table.reverse_selected and table.constant_angular_velocity.y<-.4,"reopened stored stock can select reverse via game-local N")
		n.echo=true
		table._unhandled_key_input(n)
		await _wait(2)
		_check(table.reverse_selected,"held key repeat does not oscillate selector")
		n.echo=false
		table._unhandled_key_input(n)
		await _wait(2)
		_check(not table.reverse_selected and table.constant_angular_velocity.y>.4,"second deliberate N returns forward")
		table._unhandled_key_input(n)
		await _wait(2)
		_check(table.reverse_selected,"third deliberate N returns reverse before reclaim")
	await _approach(robot,salvage.bodies[SalvageStore.ID].global_position)
	_check(salvage.collect(SalvageStore.ID) and not salvage.roller_parked() and SalvageStore.read(custody).roster.parts[0].state=="carried","same roller can be reclaimed; durable resource withdrawn")
	await _wait(4)
	_check(not table.reverse_available() and not table.reverse_selected and is_equal_approx(table.constant_angular_velocity.y,.42 if earned else 0.0),"reclaim withdraws reverse and restores original field")
	_check(s.progress.data==before and get_nodes_in_group("rustroll_salvage").size()==2,"no score or duplicate part")
	_free_session(s)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(custody))
	print("ROLLER_SELECTOR_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)
