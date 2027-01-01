extends SceneTree
const Robot=preload("res://robot/roll_robot.gd")
var checks:=0
var failures:=0
var robot:Node3D
var stage:Node3D
func _initialize()->void: call_deferred("run")
func check(label:String,pass_:bool)->void:
	checks+=1;failures+=int(not pass_);print(("PASS " if pass_ else "FAIL ")+label)
func key(code:Key,down:bool)->void:
	var event:=InputEventKey.new()
	event.physical_keycode=code;event.pressed=down
	Input.parse_input_event(event);Input.flush_buffered_events()
func ticks(n:int)->void:
	for i in n:await physics_frame
func make_ramp(reverse:bool)->void:
	stage=Node3D.new()
	root.add_child(stage)
	var ramp:=StaticBody3D.new()
	ramp.name="LongDownslope"
	ramp.rotation.x=-deg_to_rad(26.0)
	stage.add_child(ramp)
	var box:=BoxShape3D.new()
	box.size=Vector3(24,1,180)
	var c:=CollisionShape3D.new();c.shape=box;ramp.add_child(c)
	var material:=PhysicsMaterial.new();material.friction=1.0;ramp.physics_material_override=material
	robot=Robot.new()
	# Explicit initial placement in a synthetic downslope; no body writes after setup.
	robot.position=ramp.global_transform*Vector3(0,1.31,70)
	if reverse:robot.rotation.y=PI
	stage.add_child(robot)
	await ticks(12)
func release()->void:
	for k:Key in [KEY_W,KEY_S,KEY_SHIFT,KEY_C]:key(k,false)
func measure(slide:bool,throttle:Key)->Dictionary:
	await make_ramp(throttle==KEY_S)
	key(throttle,true);key(KEY_C,slide)
	var overrun:=0
	var opposed:=0
	var coast:=0
	var speed:=0.0
	var support:=0
	var start:Vector3=robot.core.global_position
	var min_upright:=1.0
	var recoveries:int=robot.recoveries
	var native_coast:=0
	var invalid_coast:=0
	var propelled:=0
	for i in 340:
		await physics_frame
		var m:Dictionary=robot.get_motion_snapshot()
		var axis:Vector3=robot.core.global_basis.x.normalized()
		var rate:float=(robot.wheel.angular_velocity-robot.core.angular_velocity).dot(axis)
		var direction:=1.0 if throttle==KEY_W else -1.0
		if m.sliding:support+=1
		if m.sliding and rate*direction < -17.1:
			overrun+=1;opposed+=int(m.power*direction>0.0001);coast+=int(absf(m.power)<0.0001)
		if m.slide_coast:
			native_coast+=1
			invalid_coast+=int(not m.sliding or m.brake or absf(m.power)>0.0001)
		if m.sliding and m.power*direction<-0.01:propelled+=1
		speed=maxf(speed,m.speed);min_upright=minf(min_upright,m.upright)
	var result={"overrun":overrun,"opposed":opposed,"coast":coast,"speed":speed,"slide_ticks":support,"distance":robot.core.global_position.distance_to(start),"min_upright":min_upright,"native_coast":native_coast,"invalid_coast":invalid_coast,"propelled":propelled,"recoveries":robot.recoveries-recoveries}
	if slide:
		key(KEY_SHIFT,true)
		await ticks(3)
		var brake_sample:Dictionary=robot.get_motion_snapshot()
		result["brake_wins"]=brake_sample.brake and not brake_sample.sliding and not brake_sample.slide_coast and absf(brake_sample.power)>0.01 and is_equal_approx(brake_sample.tyre_friction,robot.ROLL_GRIP)
		key(KEY_SHIFT,false)
		key(KEY_C,false)
		await ticks(3)
		result["release_grip"]=not robot.sliding and not robot.slide_coast_active and is_equal_approx(robot.tyre_material.friction,robot.ROLL_GRIP)
	release()
	stage.queue_free()
	await ticks(5)
	return result
func run()->void:
	check("pinned native Rapier",PhysicsServer3D.get_class().to_lower().contains("rapier"))
	var slide:=await measure(true,KEY_W)
	var ordinary:=await measure(false,KEY_W)
	var reverse:=await measure(true,KEY_S)
	for result in [slide,reverse]:
		check("native matching overspeed genuinely coasts",result.native_coast>5 and result.invalid_coast==0 and result.opposed==0)
		check("real gravity descent preserves upright and avoids reset",result.distance>45.0 and result.min_upright>.80 and result.recoveries==0)
		check("motor still propels below target",result.propelled>5)
		check("brake immediately wins and restores ordinary grip",result.brake_wins)
		check("releasing slide restores ordinary grip",result.release_grip)
	check("ordinary no-slide descent remains ordinary",ordinary.slide_ticks==0 and ordinary.native_coast==0 and ordinary.distance>45 and ordinary.min_upright>.8 and ordinary.recoveries==0)
	print("SLIDE_RECEIPT ",JSON.stringify({"slide":slide,"ordinary":ordinary,"reverse":reverse,"checks":checks,"failures":failures}))
	quit(1 if failures else 0)

