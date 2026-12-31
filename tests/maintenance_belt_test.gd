extends SceneTree
## Actual authored conveyor surface velocity, source fixture only.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
var failures := []
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	print("BELT ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _run() -> void:
	var backend := Backend.inspect()
	if not backend.verified_rapier and not "--reference-only" in OS.get_cmdline_user_args():
		quit(2)
		return
	print("BELT_BACKEND ",JSON.stringify(backend))
	var yard := Yard.instantiate()
	root.add_child(yard)
	if "--approach" in OS.get_cmdline_user_args():
		await _approach(yard, backend)
		return
	var active := "--stationary" not in OS.get_cmdline_user_args()
	var outbound: StaticBody3D = yard.maintenance_belts["belt_outbound"]
	var inbound: StaticBody3D = yard.maintenance_belts["belt_inbound"]
	if not active:
		outbound.constant_linear_velocity = Vector3.ZERO
		inbound.constant_linear_velocity = Vector3.ZERO
	var outbound_pose := outbound.global_transform
	var inbound_pose := inbound.global_transform
	var a := Robot.instantiate()
	a.position = Vector3(2.2, 0.95,18.25)
	root.add_child(a)
	var b := Robot.instantiate()
	b.position = Vector3(-2.2,0.95,18.25)
	root.add_child(b)
	# No drive torque or pose writes after spawn; actual wheel contacts.
	a.set_drive_input(0,0,0,false,false)
	b.set_drive_input(0,0,0,false,false)
	var ac := 0
	var bc := 0
	for i in 180:
		await physics_frame
		if a.grounded and outbound in a.wheel.get_colliding_bodies():
			ac += 1
		if b.grounded and inbound in b.wheel.get_colliding_bodies():
			bc += 1
	var da: float = a.wheel.global_position.z-18.25
	var db: float = b.wheel.global_position.z-18.25
	print("BELT_SAMPLE ",JSON.stringify({"active":active,"outbound":da,"inbound":db,"contact_a":ac,"contact_b":bc,"pose_a":str(a.wheel.global_position),"pose_b":str(b.wheel.global_position),"torque_a":a.last_drive_torque,"torque_b":b.last_drive_torque}))
	_check(ac>80 and bc>80,"both real articulated wheels contact their authored physical belts")
	_check(outbound.global_transform == outbound_pose and inbound.global_transform == inbound_pose,"physical deck remains static; movement is contact-mediated")
	_check(a.recoveries == 0 and b.recoveries == 0,"no recovery or pose resets")
	_check(absf(a.last_drive_torque)<0.01 and absf(b.last_drive_torque)<0.01,"zero command drive torque")
	if active:
		_check(da>0.50 and db< -0.50,"opposed surface velocities impart opposed real movement")
	else:
		_check(absf(da)<0.35 and absf(db)<0.35,"same geometry with surface motors stopped has near-zero drift")
	print("BELT_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)

# Start on the normal opening apron and propel via ordinary robot input.
func _approach(yard: Node3D, backend: Dictionary) -> void:
	var robot := Robot.instantiate()
	robot.position = Vector3(2.2,0.95,8)
	robot.rotation.y = PI
	root.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	for i in 90:
		await physics_frame
	var actual := {}
	for i in 900:
		await physics_frame
		for contact in robot.wheel.get_colliding_bodies():
			actual[contact.name] = actual.get(contact.name,0)+1
		var p: Vector3 = robot.wheel.global_position
		var v: Vector3 = robot.wheel.linear_velocity
		var error := wrapf(atan2(2.2-p.x,-(29.0-p.z))-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(.46, clampf(error*1.2,-.55,.55),0,false,v.length()>4.4)
		if p.z>27.4:
			break
	robot.set_drive_input(0,0,0,false,true)
	print("BELT_APPROACH ",JSON.stringify({"contacts":actual,"end":str(robot.wheel.global_position),"recoveries":robot.recoveries}))
	_check(actual.get("opening",0)>5 and actual.get("belt_approach",0)>5 and actual.get("belt_outbound",0)>50 and actual.get("belt_turnaround",0)>5,"actual ordinary route joins opening, powered deck and physical turnaround")
	_check(robot.wheel.global_position.z>27.4 and robot.grounded and robot.recoveries==0,"reached turnaround without recovery")
	print("BELT_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"reference_only":not backend.verified_rapier}))
	quit(0 if failures.is_empty() else 1)
