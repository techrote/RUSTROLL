extends SceneTree
## Native actual loaded yard and robot. No body transform writes after spawn.
const Backend=preload("res://core/backend_probe.gd")
const Yard=preload("res://districts/dismantling_yard.tscn")
const Robot=preload("res://robot/roll_robot.tscn")
var checks:=0
var failures:=0
func _initialize()->void:
	call_deferred("_run")
func _check(ok:bool,label:String)->void:
	checks+=1
	if not ok: failures+=1
	print("WASH ","PASS " if ok else "FAIL ",label)
func _surface_hit(yard:Node3D,x:float,z:float,y:float=0.)->Dictionary:
	var ray:=PhysicsRayQueryParameters3D.create(Vector3(x,y+.45,z),Vector3(x,y-.6,z),1)
	return yard.get_world_3d().direct_space_state.intersect_ray(ray)
func _trial(yard:Node3D,x:float,id:String)->Dictionary:
	var robot=Robot.instantiate()
	robot.position=Vector3(x,.95,8.6)
	robot.rotation.y=PI
	root.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	for i in 100:
		await physics_frame
	var start:Vector3=robot.wheel.global_position
	var contacts:=0
	var slip:=0.0
	var torque:=0.0
	for i in 100:
		robot.set_drive_input(.65,0,0,false,false)
		await physics_frame
		if robot.grounded and yard.surfaces[id].body in robot.wheel.get_colliding_bodies():
			contacts+=1
			var angular:Vector3=robot.wheel.angular_velocity
			var v:Vector3=robot.wheel.linear_velocity
			var tyre_rate:=absf(angular.dot(robot.wheel.global_basis.x))*.72
			slip+=absf(tyre_rate-absf(v.z))
		torque=maxf(torque,absf(robot.last_drive_torque))
	var end:Vector3=robot.wheel.global_position
	var velocity:Vector3=robot.wheel.linear_velocity
	robot.set_drive_input(0,0,0,false,true)
	for i in 70:
		await physics_frame
	var record={"id":id,"start":str(start),"end":str(end),"travel":end.z-start.z,"speed":velocity.z,
		"slip":slip/maxf(contacts,1),"contacts":contacts,"max_torque":torque,"recoveries":robot.recoveries}
	print("WASH_SAMPLE ",JSON.stringify(record))
	robot.queue_free()
	await physics_frame
	return record
func _dry_through(yard:Node3D)->Dictionary:
	var robot=Robot.instantiate()
	robot.position=Vector3(-36.,.95,4.8)
	robot.rotation.y=PI
	root.add_child(robot)
	robot.set_drive_input(0,0,0,false,true)
	for i in 90:
		await physics_frame
	var hits:Dictionary={}
	var ticks:=0
	for i in 1050:
		var p:Vector3=robot.wheel.global_position
		var v:Vector3=robot.wheel.linear_velocity
		# Use only the same ordinary steering and overdrive controls a
		# player has. Track the centreline, not a scripted rigid-body pose.
		var desired:=Vector3(-36.-p.x,0,4.).normalized()
		var error:=wrapf(atan2(desired.x,-desired.z)-atan2(robot.heading.x,-robot.heading.z),-PI,PI)
		robot.set_drive_input(.85,clampf(error*1.4,-.55,.55),0,false,v.length()>3.8)
		robot.set_overdrive_input(true)
		await physics_frame
		ticks=i+1
		for b in robot.wheel.get_colliding_bodies():
			hits[b.name]=hits.get(b.name,0)+1
		if robot.wheel.global_position.z>27.0:
			break
		if robot.recoveries>0 or robot.wheel.global_position.y<-.35:
			break
	robot.set_drive_input(0,0,0,false,true)
	robot.set_overdrive_input(false)
	var record={"end":str(robot.wheel.global_position),"z":robot.wheel.global_position.z,
		"hits":hits,"ticks":ticks,"recoveries":robot.recoveries,"grounded":robot.grounded}
	print("WASH_THROUGH ",JSON.stringify(record))
	return record
func _catch_grade(yard:Node3D)->Dictionary:
	var bot=Robot.instantiate()
	bot.position=Vector3(-49.,-2.35,23.6)
	bot.rotation.y=PI
	root.add_child(bot)
	bot.set_drive_input(0,0,0,false,true)
	for i in 90:
		await physics_frame
	var hits:Dictionary={}
	var ticks:=0
	for i in 900:
		var p:Vector3=bot.wheel.global_position
		var v:Vector3=bot.wheel.linear_velocity
		var desired:=Vector3(-49.-p.x,0,3.).normalized()
		var error:=wrapf(atan2(desired.x,-desired.z)-atan2(bot.heading.x,-bot.heading.z),-PI,PI)
		bot.set_drive_input(.85,clampf(error*1.4,-.55,.55),0,false,v.length()>3.4)
		bot.set_overdrive_input(true)
		await physics_frame
		ticks=i+1
		for b in bot.wheel.get_colliding_bodies():
			hits[b.name]=hits.get(b.name,0)+1
		if bot.wheel.global_position.z>43.2 or bot.recoveries>0:
			break
	bot.set_drive_input(0,0,0,false,true)
	bot.set_overdrive_input(false)
	var record={"end":str(bot.wheel.global_position),"z":bot.wheel.global_position.z,
		"y":bot.wheel.global_position.y,"hits":hits,"ticks":ticks,"recoveries":bot.recoveries,"grounded":bot.grounded}
	print("WASH_ESCAPE ",JSON.stringify(record))
	return record
func _underpass(yard:Node3D)->Dictionary:
	var bot=Robot.instantiate()
	bot.position=Vector3(-39.5,-2.35,24.0)
	bot.rotation.y=PI/2.
	root.add_child(bot)
	bot.set_drive_input(0,0,0,false,true)
	for i in 90:
		await physics_frame
	var hits:Dictionary={}
	var ticks:=0
	for i in 600:
		bot.set_drive_input(.85,0,0,false,false)
		await physics_frame
		ticks=i+1
		for b in bot.wheel.get_colliding_bodies():
			hits[b.name]=hits.get(b.name,0)+1
		if bot.wheel.global_position.x < -47.7 or bot.recoveries>0:
			break
	var record={"end":str(bot.wheel.global_position),"x":bot.wheel.global_position.x,
		"hits":hits,"ticks":ticks,"recoveries":bot.recoveries,"grounded":bot.grounded}
	print("WASH_UNDERPASS ",JSON.stringify(record))
	bot.queue_free()
	await physics_frame
	return record
func _run()->void:
	var backend:=Backend.inspect()
	print("WASH_BACKEND ",JSON.stringify(backend))
	if not backend.verified_rapier:
		quit(2)
		return
	var yard:=Yard.instantiate()
	root.add_child(yard)
	for i in 3:
		await physics_frame
	var wet:StaticBody3D=yard.surfaces["wash_slick"].body
	var dry:StaticBody3D=yard.surfaces["wash_dry"].body
	_check(wet.physics_material_override.friction<.05 and dry.physics_material_override.friction>.9,"native contact materials distinct")
	_check(wet.constant_linear_velocity==Vector3.ZERO and dry.constant_linear_velocity==Vector3.ZERO,"both physical lanes motionless")
	var join:=true
	for x in [-27.,-29.,-33.5,-36.,-43.]:
		join=join and not _surface_hit(yard,x,3.3).is_empty()
	for x in [-43.,-36.]:
		for z in [5.,6.95,7.05,16.,24.95,25.05,27.]:
			var hit:=_surface_hit(yard,x,z)
			join=join and not hit.is_empty() and absf(hit.position.y)<.05
	for x in [-42.,-36.,-30.,-24.8,-23.5]:
		join=join and not _surface_hit(yard,x,27.).is_empty()
	_check(join,"both lanes native support at both common pads and original roads")
	if "--geometry-only" not in OS.get_cmdline_user_args():
		var a:=await _trial(yard,-43.,"wash_slick")
		var b:=await _trial(yard,-36.,"wash_dry")
		_check(a.contacts>70 and b.contacts>70,"both actual articulated tyres sustain lane contacts")
		_check(a.recoveries==0 and b.recoveries==0,"neither trial recovers or teleports")
		_check(a.max_torque>.5 and b.max_torque>.5,"matched ordinary drive commands produce actual motor torque")
		_check(b.travel>a.travel+.35,"dry lane produces greater forward translation")
		_check(a.slip>b.slip+.35,"slick lane produces greater peripheral slip")
	var catch_join:=true
	for x in [-39.5,-43.,-47.,-49.]:
		var hit:=_surface_hit(yard,x,24.,-3.3)
		print("CATCH_RAY ",x," ",24.," expected ",-3.3," hit ",str(hit.get("position","missing"))," ",str(hit.get("collider","missing")))
		catch_join=catch_join and not hit.is_empty() and absf(hit.position.y+3.3)<.08
	for z in [24.,27.,30.,33.,36.,39.,42.]:
		var height:float=-3.3+(z-24.)*3.3/18.
		var hit:=_surface_hit(yard,-49.,z,height)
		print("CATCH_RAY ",-49.," ",z," expected ",height," hit ",str(hit.get("position","missing"))," ",str(hit.get("collider","missing")))
		catch_join=catch_join and not hit.is_empty() and absf(hit.position.y-height)<.08
	for x in [-49.,-46.,-43.]:
		catch_join=catch_join and not _surface_hit(yard,x,44.6).is_empty()
	for z in [29.,34.,39.,44.6]:
		catch_join=catch_join and not _surface_hit(yard,-43.,z).is_empty()
	_check(catch_join,"native lower separator/catch links to a real graded escape")
	if "--geometry-only" in OS.get_cmdline_user_args():
		quit(1 if failures else 0)
		return
	var c:=await _dry_through(yard)
	_check(c.hits.get("wash_entry_pad",0)+c.hits.get("wash_gallery_link",0)>5 and c.hits.get("wash_dry",0)>90,
		"ordinary drive starts on common apron and follows dry lane")
	_check(c.hits.get("wash_exit_pad",0)+c.hits.get("wash_service_link",0)>5 and c.z>27. and c.grounded and c.recoveries==0,
		"ordinary drive reaches connected receiving pad without recovery")
	var clearance:=PhysicsRayQueryParameters3D.create(Vector3(-43.,-3.1,24.),Vector3(-43.,-.1,24.),1)
	var ceiling:Dictionary=yard.get_world_3d().direct_space_state.intersect_ray(clearance)
	_check(not ceiling.is_empty() and ceiling.position.y+3.3>2.5,"actual lower road has native overhead clearance")
	var under:=await _underpass(yard)
	_check(under.x< -47.7 and under.grounded and under.recoveries==0 and under.hits.get("wash_separator_catch",0)>20 and under.hits.get("wash_catch_link",0)>5,
		"actual robot traverses below slick lane from separator catch to outer link")
	var d:=await _catch_grade(yard)
	_check(d.hits.get("wash_catch_link",0)>5 and d.hits.get("wash_escape_grade",0)>20,
		"actual wheel drives from lower catch onto physical escape grade")
	_check(d.z>43.2 and d.y>.65 and d.hits.get("wash_escape_landing",0)+d.hits.get("wash_escape_turn",0)>5
		and d.recoveries==0 and d.grounded,"actual lower-to-upper climb reaches landing without recovery")
	print("WASH_RESULT ",checks-failures,"/",checks)
	quit(1 if failures else 0)
