extends SceneTree
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var checks:=0
var fails:=0
var hits:Dictionary={}
var robot:Node3D
var max_y:float=-100.
var overdrive_ticks:=0
var pivot_ticks:=0
var yard:Node3D
func _initialize()->void:
	call_deferred("_run")
func _check(ok:bool, label:String)->void:
	checks+=1
	if not ok: fails+=1
	print("ESCAPE ","PASS " if ok else "FAIL ",label)
func _sample()->void:
	max_y=maxf(max_y,robot.wheel.global_position.y)
	if robot.overdrive_active: overdrive_ticks+=1
	if robot.pivot_active: pivot_ticks+=1
	for body in robot.wheel.get_colliding_bodies():
		hits[body.name]=hits.get(body.name,0)+1
func _stop()->void:
	robot.set_pivot_input(false)
	robot.set_drive_input(0,0,0,false,true)
	for i in 100:
		await physics_frame
		_sample()
func _go(target:Vector2,limit:int)->bool:
	await _stop()
	print("ESCAPE_START_TURN ",target," ",robot.wheel.global_position)
	for i in limit:
		await physics_frame
		_sample()
		var p:Vector3=robot.wheel.global_position
		var d:=target-Vector2(p.x,p.z)
		if d.length()<.75:
			robot.set_drive_input(0,0,0,false,true)
			print("ESCAPE_WAYPOINT ",target," ",p," ",i)
			return true
		if robot.recoveries>0: break
		var e:=wrapf(atan2(d.x,-d.y)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		var slow:=d.length()<2.6
		var speed:float=robot.wheel.linear_velocity.length()
		if absf(e)>.30 and speed<.55:
			robot.set_pivot_input(true)
			robot.set_drive_input(0,clampf(e*1.5,-1,1),0,false,false)
		else:
			robot.set_pivot_input(false)
			robot.set_drive_input((.26 if slow else .48)*maxf(0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.60 or speed>(1.1 if slow else 1.8))
	print("ESCAPE_TIMEOUT ",target," ",robot.wheel.global_position," ",robot.recoveries)
	robot.set_drive_input(0,0,0,false,true)
	return false
func _run()->void:
	var be:=Backend.inspect()
	print("ESCAPE_BACKEND ",JSON.stringify(be))
	if not be.verified_rapier: quit(2); return
	yard=Yard.instantiate()
	root.add_child(yard)
	robot=Robot.instantiate()
	var under_span:bool="--under-span" in OS.get_cmdline_user_args()
	robot.position=Vector3(-37,-2.83,-35.5) if under_span else Vector3(-45.5,-2.83,-36.5)
	robot.rotation.y=PI/2. if under_span else PI
	root.add_child(robot)
	yard.bind_player(robot.core)
	var blocked:bool="--blocked" in OS.get_cmdline_user_args()
	if blocked:
		# Remove only the added continuous upward grade, leaving actual scenery.
		var road:StaticBody3D=yard.surfaces["roller_bridge_escape"].body
		road.collision_layer=0
	robot.set_drive_input(0,0,0,false,true)
	for i in 100:
		await physics_frame
		_sample()
	_check(robot.grounded and robot.recoveries==0,"wheel settles on native low catch")
	if under_span:
		var clear:=await _go(Vector2(-45.5,-35.5),1300)
		_check(clear and hits.get("roller_bridge_catch",0)>20 and robot.recoveries==0,"native wheel under span can drive to outer ramp mouth")
		print("ESCAPE_UNDER_SPAN_RESULT ",checks-fails,"/",checks," ",robot.wheel.global_position," ",hits)
		quit(1 if fails else 0)
		return
	robot.set_drive_input(.85,0,0,false,false)
	robot.set_overdrive_input(true)
	var hill:=false
	for i in 1200:
		await physics_frame
		_sample()
		if i%120==0:
			print("CLIMB_DIAG ",i," ",robot.wheel.global_position," ",robot.heading," ",robot.core.global_basis.y.dot(Vector3.UP)," ",robot.last_drive_torque)
		if robot.wheel.global_position.z>-15.6:
			hill=true
			break
		if robot.recoveries>0:break
	robot.set_overdrive_input(false)
	robot.set_drive_input(0,0,0,false,true)
	_check(hits.get("roller_bridge_catch",0)>5,"same wheel starts on physical catch")
	if blocked:
		_check(not hill and max_y<-.5,"removed-grade negative cannot achieve upper climb")
		_check(hits.get("roller_bridge_escape",0)==0,"removed grade cannot provide wheel contact")
	else:
		_check(hill and hits.get("roller_bridge_escape",0)>30 and overdrive_ticks>30,"same wheel climbs real independent return ramp")
		var join:=await _go(Vector2(-37,-12),1500)
		var return_turn:=await _go(Vector2(-37,-26),1300)
		var home:=await _go(Vector2(-26.7,-26),1400)
		_check(join and return_turn and hits.get("roller_bridge_escape_join",0)>20,"turns onto receiving deck")
		_check(home and hits.get("roller_bridge_exit",0)>10 and hits.get("gallery_low_tunnel",0)>5,"rolls across original through-link to old gallery")
		_check(robot.wheel.global_position.y>-.5 and max_y>.05,"actual height regained")
		_check(robot.recoveries==0 and pivot_ticks>0,"no automatic recovery; native service pivot used")
	print("ESCAPE_METRIC ",JSON.stringify({"blocked":blocked,"end":str(robot.wheel.global_position),"recoveries":robot.recoveries,"height":max_y,"contacts":hits,"overdrive_ticks":overdrive_ticks,"pivot_ticks":pivot_ticks}))
	print("ESCAPE_RESULT ",checks-fails,"/",checks)
	quit(1 if fails else 0)
