extends SceneTree
## Native normal-input traversal of earned physical rotating gantry and return.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
const Progress = preload("res://progression/yard_progression.gd")
var failures := []
var reached := []
var checks := 0
var robot: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("CRANE ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _go(target: Vector2, throttle: float, limit := 1100, tolerance := 0.9, approach := false) -> bool:
	for i in limit:
		await physics_frame
		var pos: Vector3 = robot.wheel.global_position
		var d := Vector2(target.x-pos.x,target.y-pos.z)
		if d.length() < tolerance:
			print("CRANE_WAYPOINT ",target," ",pos," heading ",robot.heading)
			return true
		var error := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow := approach and d.length()<4.0
		robot.set_drive_input((minf(throttle,0.20 if target.y==-88.0 else 0.28) if slow else throttle) * maxf(0.0,cos(error)),clampf(error*1.8,-1,1),0,false,absf(error)>0.7 or (slow and robot.core.linear_velocity.length()>(1.2 if target.y==-88.0 else 2.0)))
		if i%180 == 0:
			print("CRANE_DRIVE ", i," ",pos," heading ",robot.heading," err ",error)
	return false

func _turn(target: Vector2) -> void:
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	for i in 400:
		await physics_frame
		var p: Vector3 = robot.wheel.global_position
		var d := target-Vector2(p.x,p.z)
		var e := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(0,clampf(e*1.8,-1,1),0,false,true)
		if absf(e)<0.025:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(50)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("CRANE_BACKEND ",JSON.stringify(backend))
	var yard := Yard.instantiate()
	root.add_child(yard)
	robot = Robot.instantiate()
	# Negative uses an explicit fixture spawn; positive starts at ordinary START.
	var negative := "--unearned" in OS.get_cmdline_user_args()
	robot.position = Vector3(25,1.3,-87.5) if negative else yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress := Progress.new()
	root.add_child(progress)
	var save_path := "user://rustroll-crane-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	progress.bind(yard,robot,save_path)
	yard.bind_shortcut(robot,progress)
	yard.marker_reached.connect(func(id: String, _kind: String, _snap: Dictionary): reached.append(id))
	robot.set_drive_input(0,0,0,false,true)
	await _wait(250)
	var bridge: AnimatableBody3D = yard.crane_bridge
	_check(absf(bridge.rotation.y-PI*0.5)<0.001 and bridge.phase==0 and bridge.global_position.distance_to(Vector3(25,.35,-78))<.001,"gantry physically parked at authored pivot, not world origin")
	if negative:
		_check(robot.grounded and robot.wheel.global_position.distance_to(Vector3(25,.95,-87.5))<1.1,"unearned fixture reaches genuinely grounded control")
		_check(progress.data.balance==0 and not bridge.earned() and not bridge.interact(),"fresh grounded player denied; no bank or forged unlock")
		await _wait(360)
		_check(bridge.phase==0 and absf(bridge.rotation.y-PI*0.5)<0.001,"refusal leaves physical deck parked")
	else:
		# Normal start and east descent from established proven steering; no pose edits.
		for i in range(3000):
			await physics_frame
			var p: Vector3 = robot.core.global_position
			var err := wrapf(atan2((6.0 if p.z < -44 else 0.0)-p.x,14.0)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
			robot.set_drive_input(0.30 if p.z < -87 else 0.8,clampf(err*1.1,-0.65,0.65),0,false,robot.core.linear_velocity.length()>(2.5 if p.z < -87 else 5.0))
			if i%300==0:
				print("CRANE_START ",i," ",p," heading ",robot.heading," rec ",robot.recoveries," grounded ",robot.grounded)
			if "yard_east_exit" in reached:
				break
			if robot.recoveries>0:
				break
		await _wait(3)
		_check("yard_east_exit" in reached and "yard_summit" in reached and progress.data.completed.get("east",0)==1 and progress.data.balance>0,"ordinary ascent and east descent truly banked")
		if not failures.is_empty():
			print("CRANE_RESULT ",JSON.stringify({"checks":checks,"fails":failures,"markers":reached,"balance":progress.data.balance}))
			quit(1)
			return
		var saved_balance: int = progress.data.balance
		_check(bridge.earned() and not bridge.interact(),"earned cannot move bridge remotely")
		var finish_ok := await _go(Vector2(6.1,-110),0.24,1000,1.0,true)
		await _turn(Vector2(25,-110))
		var turn_ok := await _go(Vector2(25,-110),0.28,1500,1.0,true)
		await _turn(Vector2(25,-87.5))
		var control_ok := await _go(Vector2(25,-88.0),0.24,2600,0.65,true)
		robot.set_drive_input(0,0,0,false,true)
		await _wait(110)
		_check(finish_ok and turn_ok and control_ok and robot.grounded and "yard_crane_control" in reached,"physically entered Crane Graveyard via east exit and stopped at real control")
		print("CRANE_CONTROL_STOP ",robot.wheel.global_position," speed ",robot.core.linear_velocity.length()," grounded ",robot.grounded," contacts ",robot.wheel.get_colliding_bodies())
		var accepted: bool = bridge.interact()
		_check(accepted and bridge.phase==1,"local grounded earned request accepted")
		if not accepted:
			quit(1)
			return
		await _wait(1)
		await _wait(120)
		_check(bridge.phase==1 and bridge.rotation.y<PI*0.5 and bridge.rotation.y>0.0,"finite moving gantry between poses")
		await _wait(220)
		_check(bridge.phase==2 and absf(bridge.rotation.y)<0.001,"rotated physical bridge aligned")
		await _turn(Vector2(25,-72))
		var contact_ticks := 0
		var crossing_ok := false
		for i in range(1600):
			await physics_frame
			var p: Vector3 = robot.wheel.global_position
			if bridge in robot.wheel.get_colliding_bodies():
				contact_ticks += 1
			if p.z>-70.5:
				crossing_ok=true
				break
			var err := wrapf(atan2(25.0-p.x,-14.0)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
			robot.set_drive_input(.35*maxf(0.0,cos(err)),clampf(err*1.8,-1,1),0,false,robot.core.linear_velocity.length()>2.5)
		_check(crossing_ok and contact_ticks>120 and robot.recoveries==0,"actual wheel swept across gantry on solver contacts")
		if not crossing_ok:
			print("CRANE_CROSS_BLOCKED ",robot.wheel.global_position," contacts ",robot.wheel.get_colliding_bodies()," ticks ",contact_ticks)
			quit(1)
			return
		var rack_ok := await _go(Vector2(25,-45),0.55,2600,.8)
		var home_turn_ok := await _go(Vector2(25,4),0.35,2500,1.0,true)
		await _turn(Vector2(1,4))
		var home_ok := await _go(Vector2(1,4),0.28,1900,1.0,true)
		_check(rack_ok and home_turn_ok and home_ok and robot.grounded and robot.recoveries==0 and "yard_crane_rack" in reached,"climbed through crane rack and returned to original apron without recoveries")
		_check(progress.data.balance==saved_balance and progress.data.completed.get("east",0)==1 and progress.data.completed.get("west",0)==0,"no extra bank, purchase or completion from return machinery")
		print("CRANE_CONTACT_TICKS ",contact_ticks," final ",robot.wheel.global_position)
	print("CRANE_RESULT ",JSON.stringify({"checks":checks,"fails":failures,"markers":reached,"balance":progress.data.balance,"reference_only":not backend.verified_rapier}))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path+".salvage.json"))
	quit(0 if failures.is_empty() else 1)
