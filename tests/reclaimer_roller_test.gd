extends SceneTree
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var yard: Node3D
var robot: Node3D
var drum: RigidBody3D
var checks:=0
var failures:=0
var touches:=0
var peak_spin:=0.0
var surfaces:={}
func _initialize()->void:
	call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	if not ok: failures+=1
	print("ROLLER ", "PASS " if ok else "FAIL ", label)
func _sample()->void:
	for b in robot.wheel.get_colliding_bodies():
		surfaces[b.name]=surfaces.get(b.name,0)+1
		if b==drum: touches+=1
	peak_spin=maxf(peak_spin,drum.angular_velocity.length())
func _wait(n:int)->void:
	for i in n:
		await physics_frame
		_sample()
func _go(target:Vector2,limit:int)->bool:
	for i in limit:
		await physics_frame
		_sample()
		var p:Vector3=robot.wheel.global_position
		var d:=target-Vector2(p.x,p.z)
		if d.length()<.8:
			robot.set_drive_input(0,0,0,false,true)
			print("ROLLER_WAYPOINT ",target," ",p)
			return true
		if robot.recoveries>0: break
		var e:=wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow:=d.length()<3.
		robot.set_drive_input((.26 if slow else .48)*maxf(0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.70 or robot.wheel.linear_velocity.length()>(1.2 if slow else 2.6))
	robot.set_drive_input(0,0,0,false,true)
	print("ROLLER_TIMEOUT ",target," ",robot.wheel.global_position)
	return false

func _run()->void:
	var be:=Backend.inspect()
	print("ROLLER_BACKEND ", JSON.stringify(be))
	if not be.verified_rapier: quit(2); return
	yard=Yard.instantiate()
	root.add_child(yard)
	drum=yard.reclaimer_drum
	robot=Robot.instantiate()
	robot.position=Vector3(54.5,1.0,63)
	robot.rotation.y=-PI/2.
	root.add_child(robot)
	yard.bind_player(robot.core)
	var frozen:bool="--frozen" in OS.get_cmdline_user_args()
	if frozen: drum.freeze=true
	robot.set_drive_input(0,0,0,false,true)
	await _wait(120)
	_check(absf(drum.position.x-59.)<.1 and robot.grounded,"idle drum remains on physical flat staging floor")
	robot.set_drive_input(.6,0,0,false,false)
	for i in 600:
		await physics_frame
		_sample()
		if drum.position.x>64.0: break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(500)
	print("ROLLER_METRIC ",JSON.stringify({"drum":str(drum.position),"wheel":str(robot.wheel.global_position),"contacts":touches,"spin":peak_spin,"recoveries":robot.recoveries,"surfaces":surfaces}))
	if frozen:
		_check(absf(drum.position.x-59.)<.1 and touches>0 and robot.wheel.global_position.x<58.1,"frozen drum blocks the same drive input")
	else:
		_check(touches>0 and peak_spin>1.0,"wheel contact rotates the actual unrestrained drum")
		_check(drum.position.x>74. and drum.position.y<-.65,"drum rolls into lower catch after releasing drive")
		_check(robot.recoveries==0,"no recovery during push")
		var corner:=await _go(Vector2(79,56),1400)
		var climb:=await _go(Vector2(59,56),2100)
		var join:=await _go(Vector2(46,56),1700)
		_check(corner and climb and join and surfaces.get("reclaimer_return",0)>10 and surfaces.get("scrap_court_exit",0)>5 and robot.recoveries==0,"same robot climbs return road to existing court")
	print("ROLLER_RESULT ",checks-failures,"/",checks)
	quit(1 if failures else 0)
