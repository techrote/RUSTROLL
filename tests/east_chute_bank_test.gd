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
func trial(bank:bool)->Dictionary:
	var yard=Yard.instantiate()
	root.add_child(yard)
	var shaping=yard.get_node("EastChuteBanks")
	if not bank:
		yard.remove_child(shaping);shaping.queue_free()
	var robot=Robot.instantiate()
	robot.position=Vector3(9.35,2.27,-80)
	robot.rotation.y=-.18
	root.add_child(robot)
	yard.bind_player(robot.core)
	var markers:Array[String]=[]
	yard.marker_reached.connect(func(id:String,_kind:String,_snapshot:Dictionary):markers.append(id))
	robot.set_drive_input(0,0,0,false,true)
	await ticks(120)
	var start:Vector3=robot.core.global_position
	robot.set_drive_input(1,0,0,false,false)
	var contact:=0
	var min_y:=100.0
	var max_x:=-100.0
	var support:=0
	var top_ticks:=0
	var turns:=0
	var finish:=false
	var peak:=0.0
	for i in 700:
		if i==180:robot.set_drive_input(1,-.8,0,false,false)
		if i==207:robot.set_drive_input(1,0,0,false,false)
		await physics_frame
		var s:Dictionary=robot.get_motion_snapshot()
		min_y=minf(min_y,s.position.y);max_x=maxf(max_x,s.position.x)
		support+=int(s.grounded);peak=maxf(peak,s.speed)
		for body in robot.wheel.get_colliding_bodies():
			if is_instance_valid(body) and str(body.name).begins_with("EastBankSpan"):
				contact+=1;break
		top_ticks+=int(s.position.y>0.45)
		if i%30==0:print("TRACE ",bank," ",i," ",s.position," speed ",s.speed)
		if s.position.z<-103 and s.position.y>0.35 and s.position.x>1.75 and s.position.x<10.45:
			finish=true;break
	var s:Dictionary=robot.get_motion_snapshot()
	var out:Dictionary={"bank":bank,"start":str(start),"end":str(s.position),"z":s.position.z,"x":s.position.x,"y":s.position.y,"max_x":max_x,"min_y":min_y,"contact":contact,"support":support,"top_ticks":top_ticks,"finish":finish,"peak":peak,"recoveries":robot.recoveries,"markers":markers.duplicate()}
	robot.queue_free();yard.queue_free();await ticks(3)
	return out
func run()->void:
	check(PhysicsServer3D.get_class().to_lower().contains("rapier"),"actual native Rapier")
	var b:=await trial(true)
	var c:=await trial(false)
	print("BANK_RESULT ",JSON.stringify([b,c]))
	check(b.contact>10,"actual bank support encountered")
	check(b.finish and b.recoveries==0 and "yard_east_exit" in b.markers,"continuous banked chute reaches actual east finish marker")
	check(c.finish and c.recoveries==0 and "yard_east_exit" in c.markers,"matched flat line also reaches actual finish")
	check(absf(b.x-6.1)<.5 and absf(c.x-6.1)>3 and b.max_x<c.max_x-.4 and b.peak>6.5,"real bank contact redirects identical turn toward finish centre while carrying speed")
	print("RESULT ",checks-failures,"/",checks)
	quit(1 if failures else 0)
