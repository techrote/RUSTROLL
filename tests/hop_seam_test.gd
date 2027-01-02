extends SceneTree
const Robot=preload("res://robot/roll_robot.gd")
var good:=0
var bad:=0
func _initialize()->void:run.call_deferred()
func check(ok:bool,msg:String)->void:
	good+=int(ok);bad+=int(not ok);print("SEAM ","PASS " if ok else "FAIL ",msg)
func ticks(n:int)->void:
	for i in n:await physics_frame
func deck(scene:Node3D,top:float,z0:float,z1:float,name_:String)->void:
	var body:=StaticBody3D.new();body.name=name_;body.position=Vector3(0,top-.5,(z0+z1)*.5);scene.add_child(body)
	var sh:=BoxShape3D.new();sh.size=Vector3(20,1,absf(z1-z0)+.01)
	var col:=CollisionShape3D.new();col.shape=sh;body.add_child(col)
	var m:=PhysicsMaterial.new();m.friction=1.0;body.physics_material_override=m
func make_scene(drop:float)->Node3D:
	var scene:=Node3D.new();root.add_child(scene)
	deck(scene,0,12,-2,"Upper")
	deck(scene,-drop,-2,-38,"Lower")
	var robot=Robot.new();robot.position=Vector3(0,1.25,5);scene.add_child(robot)
	return scene
func trial(drop:float,mode:String)->Dictionary:
	var scene:=make_scene(drop);var r:Node3D=scene.get_child(2)
	await ticks(90)
	r.set_drive_input(.65,0,0,true,false)
	var loss:=0;var steps_loss:=0;var found:=false;var regained:=false;var before:=0.0;var min_stored:=1.0;var held_air:=0;var air_gain:=0;var after:=0.0;var fired:=false;var last:=0.0;var old_support:=true;var cut_hop:=false;var impulse:=0.0;var pre_pos:=Vector3.ZERO
	for i in 580:
		await physics_frame
		var s:Dictionary=r.get_motion_snapshot()
		var support:bool=s.get("hop_support",s.grounded)
		var ch:float=s.charge
		if not found and old_support and not support and s.position.z<-1.4 and s.position.z>-5.0:
			found=true;before=last;pre_pos=s.position
		if found and not regained and not support:
			steps_loss+=1;min_stored=minf(min_stored,ch);held_air+=int(ch>.01);air_gain+=int(ch>last+.00001)
			if mode=="released" and not cut_hop:
				r.set_drive_input(.65,0,0,false,false);cut_hop=true
		if found and not regained and support:
			regained=true;after=ch
			if mode!="released":
				r.set_drive_input(.65,0,0,false,false)
		if r.hops>0:
			fired=true;impulse=r.last_hop_impulse
		if regained:
			loss+=1
			if loss>55:break
		old_support=support;last=ch
		if i%90==0:print("TRACE ",mode," ",drop," ",i," ",s.position," ",support," ",ch," ",r.hops)
	var result={"mode":mode,"drop":drop,"found":found,"regained":regained,"gap_ticks":steps_loss,"pre_charge":before,"minimum_air_charge":min_stored,"held_air":held_air,"air_gain":air_gain,"regained_charge":after,"fired":fired,"hops":r.hops,"impulse":impulse,"surface":r.hop_surface,"pre_position":str(pre_pos),"end":str(r.core.global_position)}
	scene.queue_free();await ticks(5);return result
func focus_test()->bool:
	var scene:=make_scene(0.0);var r:Node3D=scene.get_child(2)
	await ticks(90)
	r.set_drive_input(0,0,0,true,false);await ticks(35)
	var prior:float=r.charge
	r.release_drive_input();await ticks(4)
	var ok:bool=prior>.8 and r.charge==0 and r.hops==0 and not r.hop_was_held
	scene.queue_free();await ticks(4);return ok
func run()->void:
	check(PhysicsServer3D.get_class()=="RapierPhysicsServer3D","pinned native backend")
	var short:=await trial(.08,"held")
	var released:=await trial(.08,"released")
	var long:=await trial(.80,"long")
	print("SEAM RECEIPT ",JSON.stringify([short,released,long]))
	check(short.found and short.regained and short.gap_ticks>0 and short.gap_ticks<=8 and short.pre_charge>.9 and short.minimum_air_charge>.85 and short.held_air==short.gap_ticks and short.air_gain==0,"pre-earned charge survives only brief unsupported seam, no air accrual")
	check(short.fired and short.hops==1 and short.impulse>65 and short.surface=="Lower","native supported release after seam gives one meaningful hop")
	check(released.found and released.regained and not released.fired and released.hops==0 and released.regained_charge<.05,"release while unsupported cancels, no delayed aerial hop")
	check(long.found and long.regained and long.gap_ticks>8 and long.minimum_air_charge==0 and long.regained_charge<.1 and long.hops==1 and long.impulse<40,"long loss clears stored charge; only fresh actual support can produce short hop")
	check(await focus_test(),"release drive clears charge and held edge instead of phantom release")
	print("SEAM RESULT ",good,"/",good+bad);quit(1 if bad else 0)

