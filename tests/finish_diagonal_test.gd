extends SceneTree
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var checks:=0
var failures:=0
func _initialize()->void:run.call_deferred()
func check(ok:bool,label:String)->void:
	checks+=1;failures+=int(not ok);print(("PASS " if ok else "FAIL ")+label)
func ticks(n:int)->void:
	for i in n:await physics_frame
func key(code:Key,down:bool)->void:
	var e:=InputEventKey.new();e.physical_keycode=code;e.pressed=down;Input.parse_input_event(e);Input.flush_buffered_events()
func run()->void:
	check(PhysicsServer3D.get_class()=="RapierPhysicsServer3D","actual pinned Rapier")
	var yard=Yard.instantiate();root.add_child(yard)
	var robot=Robot.instantiate();robot.position=Vector3(-8,.95,-105.5);robot.rotation.y=atan2(15.,-9.)
	root.add_child(robot);yard.bind_player(robot.core)
	var rid=robot.core.get_rid()
	var markers:Array[String]=[]
	yard.marker_reached.connect(func(id:String,_kind:String,_snapshot:Dictionary):markers.append(id))
	key(KEY_SHIFT,true);await ticks(90);key(KEY_SHIFT,false)
	var start:Vector3=robot.core.global_position
	var supported:=0;var new_contacts:=0;var gallery:=0;var catch_contacts:=0;var peak:=0.0;var mins:=start.y;var elapsed:=0;var braking:=false
	key(KEY_W,true)
	for i in 900:
		await physics_frame;elapsed=i+1
		var s:Dictionary=robot.get_motion_snapshot()
		supported+=int(s.grounded);peak=maxf(peak,s.speed);mins=minf(mins,s.position.y)
		for body in robot.wheel.get_colliding_bodies():
			if is_instance_valid(body):
				new_contacts+=int(str(body.name)=="finish_diagonal")
				gallery+=int(str(body.name)=="gallery_south_ramp")
				catch_contacts+=int(str(body.name)=="catch_apron")
		if i%60==0:print("TRACE ",i," ",s.position," speed ",s.speed," support ",s.grounded)
		if s.position.x<-19.0 and not braking:
			braking=true;key(KEY_W,false);key(KEY_SHIFT,true)
		if braking and gallery>8 and s.speed<.22:break
		if s.position.y<-1 or robot.recoveries>0:break
	key(KEY_W,false);key(KEY_SHIFT,true);await ticks(25);key(KEY_SHIFT,false)
	var s:Dictionary=robot.get_motion_snapshot()
	var row={"start":str(start),"end":str(s.position),"x":s.position.x,"z":s.position.z,"y":s.position.y,"ticks":elapsed,"braked":braking,"diagonal":new_contacts,"gallery":gallery,"catch":catch_contacts,"supported":supported,"peak":peak,"min_y":mins,"same_actor":rid==robot.core.get_rid(),"recoveries":robot.recoveries,"manual":robot.manual_input,"markers":markers}
	print("FINISH_DIAGONAL ",JSON.stringify(row))
	check(row.same_actor and row.recoveries==0 and not row.manual,"same actor using ordinary keyboard")
	if "--stock" in OS.get_cmdline_user_args():
		check(row.diagonal==0 and row.gallery==0 and row.min_y<.3,"exact stock direct diagonal unsupported, no gallery join")
	else:
		check(row.diagonal>15 and row.gallery>8 and row.min_y>.5 and row.x<-20.5 and absf(row.x+23)<2.8 and row.y>.7 and row.peak>2.0,"actual supported diagonal shortcut reaches real gallery rise")
		check(row.supported>row.ticks*.85 and row.catch==0 and row.markers.is_empty(),"support maintained with no catch or exit marker bypass")
		var guide:Node3D=yard.get_node("FinishDiagonalWayfinding")
		check(guide.get_child_count()==2 and guide.get_child(1).board.text=="BRAKE / TURN NORTH" and guide.get_child(1).anchor.distance_to(yard.surfaces["finish_diagonal"].a.lerp(yard.surfaces["finish_diagonal"].b,.72))<.01,"visible brake cue anchored to real grade before gallery merge")
		check(yard.surfaces.has("gallery_finish_link") and yard.surfaces.has("gallery_south_turn") and yard.markers.has("yard_west_exit") and yard.markers.has("yard_east_exit") and yard.markers.has("yard_gallery_sorting") and yard.get_node("YardWayfinding").get_child_count()==18,"original return and progression markers retained")
		key(KEY_SHIFT,true);await ticks(100);key(KEY_SHIFT,false)
		print("STOP ",robot.get_motion_snapshot().upright," ",robot.core.global_position," forward ",-robot.core.global_basis.z)
		key(KEY_G,true);key(KEY_A,true)
		for j in 60:
			await physics_frame
			if robot.heading.x>.20 and robot.heading.z>.95:break
		key(KEY_A,false);key(KEY_G,false);await ticks(120)
		print("PIVOT ",robot.get_motion_snapshot().upright," ",robot.core.global_position," heading ",robot.heading," forward ",-robot.core.global_basis.z)
		key(KEY_W,true);key(KEY_T,true)
		var onward:=0
		for j in 850:
			await physics_frame
			var m:Dictionary=robot.get_motion_snapshot()
			for body in robot.wheel.get_colliding_bodies():
				if is_instance_valid(body) and str(body.name)=="gallery_south_ramp":onward+=1
			if j%100==0:print("ONWARD ",j," ",m.position," upright ",m.upright," forward ",-robot.core.global_basis.z," heading ",robot.heading)
			if m.position.z>-90.5:break
		key(KEY_W,false);key(KEY_T,false);key(KEY_SHIFT,true);await ticks(25);key(KEY_SHIFT,false)
		var q:Dictionary=robot.get_motion_snapshot()
		print("ONWARD_END ",JSON.stringify({"position":str(q.position),"contacts":onward,"upright":q.upright,"recoveries":robot.recoveries}))
		check(q.position.z>-90.5 and absf(q.position.x+23)<2.8 and onward>30 and robot.recoveries==0 and rid==robot.core.get_rid(),"ordinary stopped turning and precision climb reaches further on existing gallery")
	print("RESULT ",checks-failures,"/",checks);quit(1 if failures else 0)

