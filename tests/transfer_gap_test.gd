extends SceneTree
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var checks:=0
var failures:=0
func _initialize()->void: call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	print("TRANSFER ", "PASS " if ok else "FAIL ",label)
	if not ok: failures+=1
func _wait(n:int)->void:
	for i in n: await physics_frame
func _ray(yard:Node3D,x:float,z:float,top:float,bottom:float)->Dictionary:
	return yard.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x,top,z),Vector3(x,bottom,z),1))
func _cross(yard:Node3D,charged:bool)->Dictionary:
	var bot:=Robot.instantiate()
	bot.position=Vector3(-37,.95,4.5)
	root.add_child(bot)
	yard.bind_player(bot.core)
	bot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	var hits:Dictionary={}
	var released:=false
	var launch_speed:=0.0
	var launch:=Vector3.ZERO
	var air:=false
	var min_y:=100.0
	var receiver:=0
	var old_join:=0
	var catch_ticks:=0
	var ticks:=0
	for i in 650:
		var p:Vector3=bot.wheel.global_position
		if not released and p.z < -3.25:
			released=true
			launch=p
			launch_speed=bot.wheel.linear_velocity.length()
		bot.set_drive_input(.90,0,0,charged and not released,false)
		await physics_frame
		ticks=i+1
		for b in bot.wheel.get_colliding_bodies(): hits[b.name]=hits.get(b.name,0)+1
		if released:
			air=air or not bot.grounded
			min_y=minf(min_y,bot.wheel.global_position.y)
		if bot.grounded and yard.surfaces.transfer_gap_receiver.body in bot.wheel.get_colliding_bodies(): receiver+=1
		if bot.grounded and yard.surfaces.roller_bridge_east_turn.body in bot.wheel.get_colliding_bodies(): old_join+=1
		if bot.grounded and yard.surfaces.transfer_gap_catch.body in bot.wheel.get_colliding_bodies(): catch_ticks+=1
		if old_join>=10 or catch_ticks>=12 or bot.recoveries>0: break
	var result:Dictionary={"charged":charged,"launch":str(launch),"speed":launch_speed,"air":air,"min_y":min_y,"receiver":receiver,"old_join":old_join,"catch":catch_ticks,"hops":bot.hops,"recoveries":bot.recoveries,"ticks":ticks,"end":str(bot.wheel.global_position),"hits":hits}
	print("TRANSFER_SAMPLE ",JSON.stringify(result))
	if not charged and catch_ticks>=12:
		result.escape=await _recover_from_catch(bot)
	bot.queue_free()
	await _wait(3)
	return result
func _go(bot:Node3D,target:Vector2,hits:Dictionary,limit:int=1800)->bool:
	bot.set_overdrive_input(false)
	bot.set_pivot_input(false)
	bot.set_drive_input(0,0,0,false,true)
	await _wait(100)
	for i in limit:
		await physics_frame
		for body in bot.wheel.get_colliding_bodies(): hits[body.name]=hits.get(body.name,0)+1
		var p:Vector3=bot.wheel.global_position
		if i%60==0: print("TRANSFER_TRACE ",target," ",p," ",bot.heading)
		var d:=target-Vector2(p.x,p.z)
		if d.length()<.70:
			bot.set_pivot_input(false)
			bot.set_drive_input(0,0,0,false,true)
			print("TRANSFER_WAYPOINT ",target," ",p," ",i)
			return true
		if bot.recoveries>0: break
		var e:=wrapf(atan2(d.x,-d.y)-atan2(bot.heading.x,-bot.heading.z),-PI,PI)
		var slow:=d.length()<2.6
		var speed:float=bot.wheel.linear_velocity.length()
		if absf(e)>.30 and speed<.55:
			bot.set_pivot_input(true)
			bot.set_drive_input(0,clampf(e*1.5,-1,1),0,false,false)
		else:
			bot.set_pivot_input(false)
			bot.set_drive_input((.26 if slow else .48)*maxf(0,cos(e)),clampf(e*1.8,-1,1),0,false,absf(e)>.60 or speed>(1.1 if slow else 1.8))
	print("TRANSFER_TIMEOUT ",target," ",bot.wheel.global_position," ",bot.recoveries)
	bot.set_drive_input(0,0,0,false,true)
	return false
func _recover_from_catch(bot:Node3D)->Dictionary:
	var hits:Dictionary={}
	var lower:=await _go(bot,Vector2(-37,-9.8),hits)
	var turn:=await _go(bot,Vector2(-51,-10),hits) if lower else false
	if not turn: return {"home":false,"lower":lower,"turn":turn,"recoveries":bot.recoveries,"hits":hits}
	# Service pivot orient along the existing lower link toward the grade.
	bot.set_drive_input(0,0,0,false,true)
	await _wait(80)
	for i in 400:
		var err:=wrapf(PI-atan2(bot.heading.x,-bot.heading.z),-PI,PI)
		if absf(err)<.05: break
		bot.set_pivot_input(true)
		bot.set_drive_input(0,clampf(err*1.5,-1,1),0,false,false)
		await physics_frame
	bot.set_pivot_input(false)
	var crest:=false
	for i in 1700:
		var p:Vector3=bot.wheel.global_position
		var v:Vector3=bot.wheel.linear_velocity
		var desired:=Vector3(-51.-p.x,0,3.).normalized()
		var e:=wrapf(atan2(desired.x,-desired.z)-atan2(bot.heading.x,-bot.heading.z),-PI,PI)
		bot.set_drive_input(.85,clampf(e*1.4,-.55,.55),0,false,v.length()>3.4)
		bot.set_overdrive_input(true)
		await physics_frame
		for b in bot.wheel.get_colliding_bodies(): hits[b.name]=hits.get(b.name,0)+1
		if bot.wheel.global_position.z>5.2 and bot.wheel.global_position.y>.5 and bot.grounded:
			crest=true
			break
		if bot.recoveries>0: break
	var aligned:=await _go(bot,Vector2(-48.3,5.5),hits) if crest else false
	var reached:=await _go(bot,Vector2(-44.5,5.3),hits) if aligned else false
	var result:Dictionary={"lower":lower,"turn":turn,"crest":crest,"home":reached,"pos":str(bot.wheel.global_position),"height":bot.wheel.global_position.y,"recoveries":bot.recoveries,"hits":hits}
	print("TRANSFER_ESCAPE ",JSON.stringify(result))
	return result

func _run()->void:
	var backend:=Backend.inspect()
	print("TRANSFER_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier: quit(2);return
	var yard:=Yard.instantiate()
	root.add_child(yard)
	await _wait(3)
	var gap:=_ray(yard,-37,-5.1,2,-5)
	_check(not gap.is_empty() and gap.collider==yard.surfaces.transfer_gap_catch.body and absf(gap.position.y+3.6)<.05,"native real void over lower catch")
	var mouth:=_ray(yard,-37,.6,2,-1)
	var old:=_ray(yard,-37,-8.5,2,-1)
	_check(not mouth.is_empty() and absf(mouth.position.y)<.05 and not old.is_empty() and absf(old.position.y+.65)<.05,"native support at both original junctions")
	var bottom:=_ray(yard,-37,-8.1,-3.45,-4.4)
	_check(not bottom.is_empty() and absf(bottom.position.y+3.6)<.05,"lower catch beneath receiver mouth")
	var good:=await _cross(yard,true)
	_check(good.hops==1 and good.air and good.receiver>0 and good.old_join>=10 and good.catch==0 and good.recoveries==0,"ordinary charged physical jump lands on receiver then old upper junction")
	var ordinary:=await _cross(yard,false)
	_check(ordinary.hops==0 and ordinary.receiver==0 and ordinary.old_join==0 and ordinary.catch>=12 and ordinary.recoveries==0,"matched ordinary no-hop attempt reaches real lower catch rather than crossing")
	_check(good.hits.get("wash_entry_pad",0)>20 and ordinary.hits.get("wash_entry_pad",0)>20 and good.hits.get("transfer_gap_runup",0)>20 and ordinary.hits.get("transfer_gap_runup",0)>20,"both attempts drive the actual original Wash entry and same new runway")
	_check(absf(good.speed-ordinary.speed)<.01,"matched pre-release physical approach speed")
	var esc:Dictionary=ordinary.get("escape",{})
	_check(esc.get("home",false) and esc.get("height",-5)>.5 and esc.get("recoveries",-1)==0 and esc.get("hits",{}).get("transfer_gap_escape",0)>80 and esc.get("hits",{}).get("wash_entry_pad",0)>5,"same caught robot physically returns to Wash entry without reset")
	print("TRANSFER_RESULT ",checks-failures,"/",checks)
	quit(1 if failures else 0)
