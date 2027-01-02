extends SceneTree
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var checks:=0
var failures:=0
func _initialize()->void: run.call_deferred()
func check(ok:bool,label:String)->void:
	checks+=1;failures+=int(not ok);print(("PASS " if ok else "FAIL ")+label)
func ticks(n:int)->void:
	for i in n:await physics_frame
func trial()->Dictionary:
	var yard=Yard.instantiate();root.add_child(yard)
	var robot=Robot.instantiate();robot.position=Vector3(11.2,-1.15,-100.925);robot.rotation.y=atan2(-9.6,-14.8)
	root.add_child(robot);yard.bind_player(robot.core)
	var rid=robot.core.get_rid()
	robot.set_drive_input(0,0,0,false,true);await ticks(90)
	var start:Vector3=robot.core.global_position
	robot.set_drive_input(1,0,0,false,false)
	var escape:=0;var merge:=0;var crane:=0;var old_wall:=0;var peak:=0.0;var grounded:=0
	for i in 1120:
		await physics_frame
		var s:Dictionary=robot.get_motion_snapshot()
		peak=maxf(peak,s.speed);grounded+=int(s.grounded)
		for body in robot.wheel.get_colliding_bodies():
			if is_instance_valid(body):
				escape+=int(str(body.name)=="catch_east_escape")
				merge+=int(str(body.name)=="catch_east_escape_merge")
				crane+=int(str(body.name)=="crane_control")
				old_wall+=int(str(body.name)=="catch_east_wall")
		if i%40==0:print("TRACE ",i," ",s.position," ",s.speed," ",s.grounded)
		if s.position.x>21.8 and s.position.z>-85.7 and s.grounded:break
	var s:Dictionary=robot.get_motion_snapshot()
	var out:Dictionary={"start":str(start),"end":str(s.position),"x":s.position.x,"y":s.position.y,"z":s.position.z,"escape":escape,"merge":merge,"crane":crane,"wall":old_wall,"grounded":grounded,"peak":peak,"recoveries":robot.recoveries,"same_actor":rid==robot.core.get_rid()}
	robot.queue_free();yard.queue_free();await ticks(3);return out
func run()->void:
	check(PhysicsServer3D.get_class()=="RapierPhysicsServer3D","actual native Rapier")
	var r:=await trial()
	print("ESCAPE_RESULT ",JSON.stringify(r))
	if "--stock" in OS.get_cmdline_user_args():
		check(r.escape==0 and r.merge==0 and r.crane==0 and r.x<12.5 and r.wall>0,"exact stock curb blocks the same physical drive")
	else:
		check(r.escape>8 and r.merge>3 and r.crane>3 and r.x>21.8 and r.y>.55 and absf(r.z+85.2)<2.6,"actual catch exit ascends native escape and reaches crane return")
	check(r.same_actor and r.recoveries==0,"same actor without reset")
	print("RESULT ",checks-failures,"/",checks);quit(1 if failures else 0)
