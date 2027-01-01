extends SceneTree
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
	print("TURNTABLE ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("TURNTABLE_BACKEND ",JSON.stringify(backend))
	var earned := "--earned" in OS.get_cmdline_user_args()
	var approach := "--approach" in OS.get_cmdline_user_args()
	var path := "user://rustroll-turntable-test-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	# Valid saved progression precondition (synthetic, not a new earned-run
	# claim); positive/negative native movement below uses the actual session.
	if earned:
		var data := Store.fresh()
		data.summit_earned=true
		data.completed={"west":1}
		data.balance=55
		data.bests={"west:100":55}
		_check(Store.write(path,data)==OK,"valid prior-bank fixture saved")
	var yard := Yard.instantiate()
	root.add_child(yard)
	var robot := Robot.instantiate()
	robot.position = Vector3(0,.95,29) if approach else Vector3(3.2,.95,36.7)
	if approach:
		robot.rotation.y=PI
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	_check(progress.bind(yard,robot,path),"bind actual persisted progression")
	yard.bind_shortcut(robot,progress)
	var table: StaticBody3D = yard.sorting_turntable
	var original: Transform3D=table.global_transform
	var before: Dictionary=progress.data.duplicate(true)
	robot.set_drive_input(0,0,0,false,false)
	if approach:
		await _approach(robot,table)
	else:
		var contacts := 0
		var max_speed := 0.0
		for i in 180:
			await physics_frame
			if robot.grounded and table in robot.wheel.get_colliding_bodies():
				contacts+=1
			max_speed=maxf(max_speed,robot.wheel.linear_velocity.length())
		var p: Vector3=robot.wheel.global_position
		var angular_displacement := atan2(36.7-p.z,p.x)
		print("TURNTABLE_CARRY ",JSON.stringify({"earned":earned,"position":str(p),"theta":angular_displacement,"contacts":contacts,"peak_speed":max_speed,"tread_angle":table.tread.rotation.y}))
		_check(contacts>100 and robot.recoveries==0,"actual articulated wheel native disk contact, no recovery")
		_check(table.global_transform==original and robot.last_drive_torque==0.0,"static physical disk and zero drive torque")
		if earned:
			_check(table.powered and table.constant_angular_velocity.y>.4 and angular_displacement>.18 and max_speed>.3,"earned rotational field imparts actual tangential movement")
			_check(absf(table.tread.rotation.y)>.5,"tread follows enabled angular field")
		else:
			_check(not table.powered and table.constant_angular_velocity==Vector3.ZERO and absf(angular_displacement)<.03 and table.tread.rotation.y==0.0,"parked matched geometry produces no angular carry")
	_check(progress.data==before,"practice station cannot mint bank or completion")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	print("TURNTABLE_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)

func _approach(robot: Node3D, table: StaticBody3D) -> void:
	for i in 80:
		await physics_frame
	var actual := {}
	var waypoints := [Vector3(0,0,33.8),Vector3(3.2,0,36.2),Vector3(9.8,0,36.7)]
	var stage := 0
	for i in 1800:
		await physics_frame
		for body in robot.wheel.get_colliding_bodies():
			actual[body.name]=actual.get(body.name,0)+1
		var p: Vector3=robot.wheel.global_position
		var goal: Vector3=waypoints[stage]
		var distance := Vector2(p.x-goal.x,p.z-goal.z).length()
		if distance<1.2:
			if stage==waypoints.size()-1:
				break
			stage+=1
			goal=waypoints[stage]
		var error:=wrapf(atan2(goal.x-p.x,-(goal.z-p.z))-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(.30 if absf(error)<.85 else .07,clampf(error*1.3,-.8,.8),0,false,robot.wheel.linear_velocity.length()>2.3)
	robot.set_drive_input(0,0,0,false,true)
	print("TURNTABLE_APPROACH ",JSON.stringify({"contacts":actual,"stage":stage,"end":str(robot.wheel.global_position),"recoveries":robot.recoveries}))
	_check(actual.get("belt_turnaround",0)>5 and actual.get("turntable_approach",0)>5 and actual.get(table.name,0)>30 and actual.get("turntable_side_exit",0)>5,"connected existing turnaround, approach, actual disk and physical service exit")
	_check(stage==waypoints.size()-1 and robot.wheel.global_position.x>8.5 and robot.grounded and robot.recoveries==0,"parked table remains manually navigable without earning, no recovery")
