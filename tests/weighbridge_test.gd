extends SceneTree
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var checks:=0
var failures:Array[String]=[]

func _initialize() -> void:
	call_deferred("_run")
func _check(ok:bool,label:String) -> void:
	checks+=1
	print("WEIGHBRIDGE ","PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)
func _wait(n:int) -> void:
	for i in n:
		await physics_frame

func _run() -> void:
	var backend:=Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	var yard:=Yard.instantiate()
	root.add_child(yard)
	var bridge:Node3D=yard.weighbridge
	var deck:RigidBody3D=bridge.deck
	var start:Vector3=bridge.global_position
	await _wait(100)
	_check(absf(bridge.measured_tilt())<.01 and deck.global_position.distance_to(start)<.03,"empty actual native deck stays near level on its pivot")
	_check(bridge.axle.get_flag(HingeJoint3D.FLAG_USE_LIMIT) and not bridge.axle.get_flag(HingeJoint3D.FLAG_ENABLE_MOTOR),"native limited joint, no pose motor")
	var crossing:bool="--crossing" in OS.get_cmdline_user_args()
	var west:bool="--west" in OS.get_cmdline_user_args()
	var robot:=Robot.instantiate()
	if crossing:
		robot.position=Vector3(12.4,1.0,27)
		robot.rotation.y=-PI/2.0
	else:
		robot.position=start+Vector3(-2.55 if west else 2.55,1.12,0)
		robot.rotation.y=-PI/2.0
	root.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	var positive:=0.0
	var negative:=0.0
	var max_displacement:=0.0
	var peak_torque:=0.0
	var contacts:=0
	var contact_counts:Dictionary={}
	for i in 1500 if crossing else 240:
		await physics_frame
		for body in robot.wheel.get_colliding_bodies():
			contact_counts[body.name]=contact_counts.get(body.name,0)+1
		var tilt:float=bridge.measured_tilt()
		positive=maxf(positive,tilt)
		negative=minf(negative,tilt)
		peak_torque=maxf(peak_torque,absf(bridge.spring_torque))
		max_displacement=maxf(max_displacement,deck.global_position.distance_to(start))
		contacts+=int(robot.grounded and deck in robot.wheel.get_colliding_bodies())
		if crossing and i>70:
			robot.set_drive_input(.55,0,0,false,robot.wheel.linear_velocity.length()>3.1)
		if crossing and robot.wheel.global_position.x>30:
			break
	var final_pos:Vector3=robot.wheel.global_position
	print("WEIGHBRIDGE_CONTACT ",JSON.stringify({"crossing":crossing,"west":west,"max_positive":positive,"max_negative":negative,"max_pivot_shift":max_displacement,"peak_torque":peak_torque,"deck_contacts":contacts,"contacts":contact_counts,"robot_final":str(final_pos),"recoveries":robot.recoveries}))
	_check(contacts>30 and robot.recoveries==0,"actual articulated wheel contacts moving rigid deck, no recovery")
	_check(max_displacement<.12 and positive<bridge.MAX_TILT+.065 and negative>-(bridge.MAX_TILT+.065) and peak_torque<=bridge.TORQUE_LIMIT+.01,"physical axle holds pivot and bounded angle/actuator")
	if crossing:
		_check(contact_counts.get("weigh_approach",0)>10 and contact_counts.get("WeighDeck",0)>30 and contact_counts.get("weigh_exit",0)>10 and final_pos.x>29.8 and robot.grounded,"ordinary drive crosses approach, loaded hinge and real exit")
	else:
		_check(positive>.06 if west else negative<-.06,"opposite real off-centre loads tip deck in matching direction")
	# remove the local test load only, not a gameplay reposition.
	robot.free()
	await _wait(200)
	_check(absf(bridge.measured_tilt())<.025 and deck.global_position.distance_to(start)<.04,"actual unloaded joint returns toward level after load removed")
	print("WEIGHBRIDGE_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier,"backend":backend}))
	quit(0 if failures.is_empty() else 1)
