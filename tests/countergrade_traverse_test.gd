extends SceneTree
## Actual native contact route, plus passive grade versus flat control.
const Backend = preload("res://core/backend_probe.gd")
const Yard = preload("res://districts/dismantling_yard.tscn")
const Robot = preload("res://robot/roll_robot.tscn")
var robot: Node3D
var yard: Node3D
var contacts := {}
var checks := 0
var failures: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _check(ok: bool,label: String) -> void:
	checks+=1
	print("COUNTERGRADE ","PASS " if ok else "FAIL ",label)
	if not ok:
		failures.append(label)
func _sample() -> void:
	for b in robot.wheel.get_colliding_bodies():
		contacts[b.name]=contacts.get(b.name,0)+1
func _wait(n: int) -> void:
	for i in n:
		await physics_frame
		_sample()
func _go(target: Vector2, limit: int, tolerance := .7) -> bool:
	for i in limit:
		await physics_frame
		_sample()
		var p: Vector3=robot.wheel.global_position
		var d := target-Vector2(p.x,p.z)
		if d.length()<tolerance:
			robot.set_drive_input(0,0,0,false,true)
			print("COUNTERGRADE_WAYPOINT ",target," ",p)
			return true
		if robot.recoveries>0:
			break
		var e := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow := d.length()<3.0
		robot.set_drive_input((.26 if slow else .52)*maxf(0.0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.70 or robot.wheel.linear_velocity.length()>(1.2 if slow else 2.8))
	robot.set_drive_input(0,0,0,false,true)
	print("COUNTERGRADE_TIMEOUT ",target," ",robot.wheel.global_position)
	return false
func _turn(target: Vector2) -> void:
	robot.set_drive_input(0,0,0,false,true)
	await _wait(70)
	for i in 400:
		await physics_frame
		_sample()
		var p: Vector3=robot.wheel.global_position
		var d := target-Vector2(p.x,p.z)
		var e := wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(0,clampf(e*1.8,-1,1),0,false,true)
		if absf(e)<.03:
			break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(40)

func _run() -> void:
	var backend:=Backend.inspect()
	print("COUNTERGRADE_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2)
		return
	yard=Yard.instantiate()
	root.add_child(yard)
	if not 'countergrade_descent' in yard.surfaces:
		quit(3)
		return
	robot=Robot.instantiate()
	var coast := "--coast" in OS.get_cmdline_user_args()
	var flat := "--flat" in OS.get_cmdline_user_args()
	if coast or flat:
		robot.position=Vector3(70,2.68,27) if flat else Vector3(70,2.46,21.8)
		robot.rotation.y=0
	else:
		robot.position=Vector3(46,1.0,27)
		robot.rotation.y=-PI/2
	root.add_child(robot)
	yard.bind_player(robot.core)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	if coast or flat:
		_check(robot.grounded and robot.recoveries==0,"native initial settled support")
		var start: Vector3=robot.wheel.global_position
		robot.set_drive_input(0,0,0,false,false)
		var speed:=0.0
		for i in 180:
			await physics_frame
			_sample()
			speed=maxf(speed,-robot.wheel.linear_velocity.z)
		var finish: Vector3=robot.wheel.global_position
		var travel:=start.z-finish.z
		print("COUNTERGRADE_COAST ",JSON.stringify({"flat":flat,"travel":travel,"speed":speed,"start":str(start),"end":str(finish),"contacts":contacts,"recoveries":robot.recoveries}))
		if flat:
			_check(absf(travel)<.35 and speed<.30 and contacts.get("countergrade_descent",0)==0,"flat control has no downhill motion")
		else:
			_check(travel>1.0 and speed>.65 and contacts.get("countergrade_descent",0)>90 and finish.y<start.y-.10,"unpowered native descent gains speed under gravity")
		_check(robot.recoveries==0,"coasting never uses recovery")
	else:
		var up:=await _go(Vector2(63.5,27),1400,.65)
		var turn:=await _go(Vector2(70,27),900,.65)
		await _turn(Vector2(70,10))
		var down:=await _go(Vector2(70,11.5),1600,1.05)
		var home:=await _go(Vector2(70,7),900,.90)
		robot.set_drive_input(0,0,0,false,true)
		await _wait(60)
		var before_up: float=robot.get_motion_snapshot().upright
		robot.set_righting_input(true)
		await _wait(240)
		robot.set_righting_input(false)
		print('COUNTERGRADE_RIGHTING ',before_up,' -> ',robot.get_motion_snapshot().upright)
		await _turn(Vector2(63.8,7))
		print('COUNTERGRADE_BOTTOM_TURN ',robot.wheel.global_position,' heading ',robot.heading,' recoveries ',robot.recoveries)
		var link:=await _go(Vector2(63.8,7),1000,.62)
		await _wait(45)
		_check(up and contacts.get("inspection_corner",0)>20 and contacts.get("countergrade_approach",0)>100,"old inspection road joins actual elevated incline")
		_check(turn and contacts.get("countergrade_crest",0)>30,"ordinary steering traverses upper turn terrace")
		_check(down and contacts.get("countergrade_descent",0)>100,"native wheel descends raised channel")
		_check(home and link and contacts.get("countergrade_landing",0)>10 and contacts.get("countergrade_home_link",0)>10 and contacts.get("spillrail_home",0)>10,"lower actual deck reconnects around old curb to Spillrail home")
		_check(robot.grounded and robot.recoveries==0,"journey uses no recovery")
	print("COUNTERGRADE_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"contacts":contacts,"end":str(robot.wheel.global_position),"recoveries":robot.recoveries}))
	quit(0 if failures.is_empty() else 1)

