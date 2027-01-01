extends SceneTree
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
const Progress=preload("res://progression/yard_progression.gd")
const HUD=preload("res://ui/progression_hud.gd")
var checks:=0
var failures:=0
func _initialize()->void: run.call_deferred()
func check(ok:bool,label:String)->void:
	checks+=1; failures+=int(not ok); print(("PASS " if ok else "FAIL ")+label)
func sample(z:float,tick:int,grounded:bool,grinding:=false)->Dictionary:
	return {"active":true,"position":Vector3(-3.3,3,z),"velocity":Vector3(0,0,-5),"tick":tick,"grounded":grounded,"grinding":grinding,"grind_surface":"test rail" if grinding else "","hop_count":0,"upright":1.0}
func run()->void:
	var backend:=Backend.inspect()
	print("COMPACT HUD BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2); return
	var yard:=Yard.instantiate()
	root.add_child(yard)
	var robot:=Robot.instantiate()
	robot.position=yard.START
	root.add_child(robot)
	yard.bind_player(robot.core)
	var progress:=Progress.new()
	root.add_child(progress)
	var path:="user://rustroll-compact-hud-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	progress.bind(yard,robot,path)
	var hud:=HUD.new()
	root.add_child(hud)
	hud.attach(progress)
	robot.set_drive_input(0,0,0,false,true)
	for i in 100: await physics_frame
	check(robot.get_motion_snapshot().grounded,"actual native supported actor (no route replay)")
	hud._process(0)
	check(hud.text.contains("P track [") and hud.text.contains("Yard Circuit"),"ordinary HUD before active run")
	if not progress.has_method("active_descent_text"):
		check(false,"compact descent presentation missing");quit(1);return
	var bank:Array=[]
	progress.banked.connect(func(route:String,points:int):bank.append([route,points]))
	# Controlled observer inputs in a single engine frame: not a physical
	# route traversal; real production ledger and Label consume these inputs.
	yard.marker_reached.emit("yard_entry","entry",sample(-10,0,true))
	yard.marker_reached.emit("yard_summit","summit",sample(-60,1,true))
	yard.marker_reached.emit("yard_west_entry","route_entry",sample(-62,2,true))
	hud._process(0)
	check(hud.text.contains("West descent") and hud.text.contains("30.0 m forward + 20 support samples left"),"initial matching chute requirements visible")
	check(not hud.text.contains("P track") and not hud.text.contains("Yard Circuit") and hud.text.contains("West finish bearing:"),"compact HUD prioritises route, not service clutter")
	for i in range(1,20):
		robot.motion_sample.emit(sample(-62.0-i,i+2,true,true))
	hud._process(0)
	check(hud.text.contains("11.0 m forward + 1 support samples left") and hud.text.contains("Grind +6"),"19 support/grind samples insufficient")
	robot.motion_sample.emit(sample(-82,22,true,true))
	hud._process(0)
	check(hud.text.contains("10.0 m forward + 0 support samples left") and hud.text.contains("Grind earned") and hud.text.contains("Trick bonus +6"),"award cue follows actual observer threshold")
	for i in range(1,10):
		robot.motion_sample.emit(sample(-82.0-i,22+i,false))
	robot.motion_sample.emit(sample(-91.95,32,false))
	hud._process(0)
	check(hud.text.contains("0.1 m forward + 0 support samples left") and not hud.text.contains("Motion requirements met"),"rounding cannot imply eligibility below exact threshold")
	robot.motion_sample.emit(sample(-92.1,33,false))
	hud._process(0)
	check(hud.text.contains("Motion requirements met") and hud.text.contains("not banked"),"motion requirements met, still not credited")
	progress.save_ok=false
	hud._process(0)
	check(hud.text.contains("Save unavailable — this session cannot credit"),"unreadable save does not promise credit")
	progress.save_ok=true
	var ledger:Dictionary=progress._run.duplicate(true)
	var history:Dictionary=progress.data.duplicate(true)
	var saved:=FileAccess.get_file_as_string(path)
	for i in 10: hud._process(0)
	check(progress._run==ledger and progress.data==history and bank.is_empty() and FileAccess.get_file_as_string(path)==saved,"HUD reads cannot mutate or credit ledger")
	hud.passport_mode=1;hud._process(0)
	check(hud.text.contains("Only banked PBs") and not hud.text.contains("Motion requirements met"),"F2 passport retained")
	hud.passport_mode=0
	yard.marker_reached.emit("yard_west_exit","exit",sample(-92.1,33,true))
	hud._process(0)
	check(hud.text.contains("Finish pending — not credited") and not hud.text.contains("Motion requirements met") and bank.is_empty(),"pending finish distinct from active readiness")
	robot.recovery_started.emit()
	hud._process(0)
	check(hud.text.contains("P track [") and hud.text.contains("Recovery: unbanked run forfeited") and bank.is_empty() and progress.data.balance==0,"same-frame recovery veto returns normal HUD without credit")
	check(progress._run.is_empty() and progress._pending.is_empty(),"cleared attempt no stale compact state")
	print("COMPACT HUD RESULT ",checks-failures,"/",checks)
	hud.free();progress.free();robot.free();yard.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".salvage.json"))
	quit(int(failures>0))

