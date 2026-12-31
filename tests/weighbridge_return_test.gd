extends SceneTree
## Rapier physical return from the load-sensitive weighbridge. Only the
## initial local fixture placement is synthetic; all movement is ordinary
## robot input and actual wheel contacts. No post-spawn pose writes.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
var robot: Node3D
var checks := 0
var failures: Array[String] = []
var contacts: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool,label: String) -> void:
	checks += 1
	print("WEIGH_RETURN ","PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)
func _sample() -> void:
	if robot.grounded:
		for body in robot.wheel.get_colliding_bodies():
			contacts[body.name] = contacts.get(body.name,0)+1
func _wait(n: int) -> void:
	for i in n:
		await physics_frame
		_sample()
func _drive_to(target: Vector2, limit: int, tolerance := .8) -> bool:
	for i in limit:
		await physics_frame
		_sample()
		var p: Vector3 = robot.wheel.global_position
		var d := target - Vector2(p.x,p.z)
		if d.length() < tolerance:
			print("WEIGH_RETURN_WAYPOINT ",target," ",p)
			return true
		if robot.recoveries > 0:
			return false
		var e := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow := d.length()<3.0
		robot.set_drive_input((.26 if slow else .55)*maxf(0.0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.7 or robot.wheel.linear_velocity.length()>(1.4 if slow else 3.1))
	robot.set_drive_input(0,0,0,false,true)
	print("WEIGH_RETURN_TIMEOUT ",target," ",robot.wheel.global_position)
	return false
func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier:
		print("WEIGH_RETURN_REFUSE ",JSON.stringify(backend))
		quit(2)
		return
	print("WEIGH_RETURN_BACKEND ",JSON.stringify(backend))
	var yard := Yard.instantiate()
	root.add_child(yard)
	robot=Robot.instantiate()
	robot.position=Vector3(12.4,1.0,27)
	robot.rotation.y=-PI/2.0
	root.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	# Begin with the same normal motor approach. Distinct continuation
	# starts at the reached exit and follows the outer return road.
	var min_tilt:=0.0
	var max_tilt:=0.0
	var bridge=yard.weighbridge
	await _wait(70)
	for i in 1500:
		await physics_frame
		_sample()
		min_tilt=minf(min_tilt,bridge.measured_tilt())
		max_tilt=maxf(max_tilt,bridge.measured_tilt())
		robot.set_drive_input(.55,0,0,false,robot.wheel.linear_velocity.length()>3.1)
		if robot.wheel.global_position.x > 30 or robot.recoveries > 0:
			break
	_check(contacts.get("weigh_approach",0)>10 and contacts.get("WeighDeck",0)>30 and contacts.get("weigh_exit",0)>10 and robot.wheel.global_position.x>30 and robot.recoveries==0,"actual load crossing to east receiver")
	_check(max_tilt>.06 and min_tilt<-.06,"deck tips in both directions under actual load")
	# From this point there is no second spawn or recovery.
	var pad:=await _drive_to(Vector2(32,27),650,.7)
	var broad_turn:=await _drive_to(Vector2(34.0,30.2),650,.75)
	var outer:=await _drive_to(Vector2(32,36.7),1000,.6)
	var second_turn:=await _drive_to(Vector2(29.0,36.7),800,.8)
	var back:=await _drive_to(Vector2(12,36.7),1800,.8)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(90)
	_check(pad and broad_turn and outer and second_turn and back and contacts.get("weigh_far_pad",0)>20 and contacts.get("weigh_service_return",0)>20 and contacts.get("weigh_return_clear",0)>40,"outer graded road physically connects receiver to old sorting pad")
	_check(contacts.get("turntable_service_pad",0)>15 and robot.grounded and robot.recoveries==0 and robot.wheel.global_position.distance_to(Vector3(12,.77,36.7))<1.8,"old service pad reached with no recovery")
	_check(absf(bridge.measured_tilt())<.025,"native unloaded deck returned level during the ride home")
	print("WEIGH_RETURN_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"contacts":contacts,"tilt":[min_tilt,max_tilt],"end":str(robot.wheel.global_position),"recoveries":robot.recoveries,"backend":backend}))
	quit(0 if failures.is_empty() else 1)
