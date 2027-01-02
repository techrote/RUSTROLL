extends SceneTree
const Robot=preload("res://robot/roll_robot.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
	checks+=1;failures+=int(not ok);print(("PASS " if ok else "FAIL ")+label)
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func trial(drive:float,steer:float,braking:bool,slide:bool,reverse:bool=false)->Dictionary:
	var room:=Node3D.new();root.add_child(room)
	var body:=StaticBody3D.new();room.add_child(body);body.position=Vector3(0,-.3,0)
	var box:=BoxShape3D.new();box.size=Vector3(170,.6,170)
	var col:=CollisionShape3D.new();col.shape=box;body.add_child(col)
	var r=Robot.new();r.position=Vector3(0,1.25,20);room.add_child(r)
	await ticks(90)
	r.set_drive_input(drive,0,0,false,false);await ticks(240)
	var begin:Dictionary=r.get_motion_snapshot();var pre_min:=1.0;var pre_support:=0;var slides:=0
	r.set_drive_input(drive,steer,0,false,false);r.set_slide_input(slide)
	for i in 75:
		await physics_frame
		var s:Dictionary=r.get_motion_snapshot();pre_min=minf(pre_min,s.upright);pre_support+=int(s.grounded);slides+=int(s.sliding)
	var pre:Dictionary=r.get_motion_snapshot();var lateral:float=absf(r.core.linear_velocity.dot(r.core.global_basis.x.normalized()))
	r.set_drive_input(0 if braking else drive,0,0,false,braking);r.set_slide_input(false)
	var min_up:=1.0;var support:=0;var grip3:=0.0;var grip30:=0.0;var grip100:=0.0;var peak:=0.0
	for i in 100:
		await physics_frame
		var s:Dictionary=r.get_motion_snapshot();min_up=minf(min_up,s.upright);support+=int(s.grounded);peak=maxf(peak,s.speed)
		if i==2:grip3=s.tyre_friction
		if i==29:grip30=s.tyre_friction
		if i==99:grip100=s.tyre_friction
	var end:Dictionary=r.get_motion_snapshot()
	var result={"drive":drive,"steer":steer,"brake":braking,"slide":slide,"speed_before":begin.speed,"release_speed":pre.speed,"lateral":lateral,"pre_min":pre_min,"pre_support":pre_support,"slide_ticks":slides,"min_up":min_up,"support":support,"end_speed":end.speed,"grip3":grip3,"grip30":grip30,"grip100":grip100,"peak":peak,"recoveries":r.recoveries}
	room.queue_free();await ticks(5);return result
func airborne_control()->Dictionary:
	var room:=Node3D.new();root.add_child(room)
	var body:=StaticBody3D.new();room.add_child(body);body.position=Vector3(0,-.3,0)
	var box:=BoxShape3D.new();box.size=Vector3(100,.6,100)
	var col:=CollisionShape3D.new();col.shape=box;body.add_child(col)
	var r=Robot.new();r.position=Vector3(0,1.25,20);room.add_child(r)
	await ticks(90);r.set_drive_input(1,0,0,false,false);await ticks(240)
	r.set_drive_input(1,1,0,true,false);r.set_slide_input(true);await ticks(75)
	r.set_drive_input(1,0,0,false,false);r.set_slide_input(false)
	var air:=0;var false_grip:=0;var streak:=0
	for i in 90:
		await physics_frame
		if not r.grounded and r.wheel.get_contact_count()==0:
			streak+=1;air+=1
			if streak>1:false_grip+=int(not is_equal_approx(r.tyre_material.friction,r.ROLL_GRIP) or r.sliding)
		else:streak=0
	var result={"air":air,"false_grip":false_grip,"hops":r.hops}
	room.queue_free();await ticks(4);return result
func run()->void:
	check(PhysicsServer3D.get_class()=="RapierPhysicsServer3D","actual native backend")
	var right:=await trial(1.,1.,false,true);var left:=await trial(1.,-1.,false,true);var brake:=await trial(1.,1.,true,true);var straight:=await trial(1.,0.,false,true);var ordinary:=await trial(1.,1.,false,false);var slow:=await trial(.28,.65,false,true);var air:=await airborne_control()
	print("CURVED_REGRIP ",JSON.stringify({"right":right,"left":left,"brake":brake,"straight":straight,"ordinary":ordinary,"slow":slow,"air":air}))
	for row in [right,left,brake]:
		check(row.pre_support==75 and row.slide_ticks==75 and row.pre_min>.9 and row.lateral>3.5 and row.release_speed>4,"actual fast supported curved slide before release")
	if "--stock" in OS.get_cmdline_user_args():
		check(right.min_up<.2 and left.min_up<.2 and brake.min_up<.2,"stock hard full grip nearly overturns native chassis")
	else:
		check(right.min_up>.85 and left.min_up>.85 and brake.min_up>.8 and right.support==100 and left.support==100 and brake.support==100,"native curved release remains upright with full support")
		check(brake.end_speed<.8 and right.end_speed>2 and left.end_speed>2 and brake.grip100>.77 and right.grip100>.77 and left.grip100>.77,"brake still slows while ordinary drive continues and full grip returns")
	check(straight.grip3>.77 and slow.grip3>.77 and straight.min_up>.9 and slow.min_up>.9,"straight and slow release remain immediate")
	check(ordinary.slide_ticks==0 and ordinary.grip3>.77,"no slide ordinary path unmodified")
	check(air.air>5 and air.hops==1 and air.false_grip==0,"real unsupported charged hop restores ordinary grip with no lingering slide")
	print("RESULT ",checks-failures,"/",checks);quit(1 if failures else 0)
