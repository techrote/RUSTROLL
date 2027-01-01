extends SceneTree
## Native local custody affordance witness: actor fixture placement only.
## Real in-game stock, shape queries, HUD, action and durable save.
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
const Progress=preload("res://progression/yard_progression.gd")
const Store=preload("res://save/salvage_store.gd")
const HUD=preload("res://ui/progression_hud.gd")
var checks:=0
var failures:=0
func _initialize()->void: call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	print("CUSTODY_CUE ","PASS " if ok else "FAIL ",label)
	if not ok: failures+=1
func _wait(n:int)->void:
	for i in n: await physics_frame
func _approach(bot:Node3D,p:Vector3,offset:=1.05)->void:
	bot.set_drive_input(0,0,0,false,true)
	bot.spawn_at(Transform3D(Basis.IDENTITY,Vector3(p.x,.95,p.z+offset)))
	await _wait(100)
func _block(p:Vector3,size:Vector3)->StaticBody3D:
	var b:=StaticBody3D.new()
	b.position=p
	b.collision_layer=1
	b.collision_mask=0
	var col:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=size
	col.shape=shape
	b.add_child(col)
	root.add_child(b)
	return b
func _run()->void:
	var backend:=Backend.inspect()
	print("CUSTODY_CUE_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2);return
	var path:="user://custody-cue-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var custody:=path+".salvage.json"
	var yard:=Yard.instantiate()
	root.add_child(yard)
	var bot:=Robot.instantiate()
	bot.position=yard.START
	root.add_child(bot)
	yard.bind_player(bot.core)
	var progress:=Progress.new()
	root.add_child(progress)
	progress.bind(yard,bot,path)
	var salvage:Node3D=progress.salvage
	var hud:=HUD.new()
	root.add_child(hud)
	hud.attach(progress)
	bot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	var roller:RigidBody3D=salvage.bodies[Store.ID]
	var other:RigidBody3D=salvage.bodies[Store.SKID_ID]
	var rid:int=roller.get_instance_id()
	var sid:int=other.get_instance_id()
	_check(not "2 release [" in hud.text and salvage._release_probe().status=="unavailable" and salvage._park_probe().status=="unavailable","no action cue before finite stock is carried")
	await _approach(bot,roller.global_position)
	_check(salvage.collect(Store.ID),"collect actual existing roller")
	_check("2 release [checking]" in salvage.display_text(),"same-frame custody change invalidates prior cue")
	await _approach(bot,Vector3.ZERO,0.0)
	_check(salvage._release_probe().status=="clear now" and "2 release [clear now]" in hud.text and "[approach bay]" in hud.text,"actual HUD shows clear release, distant matching bay")
	var release:Dictionary=salvage._release_probe()
	var blocked:=_block(release.pose.origin,Vector3(.24,.30,.24))
	await _wait(3)
	_check(salvage._release_probe().status=="blocked ahead" and "2 release [blocked ahead]" in hud.text,"native shape obstruction immediately updates actual release HUD")
	salvage.checkpoint()
	var before:=FileAccess.get_file_as_string(custody)
	var roster:Dictionary=salvage.roster.duplicate(true)
	for i in 20: salvage.display_text()
	_check(FileAccess.get_file_as_string(custody)==before and roster==salvage.roster,"read-only HUD consumes no custody write")
	_check(not salvage.release_spare() and FileAccess.get_file_as_string(custody)==before and salvage.carried_id()==Store.ID and not roller.visible,"same shared gate refuses blocked release without save or body change")
	blocked.free()
	await _wait(3)
	_check("2 release [clear now]" in hud.text,"removing real obstacle restores live cue")
	salvage.path=custody+"/cannot-write"
	_check(not salvage.release_spare() and FileAccess.get_file_as_string(custody)==before and salvage.carried_id()==Store.ID and not roller.visible and "Custody write failed" in salvage.notice,"clearance-ready but failed durable save retains item exactly")
	salvage.path=custody
	_check(salvage.release_spare() and roller.visible and not roller.freeze and roller.get_instance_id()==rid and Store.read(custody).roster.parts[0].state=="loose","clear release succeeds and preserves same actual identity")
	await _wait(100)
	await _approach(bot,roller.global_position)
	_check(salvage.collect(Store.ID),"recollect actual same released roller")
	await _approach(bot,Store.workshop_slot(Store.ID))
	_check(salvage._park_probe().status=="clear now" and "[clear now]" in hud.text and "J bay: "+salvage._target_cue(Store.workshop_slot(Store.ID)) in hud.text,"actual matching bay readiness and direction")
	var slot:=Store.workshop_slot(Store.ID)
	var side:=_block(slot+Vector3(.24,0,0),Vector3(.10,.25,.25))
	await _wait(3)
	_check(salvage._park_probe().status=="bay occupied" and "[bay occupied]" in hud.text,"side-only shape blocker differentiates actual bay volume from approach")
	salvage.checkpoint()
	before=FileAccess.get_file_as_string(custody)
	_check(not salvage.store_at_workshop() and FileAccess.get_file_as_string(custody)==before and salvage.carried_id()==Store.ID,"occupied bay is refused by same action recheck")
	side.free()
	await _wait(3)
	_check(salvage._park_probe().status=="clear now" and "[bay occupied]" not in hud.text,"native removal restores bay readiness")
	_check(salvage.store_at_workshop() and salvage.carried_id().is_empty() and roller.visible and roller.freeze and roller.get_instance_id()==rid and other.get_instance_id()==sid and Store.read(custody).roster.parts[0].state=="stored","park same finite roller and retain other identity")
	await _wait(3)
	_check(not "2 release [" in hud.text and salvage.roller_parked() and get_nodes_in_group("rustroll_salvage").size()==2 and progress.data.balance==0,"stored resource cue, two finite identities, no awarded points")
	print("CUSTODY_CUE_RESULT ",checks-failures,"/",checks)
	quit(1 if failures else 0)

