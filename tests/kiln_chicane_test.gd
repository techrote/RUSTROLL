extends SceneTree
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var checks:=0
var failures:=0
func _initialize()->void: call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	print("KILN ","PASS " if ok else "FAIL ",label)
	if not ok: failures+=1
func _wait(n:int)->void:
	for i in n: await physics_frame
func _sample(bot:Node3D,hits:Dictionary)->void:
	for b in bot.wheel.get_colliding_bodies(): hits[b.name]=hits.get(b.name,0)+1
func _ray(yard:Node3D,x:float,z:float)->Dictionary:
	return yard.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x,3,z),Vector3(x,-1,z),1))
func _go(bot:Node3D,target:Vector2,hits:Dictionary,limit:int=1200)->bool:
	bot.set_overdrive_input(false)
	bot.set_pivot_input(false)
	bot.set_drive_input(0,0,0,false,true)
	await _wait(80)
	for i in limit:
		await physics_frame
		_sample(bot,hits)
		var p:Vector3=bot.wheel.global_position
		var d:=target-Vector2(p.x,p.z)
		if d.length()<.55:
			bot.set_drive_input(0,0,0,false,true)
			bot.set_pivot_input(false)
			print("KILN_WAYPOINT ",target," ",p," ",i)
			return true
		if bot.recoveries>0: break
		var e:=wrapf(atan2(d.x,-d.y)-atan2(bot.heading.x,-bot.heading.z),-PI,PI)
		var speed:float=bot.wheel.linear_velocity.length()
		var slow:=d.length()<2.6
		if absf(e)>.30 and speed<.55:
			bot.set_pivot_input(true)
			bot.set_drive_input(0,clampf(e*1.5,-1,1),0,false,false)
		else:
			bot.set_pivot_input(false)
			bot.set_drive_input((.26 if slow else .48)*maxf(0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.60 or speed>(1.1 if slow else 1.8))
	bot.set_pivot_input(false)
	bot.set_drive_input(0,0,0,false,true)
	print("KILN_TIMEOUT ",target," ",bot.wheel.global_position," rec ",bot.recoveries)
	return false
# Existing fictional game controls only: align on the flat in-game apron,
# then use H overdrive to earn the small raised crest.
func _climb(bot:Node3D,hits:Dictionary)->bool:
	bot.set_drive_input(0,0,0,false,true)
	await _wait(90)
	for i in 350:
		var e:=wrapf(-atan2(bot.heading.x,-bot.heading.z),-PI,PI)
		if absf(e)<.05: break
		bot.set_pivot_input(true)
		bot.set_drive_input(0,clampf(e*1.4,-1,1),0,false,false)
		await physics_frame
	bot.set_pivot_input(false)
	var crest_ticks:=0
	for i in 1100:
		var p:Vector3=bot.wheel.global_position
		var target:=Vector3((54.4-p.x)*.65,0,-2.5).normalized()
		var e:=wrapf(atan2(target.x,-target.z)-atan2(bot.heading.x,-bot.heading.z),-PI,PI)
		bot.set_drive_input(.85,clampf(e*1.5,-.55,.55),0,false,bot.wheel.linear_velocity.length()>(1.1 if p.z<14.4 else 2.8))
		bot.set_overdrive_input(true)
		await physics_frame
		_sample(bot,hits)
		if bot.grounded and hits.get("kiln_curb_crest",0)>0 and bot.wheel.global_position.z<13.65 and bot.wheel.global_position.y>1.2:
			crest_ticks+=1
			if crest_ticks>=12:
				bot.set_overdrive_input(false)
				bot.set_drive_input(0,0,0,false,true)
				print("KILN_CREST ",bot.wheel.global_position," ",i)
				return true
		if bot.recoveries>0: break
	bot.set_overdrive_input(false)
	bot.set_drive_input(0,0,0,false,true)
	print("KILN_CREST_TIMEOUT ",bot.wheel.global_position)
	return false

func _run()->void:
	var backend:=Backend.inspect()
	print("KILN_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2); return
	var yard:=Yard.instantiate()
	root.add_child(yard)
	await _wait(3)
	var a:=_ray(yard,55,20.65)
	var b:=_ray(yard,58.8,20.65)
	var c:=_ray(yard,58,15.05)
	var d:=_ray(yard,52.3,15.05)
	_check(not a.is_empty() and a.collider.name=="kiln_west_baffle" and not c.is_empty() and c.collider.name=="kiln_east_baffle","actual alternating native solid baffles")
	_check(not b.is_empty() and b.collider.name=="kiln_slalom" and absf(b.position.y)<.02 and not d.is_empty() and d.collider.name=="kiln_slalom" and absf(d.position.y)<.02,"both open passing lanes native floor, not decorative geometry")
	var crest:=_ray(yard,54.4,13.2)
	var curb:=_ray(yard,60.0,13.2)
	_check(not crest.is_empty() and crest.collider.name=="kiln_curb_crest" and absf(crest.position.y-.66)<.02 and not curb.is_empty() and curb.collider.name=="spillrail_terrace_curb","native raised crest crosses only one portion of retained curb")
	var negative:bool="--negative" in OS.get_cmdline_user_args()
	var bot:=Robot.instantiate()
	bot.position=Vector3(56,1.85,26.85)
	root.add_child(bot)
	yard.bind_player(bot.core)
	bot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	var hits:Dictionary={}
	var entry:=await _go(bot,Vector2(55.5,22.05),hits)
	_check(entry and hits.get("countergrade_approach",0)>10 and hits.get("kiln_entry",0)>20,"same actual raised countergrade road into new entry")
	if negative:
		var blocked:=not await _go(bot,Vector2(55.5,16.8),hits,550)
		_check(blocked and hits.get("kiln_west_baffle",0)>10 and bot.wheel.global_position.z>20.0 and bot.recoveries==0,"direct ordinary drive hits the first baffle and cannot skip the chicane")
	else:
		var path_ok:=entry
		for target in [Vector2(58.7,21.8),Vector2(58.7,18.75),Vector2(54.4,18.7)]:
			if not path_ok: break
			path_ok=await _go(bot,target,hits)
		if path_ok: path_ok=await _climb(bot,hits)
		if path_ok: path_ok=await _go(bot,Vector2(54.4,9.5),hits)
		if path_ok: path_ok=await _go(bot,Vector2(59,8.4),hits)
		await _wait(80)
		_check(path_ok and bot.grounded and bot.recoveries==0 and bot.hops==0 and hits.get("kiln_slalom",0)>100 and hits.get("kiln_curb_crest",0)>10 and hits.get("spillrail_home",0)>20,"same actor rolls both openings and onto actual old Spillrail home without hops/reset")
		_check(hits.get("kiln_west_baffle",0)<40 and hits.get("kiln_east_baffle",0)==0,"steered path does not stall on either physical barrier")
	print("KILN_RESULT ",JSON.stringify({"checks":checks,"failures":failures,"negative":negative,"hits":hits,"pos":str(bot.wheel.global_position),"recoveries":bot.recoveries,"hops":bot.hops}))
	quit(1 if failures else 0)

