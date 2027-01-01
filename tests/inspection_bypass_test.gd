extends SceneTree
## Native route and gate checks; robot never pose-written after initial fixture.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
var robot: Node3D
var yard: Node3D
var contacts: Dictionary = {}
var checks := 0
var failures: Array[String] = []
var gate_contact := 0
var furthest_x := 0.0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool,label: String) -> void:
	checks += 1
	print("INSPECTION ", "PASS " if ok else "FAIL ", label)
	if not ok:
		failures.append(label)

func _sample() -> void:
	furthest_x=maxf(furthest_x,robot.wheel.global_position.x)
	for b in robot.wheel.get_colliding_bodies():
		contacts[b.name] = contacts.get(b.name,0)+1
		if b == yard.inspection_gate.door:
			gate_contact += 1

func _wait(n: int) -> void:
	for i in n:
		await physics_frame
		_sample()

func _drive_to(target: Vector2, limit: int, tolerance := .75) -> bool:
	for i in limit:
		await physics_frame
		_sample()
		var p: Vector3=robot.wheel.global_position
		var d := target-Vector2(p.x,p.z)
		if d.length()<tolerance:
			print("INSPECTION_WAYPOINT ",target," ",p)
			return true
		if robot.recoveries>0:
			break
		var e:=wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow := d.length()<3.0
		robot.set_drive_input((.26 if slow else .48)*maxf(0.0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.70 or robot.wheel.linear_velocity.length()>(1.2 if slow else 2.6))
	robot.set_drive_input(0,0,0,false,true)
	print("INSPECTION_TIMEOUT ",target," ",robot.wheel.global_position)
	return false

func _stock_at(p: Vector3) -> RigidBody3D:
	var body:=RigidBody3D.new()
	body.position=p
	body.freeze=true
	body.collision_layer=8
	body.collision_mask=1
	var shape:=BoxShape3D.new()
	shape.size=Vector3(.4,.4,.4)
	var col:=CollisionShape3D.new()
	col.shape=shape
	body.add_child(col)
	root.add_child(body)
	return body

func _run() -> void:
	var backend := Backend.inspect()
	print("INSPECTION_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2)
		return
	yard=Yard.instantiate()
	root.add_child(yard)
	robot=Robot.instantiate()
	var reverse := "--reverse" in OS.get_cmdline_user_args()
	robot.position=Vector3(46,1.0,27) if reverse else Vector3(32,1.0,27)
	robot.rotation.y=PI/2.0 if reverse else -PI/2.0
	root.add_child(robot)
	var gate: Node3D=yard.inspection_gate
	if not is_instance_valid(gate):
		quit(3)
		return
	var negative := "--negative" in OS.get_cmdline_user_args()
	if not negative:
		yard.bind_player(robot.core)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(90)
	_check(gate.travel<.001 and gate.opening_count==0,"far pad leaves native panel shut")
	# Same native stock body cannot cause an opening while the panel is shut.
	var stock:=_stock_at(Vector3(41.1,.28,28.7))
	await _wait(125)
	_check(stock in gate.sweep.get_overlapping_bodies() and gate.travel<.001,"loose stock alone cannot authorize opening")
	var crossed:=await _drive_to(Vector2(35.8,27) if reverse else Vector2(43.8,27),650,.60)
	if negative:
		_check(not crossed and gate.travel<.001 and gate_contact>0 and furthest_x<39.6,"unbound wheel physically stopped by closed gate")
		print("INSPECTION_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"contacts":contacts,"furthest_x":furthest_x,"gate_contact":gate_contact,"recoveries":robot.recoveries,"negative":negative}))
		quit(0 if failures.is_empty() else 1)
		return
	_check(crossed and gate.opening_count==1 and gate.travel>gate.TRAVEL-.003 and gate_contact==0,"bound player opens and crosses moving native panel without collision")
	var pad:=await _drive_to(Vector2(32,27) if reverse else Vector2(46,27),450,.75)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(130)
	_check(pad and not gate.requested and gate.travel>gate.TRAVEL-.003 and stock in gate.sweep.get_overlapping_bodies(),"loose stock keeps previously opened panel clear after player leaves")
	stock.queue_free()
	await _wait(230)
	_check(gate.travel<.001 and absf(gate.door.position.y)<.001,"panel returns to closed physical pose after clearance")
	if reverse:
		_check(pad and robot.grounded and robot.recoveries==0 and contacts.get("weigh_far_pad",0)>20 and gate_contact==0,"reverse approach returns physically to weighbridge receiver")
		print("INSPECTION_REVERSE_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"contacts":contacts,"gate_contact":gate_contact,"recoveries":robot.recoveries,"end":str(robot.wheel.global_position)}))
		quit(0 if failures.is_empty() else 1)
		return
	var turn:=await _drive_to(Vector2(46,23),850,.65)
	var north:=await _drive_to(Vector2(46,12),1150,.75)
	var home:=await _drive_to(Vector2(46,5),1050,.75)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(65)
	_check(turn and north and home and contacts.get("inspection_road",0)>10 and contacts.get("inspection_corner",0)>10 and contacts.get("inspection_north",0)>20 and contacts.get("rustwash_turn",0)>20,"new physical through-road joins existing Rustwash home pad")
	_check(robot.grounded and robot.recoveries==0 and gate_contact==0,"full local continuation has no tipping recovery or panel collisions")
	print("INSPECTION_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"contacts":contacts,"furthest_x":furthest_x,"gate_contact":gate_contact,"recoveries":robot.recoveries,"end":str(robot.wheel.global_position)}))
	quit(0 if failures.is_empty() else 1)
