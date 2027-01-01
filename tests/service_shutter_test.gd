extends SceneTree
## Native physical route, matched fixed-leaf negative and passive closure.
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var yard: Node3D
var robot: Node3D
var shutter: Node3D
var hits: Dictionary={}
var touches:=0
var peak_swing:=0.
var max_pivot_error:=0.
var checks:=0
var failures:=0

func _initialize()->void:
	call_deferred("_run")

func _check(ok:bool,label:String)->void:
	checks+=1
	if not ok: failures+=1
	print("SHUTTER ","PASS " if ok else "FAIL ",label)

func _sample()->void:
	for body in robot.wheel.get_colliding_bodies():
		hits[body.name]=hits.get(body.name,0)+1
		if body==shutter.leaf: touches+=1
	peak_swing=maxf(peak_swing,absf(shutter.swing()))
	var anchor:Vector3=shutter.leaf.to_global(Vector3(0,0,-shutter.LEAF_LENGTH*.5))
	max_pivot_error=maxf(max_pivot_error,anchor.distance_to(shutter.global_position))

func _wait(n:int)->void:
	for i in n:
		await physics_frame
		_sample()

func _go(target:Vector2,limit:int,tolerance:=.8)->bool:
	for i in limit:
		await physics_frame
		_sample()
		var p:Vector3=robot.wheel.global_position
		var d:=target-Vector2(p.x,p.z)
		if d.length()<tolerance:
			robot.set_drive_input(0,0,0,false,true)
			print("SHUTTER_WAYPOINT ",target," ",p)
			return true
		if robot.recoveries>0: break
		var e:=wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow:=d.length()<3.
		robot.set_drive_input((.26 if slow else .50)*maxf(0.,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.7 or robot.wheel.linear_velocity.length()>(1.2 if slow else 2.7))
	robot.set_drive_input(0,0,0,false,true)
	print("SHUTTER_TIMEOUT ",target," ",robot.wheel.global_position)
	return false

func _face(target:Vector2)->void:
	robot.set_drive_input(0,0,0,false,true)
	await _wait(70)
	for i in 500:
		await physics_frame
		_sample()
		var p:Vector3=robot.wheel.global_position
		var d:=target-Vector2(p.x,p.z)
		var e:=wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(0,clampf(e*1.4,-1,1),0,false,true)
		if absf(e)<.04: break
	robot.set_drive_input(0,0,0,false,true)
	await _wait(45)
	print("SHUTTER_FACE ",target," ",robot.wheel.global_position," heading ",robot.heading," upright ",robot.get_motion_snapshot().upright)

func _run()->void:
	var be:=Backend.inspect()
	print("SHUTTER_BACKEND ",JSON.stringify(be))
	if not be.verified_rapier: quit(2); return
	yard=Yard.instantiate()
	root.add_child(yard)
	shutter=yard.service_shutter
	robot=Robot.instantiate()
	robot.position=Vector3(-6,1.,27.)
	robot.rotation.y=PI/2.
	root.add_child(robot)
	yard.bind_player(robot.core)
	var fixed:bool="--fixed" in OS.get_cmdline_user_args()
	if fixed: shutter.leaf.freeze=true
	robot.set_drive_input(0,0,0,false,true)
	await _wait(120)
	_check(robot.grounded and absf(shutter.swing())<.025 and robot.recoveries==0,"idle shutter closed with real approach support")
	robot.set_drive_input(.6,0,0,false,false)
	for i in 720:
		await physics_frame
		_sample()
		if robot.wheel.global_position.x < -16.3: break
		if robot.wheel.global_position.x < -13.5: robot.set_drive_input(.36,0,0,false,false)
	robot.set_drive_input(0,0,0,false,true)
	await _wait(60)
	var cross:Vector3=robot.wheel.global_position
	print("SHUTTER_CROSS ",JSON.stringify({"wheel":str(cross),"swing":peak_swing,"touches":touches,"pivot_error":max_pivot_error,"recoveries":robot.recoveries}))
	if fixed:
		_check(absf(shutter.swing())<.025 and touches>0 and cross.x>-11.8,"identical drive blocked by actual fixed barrier")
	else:
		_check(cross.x < -15.3 and touches>0 and peak_swing>.80 and peak_swing<1.65,"native wheel contact swings leaf and opens through road")
		_check(max_pivot_error<.12,"actual hinge retains pivot while contact moves leaf")
		await _face(Vector2(-18,32))
		var first:=await _go(Vector2(-18,32),1000)
		var north:=await _go(Vector2(-18,41.5),1700)
		await _face(Vector2(-3.8,40.3))
		var link:=await _go(Vector2(-3.8,40.3),1500)
		await _face(Vector2(0,37.8))
		var table:=await _go(Vector2(0,37.8),1200)
		robot.set_drive_input(0,0,0,false,true)
		await _wait(300)
		_check(first and north and link and table and hits.get("shutter_outer_lane",0)>20 and hits.get("shutter_north_link",0)>20 and hits.get("SortingTurntable",0)>10,"physical connected alley reaches old sorting table")
		_check(absf(shutter.swing())<.045,"passive spring closes unloaded leaf")
		_check(robot.grounded and robot.recoveries==0,"whole route grounded without recovery or scripted placement")
	print("SHUTTER_RESULT ",JSON.stringify({"fixed":fixed,"checks":checks,"failures":failures,"contacts":hits,"peak_swing":peak_swing,"final_swing":shutter.swing(),"max_pivot_error":max_pivot_error,"end":str(robot.wheel.global_position),"recoveries":robot.recoveries}))
	quit(1 if failures else 0)